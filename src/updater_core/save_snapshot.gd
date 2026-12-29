## The protected set and verified snapshots of the player's data (SAFE-UPDATES-DESIGN §6.1, §6.2;
## SU2b-1, James 8077934920).
##
## The data root holds `saves/` and `settings.cfg`, as the game writes them. The protected set is:
## - every slot file with its `.bak` and `.tmp`;
## - every `slot_N.v7-K` and `slot_N.pre-F-K` copy;
## - `settings.cfg`;
## - any other file in `saves/`, copied and reported as unknown, never interpreted.
## Links, folders or special files among the saves refuse the snapshot (`unsupported_entry`):
## they are never followed, and the game never makes them.
##
## Taking a snapshot never changes the data root:
## 1. Check the free space (the data plus 10% plus 1 MiB) before copying anything.
## 2. Copy each file into `<backups>/<UTC>-<seq>-<reason>.tmp/files/`, keeping its mode and
##    nanosecond time.
## 3. Check each copy's size and SHA-256 against the original, then check the original again:
##    a file that changed while being copied refuses the snapshot (`data_changed`).
## 4. Write `snapshot.json`: per file, the path, category, size, SHA-256, original mode and
##    nanosecond time, and a header description (empty, damaged, not_a_save, or a save with its
##    declared format). It also lists the missing slots, the active version and the operation.
##    `snapshot.json.sha256` catches accidental damage to it; it is not a defence against
##    deliberate same-user tampering (§3).
## 5. Make the copies 0400 and the folders 0500, sync everything, rename the folder to its final
##    name in the same parent (no-replace, no copy), and sync the parent.
## A folder with its final name is therefore always complete and sealed. A `.tmp` folder left by a
## crash is removed by `clean_partial`, and only folders matching the exact `.tmp` name pattern are
## removed. Any failure removes the partial folder and changes nothing else. Snapshots are never
## deleted automatically (D5).
##
## The copies are read-only, so the original modes and times are kept in `snapshot.json`, where a
## restore (SU2b-3) applies them. Concurrent writers are kept out by the session lock (SU3); the
## re-check in step 3 catches a writer that slips through anyway.
## Created By Shane BlackbuRn
class_name SaveSnapshot
extends RefCounted

const DESCRIPTION := "snapshot.json"
const DIGEST := "snapshot.json.sha256"
const SNAPSHOT_VERSION := 1
const SLOTS := [1, 2, 3]
const MAX_HEADER_BYTES := 4 * 1024 * 1024
const NAME_PATTERN := "^[0-9]{8}T[0-9]{6}Z-[0-9]{1,12}-[a-z0-9-]{1,35}$" # reason, plus "-k" on a retry

const _CATEGORIES := [
	["slot", "^slot_([0-9]{1,3})\\.rbsbsave$"],
	["bak", "^slot_([0-9]{1,3})\\.rbsbsave\\.bak$"],
	["tmp", "^slot_([0-9]{1,3})\\.rbsbsave\\.tmp$"],
	["v7", "^slot_([0-9]{1,3})\\.v7-[0-9]{1,6}\\.rbsbsave$"],
	["pre", "^slot_([0-9]{1,3})\\.pre-[0-9]{1,3}-[0-9]{1,6}\\.rbsbsave$"],
]


static func category_of(name: String) -> String:
	for c: Array in _CATEGORIES:
		if RegEx.create_from_string(c[1]).search(name) != null:
			return c[0]
	return "unknown"


static func _safe_name(n: String) -> bool:
	return n.length() <= 200 and RegEx.create_from_string("^[\\x21-\\x7e][\\x20-\\x7e]*$").search(n) != null and not n.contains("/")


