## The journaled steps (SAFE-UPDATES-DESIGN §8.1, §8.6). Every do and undo is idempotent and safe
## to run again after a crash at any point. Each checks the state it expects (hashes, presence),
## and refuses rather than guessing when the disk is in a state it did not produce.
## `last_code` / `last_error` describe why a step failed, for the transaction's message.
## Created By Shane BlackbuRn
class_name JournalSteps
extends RefCounted

static var last_code := ""
static var last_error := ""


static func do_step(io: UpdaterIO, step: String, a: Dictionary) -> Error:
	last_code = ""
	last_error = ""
	match step:
		"trust-write":
			return _trust_write(io, a)
		"stage-verified":
			return _stage_verified(io, a)
		"place-version":
			return _place_version(io, a)
		"move-dir":
			return _move_dir(io, a.from, a.to, a.mode)
		"remove-tree":
			var e := io.remove_tree(a.path)
			return e if e != OK else io.sync([(a.path as String).get_base_dir()])
		"stage-copy":
			return _stage_copy(io, a)
		"set-aside":
			var e := _move_dir(io, a.dest, a.aside, a.mode)
			if e == ERR_ALREADY_EXISTS:
				_fail("set_aside_exists", "The set-aside name is already taken; nothing was overwritten.")
			return e
		"place":
			return _place(io, a)
		"make-dir":
			return _make_dir(io, a.path)
		"aside-file":
			return _aside_file(io, a)
		"restore-file":
			return _restore_file(io, a)
	return _fail("unknown_step", "Unknown journal step '%s'." % step)


static func undo_step(io: UpdaterIO, step: String, a: Dictionary) -> Error:
	match step:
		"trust-write":
			return _trust_undo(io, a)
		"stage-verified":
			var e := io.remove_tree(a.parent.path_join(a.name))
			return e if e != OK else io.sync([a.parent])
		"place-version":
			return _unmove_dir(io, a.from, a.to, func() -> bool: return UstarReader.verify_staged(a.to, _manifest(a.manifest), false).ok, 320)
		"move-dir":
			return _unmove_dir(io, a.from, a.to, func() -> bool: return true, a.mode)
		"remove-tree":
			return OK # only ever run after commit
		"stage-copy":
			var e := io.remove_tree(a.staging)
			return e if e != OK else io.sync([(a.staging as String).get_base_dir()])
		"set-aside":
			return _unmove_dir(io, a.dest, a.aside, func() -> bool: return true, a.mode)
		"place":
			return _unmove_dir(io, a.staging, a.dest, func() -> bool: return matches(a.dest, a.files), 448)
		"make-dir":
			# Only an empty folder is removed: one still holding a set-aside file is kept.
			if UpdaterIO.exists_any(a.path) and not _is_empty_dir(a.path):
				return OK
			var e := io.remove_dir_empty(a.path)
			return e if e != OK else io.sync([(a.path as String).get_base_dir()])
		"aside-file":
			return _unaside_file(io, a)
		"restore-file":
			return _unrestore_file(io, a)
	return ERR_INVALID_PARAMETER


static func _fail(code: String, why: String) -> Error:
	last_code = code
	last_error = why
	return ERR_INVALID_DATA


# --- trust-write: new file beside, keep .prev, rename over, sync the folder ---------------

static func _trust_write(io: UpdaterIO, a: Dictionary) -> Error:
	var path: String = a.path
	var cur := UpdaterIO.sha256_file(path)
	if cur == a.new_sha:
		return OK
	if cur != a.old_sha:
		return _fail("unexpected_state", "The trust file changed outside the updater; nothing was written.")
	var folder := path.get_base_dir()
	if a.old_sha != "":
		var e := _replace_with(io, path + ".prev", FileAccess.get_file_as_bytes(path), a.old_sha)
		if e != OK:
			return e
	var bytes := FileAccess.get_file_as_bytes(a.payload)
	if RsaKey.sha256_hex(bytes) != a.new_sha:
		return _fail("unexpected_state", "The journal's copy of the new trust file is damaged.")
	var e2 := _replace_with(io, path, bytes, a.new_sha)
	return e2


