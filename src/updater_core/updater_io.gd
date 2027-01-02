## The updater's only way to change the disk (SAFE-UPDATES-DESIGN §8.3, §8.6, §14.3 (d)).
##
## Every result is checked:
## - exclusive creation;
## - links are never followed (each path is checked for a file, folder or link before it is
##   created or opened, because Godot has no O_NOFOLLOW);
## - no-replace renames use coreutils `mv -n -T` (renameat2 RENAME_NOREPLACE), and the source
##   is then checked to be gone, since older coreutils exited 0 on a refused rename. With
##   `mv --no-copy` (coreutils >= 9.4) a rename never becomes a copy; without it (coreutils 8.32 on
##   Mint 21 / Ubuntu 22.04, PKG2.2) the source and the destination folder must be on one mount
##   (findmnt's mount ID), where rename(2) cannot meet EXDEV, so mv has no copy to fall back to;
## - exclusive copies use `cp --update=none`, or `cp -n` where that option does not exist (8.32);
##   both create the file with O_EXCL and never replace one;
## - replacing renames use rename(2), via DirAccess.rename;
## - fsync uses coreutils `sync FILE... DIR...`;
## - private folders are made 0700 and read back, with owner and mode, via `stat`.
##
## Fault injection, for the tests (T4, T18):
## - fail_op = N, or fail_op_name = "sync": that operation fails and does nothing. A failed write
##   is a short write of half the bytes; a failed append writes half the line.
## - fail_from = N: every operation from N on fails (a disk that stopped accepting writes), so
##   recovery fails too.
## - kill_op = N: the process "dies" at operation N. That operation does only its torn part, and
##   no later operation does anything.
##
## Power loss, with lost or reordered writes, is not simulated: durability rests on the sync
## ordering, which tools/su1/primitives_check.sh shows reaches fsync. Isolation from other
## programs running as the same user is out of scope (§3).
## Created By Shane BlackbuRn
class_name UpdaterIO
extends RefCounted

var ops := 0
var fail_op := -1
var fail_op_name := ""
var fail_error: Error = ERR_FILE_CANT_WRITE
var kill_op := -1
var fail_from := -1
var fail_always_name := ""
var synced: Array = []
var fake_free_bytes := -1
var before_op: Callable
var killed := false
var _names := PackedStringArray()
var _uid := -2
## The coreutils and util-linux programs used, by name on PATH. The tests point them at stand-ins
## for older versions (PKG2.2).
var mv_tool := "mv"
var cp_tool := "cp"
var findmnt_tool := "findmnt"
var _mv_no_copy := -1 # -1 not asked yet, 0 no, 1 yes
var _cp_update_none := -1


## True when mv has --no-copy (coreutils >= 9.4). Asked once: an option it doesn't know makes it
## exit non-zero before it reads --version.
func mv_has_no_copy() -> bool:
	if _mv_no_copy < 0:
		_mv_no_copy = 1 if SafeExec.execute(mv_tool, ["--no-copy", "--version"], [], false) == 0 else 0
	return _mv_no_copy == 1


## True when cp has --update=none (coreutils >= 9.3). Asked once, as above.
func cp_has_update_none() -> bool:
	if _cp_update_none < 0:
		_cp_update_none = 1 if SafeExec.execute(cp_tool, ["--update=none", "--version"], [], false) == 0 else 0
	return _cp_update_none == 1


## The mount a path is on (findmnt's mount ID, util-linux >= 2.25: Mint 21 has 2.37), resolving
## the path's folders as the kernel does for a rename. "" if it can't be read.
func mount_id_of(path: String) -> String:
	var out: Array = []
	if SafeExec.execute(findmnt_tool, ["-n", "-o", "ID", "-T", path], out, false) != 0 or out.is_empty():
		return ""
	var id := (out[0] as String).strip_edges()
	return id if id.is_valid_int() else ""


func op_names() -> PackedStringArray:
	return _names