## {categories: {relative path: category}, files: [sorted paths], missing_slots: [N...]}
static func protected_set(data_root: String) -> UpdaterResult:
	var io := UpdaterIO.new()
	var cats := {}
	var unsupported := func(why: String) -> UpdaterResult:
		return UpdaterResult.failure("unsupported_entry", "%s; nothing was copied. Links, folders and special files are never followed or interpreted." % why)
	if UpdaterIO.exists_any(data_root):
		if io.kind_of(data_root) != "dir":
			return unsupported.call("The data folder is not a real folder")
		var settings := data_root.path_join("settings.cfg")
		if UpdaterIO.exists_any(settings):
			if io.kind_of(settings) != "file":
				return unsupported.call("settings.cfg is not a regular file")
			cats["settings.cfg"] = "settings"
		var saves := data_root.path_join("saves")
		if UpdaterIO.exists_any(saves):
			if io.kind_of(saves) != "dir":
				return unsupported.call("saves is not a real folder")
			var d := DirAccess.open(saves)
			if d == null:
				return unsupported.call("saves cannot be read")
			d.include_hidden = true
			var names := Array(d.get_files()) + Array(d.get_directories())
			for n: String in names:
				var p := saves.path_join(n)
				if not _safe_name(n) or io.kind_of(p) != "file":
					return unsupported.call("saves/%s is not a regular file with a plain name" % n.c_escape())
				cats["saves/" + n] = category_of(n)
	var missing: Array = []
	for slot: int in SLOTS:
		if not cats.has("saves/slot_%d.rbsbsave" % slot):
			missing.append(slot)
	var files := cats.keys()
	files.sort()
	return UpdaterResult.success({"categories": cats, "files": files, "missing_slots": missing})


## The save file's own header, read from the bytes without running the game's loader.
static func header_of(category: String, bytes: PackedByteArray) -> Dictionary:
	if category == "settings":
		return {"status": "settings"}
	if category == "unknown":
		return {"status": "unknown"}
	if bytes.is_empty():
		return {"status": "empty"}
	if bytes.size() > MAX_HEADER_BYTES:
		return {"status": "too_large"}
	var text := bytes.get_string_from_utf8()
	var json := JSON.new()
	if text.is_empty() or json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return {"status": "damaged"}
	var doc: Dictionary = json.data
	if doc.get("format", "") != "rbsb-tower-save":
		return {"status": "not_a_save"}
	var v: Variant = doc.get("schema_version", null)
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT or float(v) != floorf(float(v)) or float(v) < 0 or float(v) > 1000:
		return {"status": "damaged"}
	return {"schema": int(v), "status": "save"}


static func _stat(io: UpdaterIO, path: String) -> Dictionary:
	var out: Array = []
	if SafeExec.execute("stat", ["-c", "%f %.9Y", "--", path], out) != 0:
		return {}
	var parts := (out[0] as String).strip_edges().split(" ")
	if parts.size() != 2 or UpdaterIO.kind_from_hex(parts[0]) != "file":
		return {}
	return {"mode": parts[0].hex_to_int() & 511, "mtime_ns": parts[1].replace(".", "")}


static func take(io: UpdaterIO, data_root: String, backups: String, reason: String, sequence: int, version: String,
		operation: String) -> UpdaterResult:
	if not RegEx.create_from_string("^[a-z0-9-]{1,32}$").search(reason) or sequence < 0 \
			or not RegEx.create_from_string("^[\\x20-\\x7e]{1,64}$").search(version) \
			or not RegEx.create_from_string("^[a-z0-9-]{1,32}$").search(operation):
		return UpdaterResult.failure("bad_request", "Invalid snapshot reason, sequence, version or operation.")
	if io.kind_of(backups) != "dir":
		return UpdaterResult.failure("bad_request", "The backups folder is missing or is not a real folder.")
	var ps := protected_set(data_root)
	if not ps.ok:
		return ps
	var files: Array = ps.value.files
	var total := 0
	for rel: String in files:
		total += FileAccess.get_size(data_root.path_join(rel))
	var free := io.free_bytes(backups)
	var need := total + total / 10 + 1024 * 1024
	if free < need:
		return UpdaterResult.failure("low_space",
				"Not enough free space for a backup of your saves: %d bytes needed, %d free. Nothing was changed." % [need, maxi(free, 0)])
	var t := Time.get_datetime_dict_from_system(true)
	# `<UTC>-<seq>-<reason>`, or the first free `-2`, `-3`, ... after it: a retry in the same second
	# with the same sequence must not collide with the earlier snapshot, which is kept (CI run
	# 51865531707). The no-replace rename at the end is still the real guarantee.
	var base := "%04d%02d%02dT%02d%02d%02dZ-%d-%s" % [t.year, t.month, t.day, t.hour, t.minute, t.second, sequence, reason]
	var name := ""
	for k in range(1, 100):
		var candidate := base if k == 1 else "%s-%d" % [base, k]
		if not UpdaterIO.exists_any(backups.path_join(candidate)) and not UpdaterIO.exists_any(backups.path_join(candidate) + ".tmp"):
			name = candidate
			break
	if name == "":
		return UpdaterResult.failure("snapshot_exists", "Too many backups with that name already exist; they were left alone.")
	var final := backups.path_join(name)
	var tmp := final + ".tmp"
	var r := _build(io, data_root, ps.value, tmp, final, backups, {"created_utc": name.substr(0, 16),
			"missing_slots": ps.value.missing_slots, "operation": operation, "reason": reason, "sequence": sequence,
			"snapshot_version": SNAPSHOT_VERSION, "version": version})
	if not r.ok:
		if not io.killed and io.remove_tree(tmp) != OK:
			r.error += " The partial backup folder could not be removed: %s" % tmp
		return r
	return UpdaterResult.success(final)