static func _trust_undo(io: UpdaterIO, a: Dictionary) -> Error:
	var path: String = a.path
	for tmp: String in [path + ".new", path + ".prev.new"]:
		var e0 := io.remove_file(tmp)
		if e0 != OK:
			return e0
	var e := OK
	var cur := UpdaterIO.sha256_file(path)
	if cur == a.old_sha:
		return OK
	if cur != a.new_sha and UpdaterIO.exists_any(path):
		return _fail("unexpected_state", "The trust file is neither the old nor the new version; recovery stopped.")
	if a.old_sha == "":
		e = io.remove_file(path)
		return e if e != OK else io.sync([path.get_base_dir()])
	if UpdaterIO.sha256_file(path + ".prev") != a.old_sha:
		return _fail("unexpected_state", "The previous trust file is missing or changed; recovery stopped.")
	return _replace_with(io, path, FileAccess.get_file_as_bytes(path + ".prev"), a.old_sha)


## Writes `bytes` to `<target>.new` (exclusive, synced, hash checked), renames it over `target`,
## and syncs the folder.
static func _replace_with(io: UpdaterIO, target: String, bytes: PackedByteArray, sha: String) -> Error:
	var tmp := target + ".new"
	var e := io.remove_file(tmp)
	if e == OK:
		e = io.write_new(tmp, bytes)
	if e == OK:
		e = io.sync([tmp])
	if e == OK and UpdaterIO.sha256_file(tmp) != sha:
		e = ERR_FILE_CORRUPT
	if e == OK:
		e = io.rename_over(tmp, target)
	if e == OK:
		e = io.sync([target.get_base_dir()])
	if e == OK and UpdaterIO.sha256_file(target) != sha:
		e = ERR_FILE_CORRUPT
	return e


# --- release staging -----------------------------------------------------------------------

static func _manifest(path: String) -> Dictionary:
	var p := CanonicalJson.parse_strict(FileAccess.get_file_as_bytes(path), ManifestVerifier.MAX_MANIFEST_BYTES)
	if not p.ok:
		return {}
	var v := UpdateManifest.validate(p.value)
	return v.value if v.ok else {}


static func _stage_verified(io: UpdaterIO, a: Dictionary) -> Error:
	var m := _manifest(a.manifest)
	if m.is_empty():
		return _fail("unexpected_state", "The journal's copy of the manifest is damaged.")
	var folder: String = a.parent.path_join(a.name)
	if UpdaterIO.exists_any(folder):
		if UstarReader.verify_staged(folder, m).ok:
			return OK
		var e := io.remove_tree(folder)
		if e != OK:
			return e
	var r := UstarReader.extract(a.archive, m, a.parent, a.name, io)
	if not r.ok:
		return _fail(r.code, r.error)
	return OK


static func _place_version(io: UpdaterIO, a: Dictionary) -> Error:
	var m := _manifest(a.manifest)
	if UpdaterIO.exists_any(a.to):
		if UstarReader.verify_staged(a.to, m, false).ok:
			return _seal(io, a.to)
		return _fail("staged_files_changed", "A version folder of that name exists and does not verify.")
	if not UstarReader.verify_staged(a.from, m, false).ok:
		return _fail("staged_files_changed", "The staged files changed before they were placed.")
	var e := _move_dir(io, a.from, a.to, 320)
	if e != OK:
		return e
	if not UstarReader.verify_staged(a.to, m, false).ok:
		return _fail("staged_files_changed", "The placed version did not verify.")
	return _seal(io, a.to)


## Makes a placed version folder read-only (0500) and syncs that metadata with its parent.
static func _seal(io: UpdaterIO, folder: String) -> Error:
	if FileAccess.get_unix_permissions(folder) != 320:
		var e := io.chmod(folder, 320)
		if e != OK:
			return e
	return io.sync([folder, folder.get_base_dir()])


## Moves a folder with a no-replace rename and syncs both parents. Already moved = OK.
## Moves a folder with a no-replace rename and syncs both parents, keeping its mode exactly.
## A folder moved to a different parent must be writable by its owner, because rename(2) updates
## its `..` entry; root skips that check, but a normal user does not. A folder whose owner lacks
## write (a 0500 version folder) is made 0700 for the move, and `mode` (recorded in the journal
## before the step) is restored afterwards. User data with any other mode (0750, for example) is
## moved without being touched (James 8077064547 point 3). Already moved: only the mode is made
## right.
static func _move_dir(io: UpdaterIO, from: String, to: String, mode: int) -> Error:
	if not UpdaterIO.exists_any(from) and UpdaterIO.exists_any(to):
		return _restore_mode(io, to, mode)
	if DirAccess.dir_exists_absolute(from) and not UpdaterIO.is_link(from) and (FileAccess.get_unix_permissions(from) & 128) == 0:
		var c := io.chmod(from, 448)
		if c != OK:
			return c
	var e := io.rename_noreplace(from, to)
	if e != OK:
		return e
	e = io.sync([from.get_base_dir(), to.get_base_dir()])
	if e != OK:
		return e
	return _restore_mode(io, to, mode)