## Counts the operation; returns OK to proceed, or the error to report. `torn` is set when the
## operation should do its partial (half) effect before failing.
func _gate(op: String) -> Dictionary:
	if killed:
		return {"err": ERR_UNAVAILABLE, "torn": false}
	ops += 1
	_names.append(op)
	if before_op.is_valid():
		before_op.call(op, ops) # test hook: another writer acting at this exact point
	if kill_op > 0 and ops >= kill_op:
		killed = true
		return {"err": ERR_UNAVAILABLE, "torn": true}
	if ops == fail_op or (fail_op_name != "" and op == fail_op_name) or (fail_from > 0 and ops >= fail_from) \
			or (fail_always_name != "" and op == fail_always_name):
		fail_op_name = ""
		return {"err": fail_error, "torn": true}
	return {"err": OK, "torn": false}


## The filesystem (device number) a path is on, not following a final link; "" if unknown.
func device_of(path: String) -> String:
	var out: Array = []
	if SafeExec.execute("stat", ["-c", "%d", path], out) != 0:
		return ""
	return (out[0] as String).strip_edges()


## Free bytes for this user on the filesystem holding `dir` (`df`, numeric output only).
func free_bytes(dir: String) -> int:
	if fake_free_bytes >= 0:
		return fake_free_bytes
	var out: Array = []
	if SafeExec.execute("df", ["--output=avail", "-B1", "--", dir], out) != 0:
		return -1
	var lines := (out[0] as String).strip_edges().split("\n")
	var last := lines[lines.size() - 1].strip_edges()
	return int(last) if last.is_valid_int() else -1


## Copies a regular file (never through a link) to a new path, keeping its mode and nanosecond
## modification time (`cp --preserve=mode,timestamps`). The caller verifies the digest. A failed
## copy is a short copy of half the bytes.
func copy_file(src: String, dst: String) -> Error:
	if kind_of(src) != "file" or exists_any(dst):
		_gate("copy")
		return ERR_FILE_CANT_OPEN if exists_any(dst) == false else ERR_ALREADY_EXISTS
	var g := _gate("copy")
	if g.err != OK and not g.torn:
		return g.err
	if g.err != OK:
		var b := FileAccess.get_file_as_bytes(src)
		var f := FileAccess.open(dst, FileAccess.WRITE)
		if f != null:
			f.store_buffer(b.slice(0, b.size() / 2))
			f.close()
		return g.err
	var out: Array = []
	var exclusive := "--update=none" if cp_has_update_none() else "-n" # both: O_EXCL, never replaces
	if SafeExec.execute(cp_tool, [exclusive, "--preserve=mode,timestamps", "--no-dereference", "--", src, dst], out, true) != 0:
		return ERR_FILE_CANT_WRITE
	return OK if kind_of(dst) == "file" and FileAccess.get_size(dst) == FileAccess.get_size(src) else ERR_FILE_CANT_WRITE


## Reads a whole regular file, checking the open, the length and the read. Returns
## {err, bytes}. A folder, a link or a short read is an error, never "empty".
func read_all(path: String) -> Dictionary:
	var g := _gate("read")
	if g.err != OK:
		return {"err": g.err, "bytes": PackedByteArray()}
	if is_link(path) or DirAccess.dir_exists_absolute(path) or not FileAccess.file_exists(path):
		return {"err": ERR_FILE_CANT_READ, "bytes": PackedByteArray()}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"err": ERR_FILE_CANT_OPEN, "bytes": PackedByteArray()}
	var n := f.get_length()
	var b := f.get_buffer(n)
	var e := f.get_error()
	f.close()
	if b.size() != n or (e != OK and e != ERR_FILE_EOF):
		return {"err": ERR_FILE_CANT_READ, "bytes": PackedByteArray()}
	return {"err": OK, "bytes": b}


## "file", "dir", "link", "other" or "" (missing), from the raw st_mode bits (`stat %f`, hex), which
## do not depend on the locale, unlike `%F` (James 8077934920 point 3). A link is not followed.
func kind_of(path: String) -> String:
	var out: Array = []
	if SafeExec.execute("stat", ["-c", "%f", "--", path], out) != 0:
		return ""
	return kind_from_hex((out[0] as String).strip_edges())