static func _build(io: UpdaterIO, data_root: String, ps: Dictionary, tmp: String, final: String, backups: String,
		desc: Dictionary) -> UpdaterResult:
	var io_fail := func(what: String) -> UpdaterResult:
		return UpdaterResult.failure("io_failed", "Could not %s while backing up your saves. Nothing was changed." % what)
	var dirs: Array = [tmp, tmp.path_join("files")]
	var files: Array = ps.files
	for rel: String in files:
		if rel.begins_with("saves/") and not dirs.has(tmp.path_join("files/saves")):
			dirs.append(tmp.path_join("files/saves"))
	for d: String in dirs:
		if io.mkdir_private(d) != OK:
			return io_fail.call("create the backup folder")
	var entries: Array = []
	var synced: Array = []
	for rel: String in files:
		var src := data_root.path_join(rel)
		var dst := tmp.path_join("files").path_join(rel)
		var before := _stat(io, src)
		var sha := UpdaterIO.sha256_file(src)
		if before.is_empty() or sha == "":
			return UpdaterResult.failure("data_changed", "%s changed or disappeared while it was being backed up. Nothing was changed." % rel)
		if io.copy_file(src, dst) != OK:
			return io_fail.call("copy %s" % rel)
		var bytes := FileAccess.get_file_as_bytes(dst)
		if UpdaterIO.sha256_bytes(bytes) != sha or _stat(io, src) != before or UpdaterIO.sha256_file(src) != sha:
			return UpdaterResult.failure("data_changed", "%s changed while it was being backed up; try again when the game is closed. Nothing was changed." % rel)
		entries.append({"bytes": bytes.size(), "category": ps.categories[rel], "header": header_of(ps.categories[rel], bytes),
				"mode": before.mode, "mtime_ns": before.mtime_ns, "path": rel, "sha256": sha})
		synced.append(dst)
	desc["files"] = entries
	var text: Variant = CanonicalJson.encode(desc).value
	if text == null:
		return io_fail.call("describe the backup")
	var dbytes := (text as String).to_ascii_buffer()
	var dpath := tmp.path_join(DESCRIPTION)
	var hpath := tmp.path_join(DIGEST)
	if io.write_new(dpath, dbytes) != OK or io.write_new(hpath, (UpdaterIO.sha256_bytes(dbytes) + "\n").to_ascii_buffer()) != OK:
		return io_fail.call("write the backup's description")
	synced.append_array([dpath, hpath])
	for p: String in synced:
		if io.chmod(p, 256) != OK:
			return io_fail.call("make the backup read-only")
	synced.append_array(dirs)
	if io.sync(synced) != OK:
		return io_fail.call("flush the backup to disk")
	var rev := dirs.duplicate()
	rev.reverse()
	for d: String in rev:
		if io.chmod(d, 320) != OK:
			return io_fail.call("make the backup folder read-only")
	if io.sync(dirs + [backups]) != OK:
		return io_fail.call("flush the backup folder to disk")
	if io.rename_noreplace(tmp, final) != OK:
		return io_fail.call("give the backup its final name")
	if io.sync([backups]) != OK:
		# The folder is complete and sealed under its final name: keep it, report the failure.
		return io_fail.call("flush the backup's name to disk")
	var v := verify(final)
	return v if not v.ok else UpdaterResult.success(final)