static func _restore_mode(io: UpdaterIO, folder: String, mode: int) -> Error:
	if UpdaterIO.is_link(folder) or not DirAccess.dir_exists_absolute(folder) or FileAccess.get_unix_permissions(folder) == mode:
		return OK
	var e := io.chmod(folder, mode)
	return e if e != OK else io.sync([folder, folder.get_base_dir()])


## Undoes a move from `from` to `to`: moves it back only when it is at `to`, `from` is free and
## `ours` confirms the content; otherwise there is nothing of ours to move. Either way the folder
## at `from` ends with its recorded mode (a kill may have come between a chmod and the rename).
static func _unmove_dir(io: UpdaterIO, from: String, to: String, ours: Callable, mode: int) -> Error:
	if UpdaterIO.exists_any(to) and not UpdaterIO.exists_any(from):
		if not ours.call():
			return _fail("unexpected_state", "A folder changed outside the updater; recovery stopped.")
		return _move_dir(io, to, from, mode)
	return _restore_mode(io, from, mode)


# --- §8.6 replace: stage, set aside, place ---------------------------------------------------

## True if `dir` is a real folder holding exactly these files (name -> sha256), nothing else.
static func matches(dir: String, files: Dictionary) -> bool:
	if UpdaterIO.is_link(dir) or not DirAccess.dir_exists_absolute(dir):
		return false
	var d := DirAccess.open(dir)
	if d == null:
		return false
	d.include_hidden = true
	if not d.get_directories().is_empty() or d.get_files().size() != files.size():
		return false
	for n: String in files:
		if UpdaterIO.sha256_file(dir.path_join(n)) != files[n]:
			return false
	return true


static func _stage_copy(io: UpdaterIO, a: Dictionary) -> Error:
	var staging: String = a.staging
	if UpdaterIO.exists_any(staging):
		if matches(staging, a.files):
			return OK
		var r := io.remove_tree(staging)
		if r != OK:
			return r
	var e := io.mkdir_private(staging)
	if e != OK:
		return e
	var paths: Array = []
	for n: String in a.files:
		var dst := staging.path_join(n)
		e = io.write_new(dst, FileAccess.get_file_as_bytes((a.payload as String).path_join(n)))
		if e != OK:
			return e
		paths.append(dst)
	paths.append(staging)
	paths.append(staging.get_base_dir())
	e = io.sync(paths)
	if e != OK:
		return e
	return OK if matches(staging, a.files) else _fail("unexpected_state", "The staged copy did not verify.")


static func _place(io: UpdaterIO, a: Dictionary) -> Error:
	if UpdaterIO.exists_any(a.dest) and not UpdaterIO.exists_any(a.staging) and matches(a.dest, a.files):
		return OK
	if not matches(a.staging, a.files):
		return _fail("unexpected_state", "The staged copy changed before it was placed.")
	var e := _move_dir(io, a.staging, a.dest, 448)
	if e != OK:
		return e
	return OK if matches(a.dest, a.files) else _fail("unexpected_state", "The placed files did not verify.")


# --- save restore steps (SU2b-3, §6.5) -------------------------------------------------------

## make-dir: a private folder that did not exist before the intent (the caller checks).
static func _make_dir(io: UpdaterIO, path: String) -> Error:
	if io.kind_of(path) == "dir":
		return OK
	var e := io.mkdir_private(path)
	return e if e != OK else io.sync([path, path.get_base_dir()])