static func kind_from_hex(hex_mode: String) -> String:
	if not hex_mode.is_valid_hex_number():
		return ""
	match hex_mode.hex_to_int() & 0xF000:
		0x8000:
			return "file"
		0x4000:
			return "dir"
		0xA000:
			return "link"
	return "other"


func inode_of(path: String) -> String:
	var out: Array = []
	if SafeExec.execute("stat", ["-c", "%d:%i", "--", path], out) != 0:
		return ""
	return (out[0] as String).strip_edges()


## A file's identity for ownership checks: "device:inode:birth" with the birth time in nanoseconds.
## The inode alone is not enough: a freed inode number is reused at once (ext4 does). Where the
## filesystem records no birth time the last part is "-": such an identity never proves ownership.
## "" if the path cannot be read.
func identity_of(path: String) -> String:
	var out: Array = []
	if SafeExec.execute("stat", ["-c", "%d:%i:%.9W", "--", path], out) != 0 or out.is_empty():
		return ""
	var t := (out[0] as String).strip_edges()
	var m := RegEx.create_from_string("^([0-9]{1,20}:[0-9]{1,20}):([0-9]{1,12})\\.([0-9]{9})$").search(t)
	if m == null:
		return ""
	if m.get_string(2) == "0" and m.get_string(3) == "000000000" or m.get_string(2) == "":
		return m.get_string(1) + ":-"
	return "%s:%s%s" % [m.get_string(1), m.get_string(2), m.get_string(3)]


func uid() -> int:
	if _uid == -2:
		var out: Array = []
		_uid = int((out[0] as String).strip_edges()) if SafeExec.execute("id", ["-u"], out) == 0 else -1
	return _uid


## "<uid> <octal mode>" of a path, not following a link (stat -c).
func owner_and_mode(path: String) -> String:
	var out: Array = []
	if SafeExec.execute("stat", ["-c", "%u %a", path], out) != 0:
		return ""
	return (out[0] as String).strip_edges()


static func is_link(path: String) -> bool:
	var d := DirAccess.open(path.get_base_dir())
	return d != null and d.is_link(path)


static func exists_any(path: String) -> bool:
	return FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path) or is_link(path)