## Checks a snapshot completely: the sealed folder modes, the description and its digest, and
## exactly the described files (none missing, none extra), each read-only with its size and SHA-256.
static func verify(dir: String) -> UpdaterResult:
	var io := UpdaterIO.new()
	var bad := func(why: String) -> UpdaterResult:
		return UpdaterResult.failure("snapshot_invalid", "The backup %s is not intact: %s." % [dir.get_file(), why])
	if io.kind_of(dir) != "dir" or FileAccess.get_unix_permissions(dir) != 320:
		return bad.call("it is not a sealed folder")
	var d := DirAccess.open(dir)
	d.include_hidden = true
	var top := Array(d.get_files()) + Array(d.get_directories())
	top.sort()
	var expected := [DESCRIPTION, DIGEST, "files"]
	expected.sort()
	if top != expected:
		return bad.call("unexpected entries")
	var dpath := dir.path_join(DESCRIPTION)
	var hpath := dir.path_join(DIGEST)
	for p: String in [dpath, hpath]:
		if io.kind_of(p) != "file" or FileAccess.get_unix_permissions(p) != 256:
			return bad.call("its description is not a read-only file")
	var dbytes := FileAccess.get_file_as_bytes(dpath)
	if FileAccess.get_file_as_string(hpath) != UpdaterIO.sha256_bytes(dbytes) + "\n":
		return bad.call("its description was changed or damaged")
	var p := CanonicalJson.parse_strict(dbytes, 4 * 1024 * 1024)
	if not p.ok or typeof(p.value) != TYPE_DICTIONARY or (p.value as Dictionary).get("snapshot_version") != SNAPSHOT_VERSION \
			or typeof((p.value as Dictionary).get("files")) != TYPE_ARRAY:
		return bad.call("its description is unreadable")
	var desc: Dictionary = p.value
	var want := {}
	for e: Variant in desc.files:
		if typeof(e) != TYPE_DICTIONARY or typeof(e.get("path")) != TYPE_STRING:
			return bad.call("its description is malformed")
		want[e.path] = e
	var found := {}
	var folders := [dir.path_join("files")]
	if UpdaterIO.exists_any(dir.path_join("files/saves")):
		folders.append(dir.path_join("files/saves"))
	for f: String in folders:
		if io.kind_of(f) != "dir" or FileAccess.get_unix_permissions(f) != 320:
			return bad.call("a folder in it is not sealed")
		var fd := DirAccess.open(f)
		fd.include_hidden = true
		for n: String in fd.get_directories():
			if f.path_join(n) != dir.path_join("files/saves"):
				return bad.call("unexpected folder %s" % n)
		for n: String in fd.get_files():
			found[(f.path_join(n)).substr(dir.path_join("files").length() + 1)] = true
	if found.size() != want.size():
		return bad.call("files are missing or were added")
	for rel: String in want:
		var c := dir.path_join("files").path_join(rel)
		var e: Dictionary = want[rel]
		if not found.has(rel) or io.kind_of(c) != "file" or FileAccess.get_unix_permissions(c) != 256:
			return bad.call("%s is missing or not read-only" % rel)
		if FileAccess.get_size(c) != e.get("bytes") or UpdaterIO.sha256_file(c) != e.get("sha256"):
			return bad.call("%s does not match its recorded SHA-256" % rel)
	return UpdaterResult.success(desc)


## Removes `.tmp` snapshot folders left by a crash (exact name pattern, real folders only).
static func clean_partial(io: UpdaterIO, backups: String) -> UpdaterResult:
	var removed := false
	for n: String in DirAccess.get_directories_at(backups):
		var p := backups.path_join(n)
		if n.ends_with(".tmp") and RegEx.create_from_string(NAME_PATTERN).search(n.trim_suffix(".tmp")) != null \
				and io.kind_of(p) == "dir":
			if io.remove_tree(p) != OK:
				return UpdaterResult.failure("io_failed", "Could not remove the unfinished backup %s." % n)
			removed = true
	if removed and io.sync([backups]) != OK:
		return UpdaterResult.failure("io_failed", "Could not flush the backups folder to disk.")
	return UpdaterResult.success()