## aside-file: moves a file from the data root into the set-aside folder by a no-replace rename,
## keeping its bytes, mode and times. Refuses a file that changed since it was checked.
static func _aside_file(io: UpdaterIO, a: Dictionary) -> Error:
	var from: String = a.from
	var to: String = a.to
	if not UpdaterIO.exists_any(from) and io.kind_of(to) == "file" and UpdaterIO.sha256_file(to) == a.sha:
		return OK # done before a crash
	if io.kind_of(from) != "file" or UpdaterIO.sha256_file(from) != a.sha:
		return _fail("data_changed", "%s changed after it was checked; nothing was moved." % from.get_file())
	var e := io.rename_noreplace(from, to)
	if e == ERR_ALREADY_EXISTS:
		return _fail("set_aside_exists", "The set-aside name is already taken; nothing was overwritten.")
	if e != OK:
		return e
	e = io.sync([from.get_base_dir(), to.get_base_dir()])
	if e != OK:
		return e
	return OK if UpdaterIO.sha256_file(to) == a.sha else _fail("unexpected_state", "The file set aside did not verify.")


static func _unaside_file(io: UpdaterIO, a: Dictionary) -> Error:
	var from: String = a.from
	var to: String = a.to
	if not UpdaterIO.exists_any(to):
		return OK # never moved, or already moved back
	if UpdaterIO.exists_any(from):
		# Something else wrote a new file at that name after the original was set aside. Neither is
		# overwritten: the new file stays where it is and the original stays in the set-aside
		# folder, which is never removed automatically.
		return OK
	if UpdaterIO.sha256_file(to) != a.sha:
		return _fail("unexpected_state", "The set-aside copy of %s changed; recovery will not move it." % from.get_file())
	var e := io.rename_noreplace(to, from)
	return e if e != OK else io.sync([from.get_base_dir(), to.get_base_dir()])


## restore-file: copies `source` (a snapshot copy or a set-aside file, which stays where it is)
## into a private staging file beside `dest`, verifies it, applies the recorded mode and nanosecond
## time, syncs, then renames it into place (no-replace) and verifies it there. `dest` must be free:
## an occupied destination is refused, never overwritten.
static func _restore_file(io: UpdaterIO, a: Dictionary) -> Error:
	var dest: String = a.dest
	var staging: String = a.staging
	if not UpdaterIO.exists_any(staging) and io.kind_of(dest) == "file" and UpdaterIO.sha256_file(dest) == a.sha:
		return OK # done before a crash
	if UpdaterIO.exists_any(dest):
		return _fail("destination_occupied", "%s appeared while restoring; it was left as it is and nothing was overwritten (anything already set aside stays in the set-aside folder)." % dest.get_file())
	if io.kind_of(a.source) != "file" or UpdaterIO.sha256_file(a.source) != a.sha:
		return _fail("backup_changed", "The backup copy of %s changed; nothing was restored." % dest.get_file())
	var e := io.remove_file(staging)
	if e == OK:
		e = io.copy_file(a.source, staging)
	if e != OK:
		return e
	if UpdaterIO.sha256_file(staging) != a.sha:
		return _fail("unexpected_state", "The restored copy of %s did not verify." % dest.get_file())
	e = io.chmod(staging, a.mode)
	if e == OK:
		e = io.set_mtime_ns(staging, a.mtime_ns)
	if e == OK:
		e = io.sync([staging, staging.get_base_dir()])
	if e == OK:
		e = io.rename_noreplace(staging, dest)
		if e == ERR_ALREADY_EXISTS:
			return _fail("destination_occupied", "%s appeared while restoring; it was left as it is and nothing was overwritten (anything already set aside stays in the set-aside folder)." % dest.get_file())
	if e == OK:
		e = io.sync([dest.get_base_dir()])
	if e != OK:
		return e
	return OK if UpdaterIO.sha256_file(dest) == a.sha else _fail("unexpected_state", "The restored %s did not verify." % dest.get_file())


## Undo: the staging file is ours (unique name); `dest` is ours only if it holds exactly the
## restored bytes, since the step refuses an occupied destination. Anything else is left alone.
static func _unrestore_file(io: UpdaterIO, a: Dictionary) -> Error:
	var dest: String = a.dest
	var e := io.remove_file(a.staging)
	if e == OK and io.kind_of(dest) == "file" and UpdaterIO.sha256_file(dest) == a.sha:
		e = io.remove_file(dest)
	return e if e != OK else io.sync([dest.get_base_dir()])


static func _is_empty_dir(path: String) -> bool:
	if UpdaterIO.is_link(path) or not DirAccess.dir_exists_absolute(path):
		return false
	var d := DirAccess.open(path)
	if d == null:
		return false
	d.include_hidden = true
	return d.get_files().is_empty() and d.get_directories().is_empty()