## SHA-256 of `bytes` as hex. Lives here, beside the file digest, so the snapshot code the game carries
## for PKG2's import needs no signature code.
static func sha256_bytes(bytes: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	if not bytes.is_empty(): # HashingContext.update reports an engine error on empty input
		h.update(bytes)
	return h.finish().hex_encode()


static func sha256_file(path: String) -> String:
	if is_link(path) or not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	while f.get_position() < f.get_length():
		var part := f.get_buffer(65536)
		if part.is_empty():
			return ""
		h.update(part)
	return h.finish().hex_encode()


## Creates a folder that did not exist, makes it 0700, and reads back that it is a real folder,
## owned by this user, with exactly that mode.
func mkdir_private(path: String) -> Error:
	if exists_any(path):
		_gate("mkdir")
		return ERR_ALREADY_EXISTS
	var g := _gate("mkdir")
	if g.err != OK:
		return g.err
	var e := DirAccess.make_dir_absolute(path)
	if e != OK:
		return e
	g = _gate("chmod")
	if g.err != OK:
		return g.err
	if FileAccess.set_unix_permissions(path, 448) != OK:
		return ERR_FILE_NO_PERMISSION
	if is_link(path) or owner_and_mode(path) != "%d 700" % uid():
		return ERR_FILE_NO_PERMISSION
	return OK


## Writes a file that did not exist (never through a link). Checks the write and the size.
func write_new(path: String, bytes: PackedByteArray) -> Error:
	if exists_any(path):
		_gate("write")
		return ERR_ALREADY_EXISTS
	var g := _gate("write")
	if g.err != OK and not g.torn:
		return g.err
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ERR_FILE_CANT_OPEN
	f.store_buffer(bytes.slice(0, bytes.size() / 2) if g.err != OK else bytes)
	var werr := f.get_error()
	f.close()
	if g.err != OK:
		return g.err
	if werr != OK or FileAccess.get_size(path) != bytes.size():
		return ERR_FILE_CANT_WRITE
	return OK


## Appends text to a log file (creating it if absent, never through a link).
func append(path: String, text: String) -> Error:
	if is_link(path):
		return ERR_FILE_CANT_OPEN
	var g := _gate("append")
	if g.err != OK and not g.torn:
		return g.err
	var f := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if f == null:
		return ERR_FILE_CANT_OPEN
	f.seek_end()
	var before := f.get_position()
	var data := text.to_ascii_buffer()
	f.store_buffer(data.slice(0, data.size() / 2) if g.err != OK else data)
	var werr := f.get_error()
	var after := f.get_position()
	f.close()
	if g.err != OK:
		return g.err
	return OK if werr == OK and after - before == data.size() else ERR_FILE_CANT_WRITE


func sync(paths: Array) -> Error:
	var g := _gate("sync")
	if g.err != OK:
		return g.err
	var args := PackedStringArray()
	for p: String in paths:
		args.append(p)
	var out: Array = []
	if SafeExec.execute("sync", args, out, true) != 0:
		return ERR_FILE_CANT_WRITE
	synced.append_array(paths)
	return OK


func chmod(path: String, mode: int) -> Error:
	var g := _gate("chmod")
	if g.err != OK:
		return g.err
	if is_link(path) or not exists_any(path):
		return ERR_FILE_NOT_FOUND
	if FileAccess.set_unix_permissions(path, mode) != OK or FileAccess.get_unix_permissions(path) != mode:
		return ERR_FILE_NO_PERMISSION
	return OK


## Rename that never replaces or nests (renameat2 RENAME_NOREPLACE through `mv -n -T`).
## Only within one filesystem: `mv` would fall back to copy-and-delete across filesystems, which is
## neither atomic nor a rename, so a different device is refused before anything happens
## (ERR_UNAVAILABLE). Without `mv --no-copy` (coreutils < 9.4) a different mount is refused the
## same way, even on one device (two bind mounts). A non-zero exit is an error even if the names
## look moved.
func rename_noreplace(src: String, dst: String) -> Error:
	if exists_any(dst):
		_gate("rename_noreplace")
		return ERR_ALREADY_EXISTS
	var g := _gate("rename_noreplace")
	if g.err != OK:
		return g.err
	var dev := device_of(src)
	if dev == "" or dev != device_of(dst.get_base_dir()):
		return ERR_UNAVAILABLE
	var args := ["-n", "-T", "--no-copy", "--", src, dst]
	if not mv_has_no_copy():
		# coreutils < 9.4 (PKG2.2): no --no-copy. Device numbers alone do not catch two bind mounts
		# of one filesystem, between which rename(2) fails with EXDEV and mv then copies and deletes
		# (measured with Ubuntu 22.04's 8.32). Within one mount rename(2) cannot fail with EXDEV, so
		# mv never reaches its copy. A mount that can't be read is refused.
		var m := mount_id_of(src)
		if m == "" or m != mount_id_of(dst.get_base_dir()):
			return ERR_UNAVAILABLE
		args = ["-n", "-T", "--", src, dst]
	var before := inode_of(src)
	var out: Array = []
	# --no-copy: never fall back to copy-and-delete when rename(2) refuses (EXDEV). Device numbers
	# alone do not catch two bind mounts of one filesystem: measured, plain `mv -n` silently copied
	# across them and exited 0 (James 8077934920 point 3).
	var code := SafeExec.execute(mv_tool, args, out, true)
	return _noreplace_result(code, src, dst, before)


## What a `mv -n -T` run means, from its exit code and the names afterwards. A refusal is
## "already exists" only when the destination is really there; an exit 0 with the source still
## present is a refusal too (coreutils before 9.2 exited 0 on a refused -n rename); a moved name
## whose inode changed was a copy, never accepted as a rename.
func _noreplace_result(code: int, src: String, dst: String, before: String) -> Error:
	if exists_any(src) or not exists_any(dst):
		# Not moved. A refused rename is "already exists" only if the destination is really there;
		# otherwise it was refused for another reason (permissions, for example). Checked first, so
		# a refusal that exited 0 is never read as anything else.
		return ERR_ALREADY_EXISTS if exists_any(dst) else (ERR_FILE_NO_PERMISSION if code != 0 else ERR_FILE_CANT_WRITE)
	if code != 0:
		return ERR_FILE_CANT_WRITE # moved, but mv reported a failure: not trusted as a clean rename
	if before == "" or inode_of(dst) != before:
		return ERR_FILE_CANT_WRITE # not the same inode: a copy, never accepted as a rename
	return OK


## Atomic replacing rename (rename(2)): for a file written beside its target.
func rename_over(src: String, dst: String) -> Error:
	var g := _gate("rename_over")
	if g.err != OK:
		return g.err
	if is_link(src) or is_link(dst):
		return ERR_FILE_CANT_WRITE
	return OK if DirAccess.rename_absolute(src, dst) == OK else ERR_FILE_CANT_WRITE


func remove_file(path: String) -> Error:
	if not exists_any(path):
		return OK
	var g := _gate("remove")
	if g.err != OK:
		return g.err
	return OK if DirAccess.remove_absolute(path) == OK else ERR_FILE_CANT_WRITE


## Sets a file's modification time to `mtime_ns` (decimal nanoseconds since the epoch, as
## `stat %.9Y` gives without the point), without following a link; checked afterwards.
func set_mtime_ns(path: String, mtime_ns: String) -> Error:
	var g := _gate("set_mtime")
	if g.err != OK:
		return g.err
	if not RegEx.create_from_string("^[0-9]{10,20}$").search(mtime_ns) or is_link(path) or not FileAccess.file_exists(path):
		return ERR_INVALID_PARAMETER
	var stamp := "@%s.%s" % [mtime_ns.left(mtime_ns.length() - 9), mtime_ns.right(9)]
	if SafeExec.execute("touch", ["-m", "-h", "-c", "-d", stamp, "--", path]) != 0:
		return ERR_FILE_CANT_WRITE
	var out: Array = []
	if SafeExec.execute("stat", ["-c", "%.9Y", "--", path], out) != 0 or (out[0] as String).strip_edges().replace(".", "") != mtime_ns:
		return ERR_FILE_CANT_WRITE
	return OK


## Removes an empty folder (rmdir); a folder with anything in it is refused.
func remove_dir_empty(path: String) -> Error:
	if not exists_any(path):
		return OK
	var g := _gate("remove_dir")
	if g.err != OK:
		return g.err
	if is_link(path) or SafeExec.execute("rmdir", ["--", path]) != 0:
		return ERR_FILE_CANT_WRITE
	return OK


## Removes a folder tree this updater created. Links inside are removed, never followed. A link
## given as the root is refused.
func remove_tree(path: String) -> Error:
	if not exists_any(path):
		return OK
	if is_link(path):
		return ERR_FILE_CANT_WRITE
	var g := _gate("remove_tree")
	if g.err != OK:
		return g.err
	return OK if _rm(path) else ERR_FILE_CANT_WRITE


static func _rm(path: String) -> bool:
	FileAccess.set_unix_permissions(path, 448)
	var d := DirAccess.open(path)
	if d == null:
		return false
	d.include_hidden = true
	var ok := true
	for n: String in d.get_files():
		ok = DirAccess.remove_absolute(path.path_join(n)) == OK and ok
	for n: String in d.get_directories():
		var sub := path.path_join(n)
		ok = (DirAccess.remove_absolute(sub) == OK if d.is_link(sub) else _rm(sub)) and ok
	return DirAccess.remove_absolute(path) == OK and ok
