## Strict reader for update archives (SAFE-UPDATES-DESIGN §7.3, §14.3 (c), (d)).
##
## Accepts only gzip around a POSIX ustar stream laid out exactly as the verified manifest says:
## - the top folder entry, then each file in manifest order, with exact sizes;
## - zero padding;
## - two end blocks, then zero padding to the exact tar_bytes.
##
## How it reads:
## - Decompression streams (StreamPeerGZIP) and stops at tar_bytes. PackedByteArray.
##   decompress_dynamic is NOT used: on Godot 4.7.2 it never returns when data follows the gzip
##   stream (measured).
## - Files are written by this reader into a staging folder it creates itself (exclusive mkdir,
##   mode 0700). Each path is checked not to exist, as a file, folder or symlink, before it is
##   opened. Godot has no O_NOFOLLOW (§14.3 (d)), so this check plus the fresh private folder
##   stand in for it.
## - Modes come from the manifest. Each file is re-read and hashed after writing.
## - Everything is flushed with coreutils `sync FILE... DIR PARENT`, because Godot never fsyncs.
## - The folder is then made read-only (0500).
## - Any failure removes the staging folder and changes nothing else.
## Created By Shane BlackbuRn
class_name UstarReader
extends RefCounted

const CHUNK := 65536
const MAGIC := "7573746172003030" # "ustar\0" + "00"


static func extract(archive_path: String, manifest: Dictionary, staging_parent: String, staging_name: String = "",
		io: UpdaterIO = null) -> UpdaterResult:
	if io == null:
		io = UpdaterIO.new()
	var arch: Dictionary = manifest.archive
	archive_path = ProjectSettings.globalize_path(archive_path)
	staging_parent = ProjectSettings.globalize_path(staging_parent)
	if not DirAccess.dir_exists_absolute(staging_parent) or _is_link(staging_parent):
		return UpdaterResult.failure("staging_parent_invalid", "The staging folder's parent is missing or is a link.")
	var f := FileAccess.open(archive_path, FileAccess.READ)
	if f == null:
		return UpdaterResult.failure("archive_missing", "The update archive cannot be opened.")
	if f.get_length() != arch.bytes:
		return UpdaterResult.failure("archive_size", "The update archive is %d bytes, not the %d bytes the signed description says." % [f.get_length(), arch.bytes])
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	while f.get_position() < f.get_length():
		var part := f.get_buffer(CHUNK)
		if part.is_empty():
			return UpdaterResult.failure("archive_missing", "The update archive could not be read.")
		h.update(part)
	if h.finish().hex_encode() != arch.sha256:
		return UpdaterResult.failure("archive_digest", "The update archive does not match its signed SHA-256; it was changed or damaged.")
	var name := staging_name if staging_name != "" else "staging-" + Crypto.new().generate_random_bytes(8).hex_encode()
	if not UpdateManifest.is_name(name, 64):
		return UpdaterResult.failure("staging_failed", "Invalid staging folder name.")
	var folder := staging_parent.path_join(name)
	if _exists(folder):
		return UpdaterResult.failure("staging_exists", "A staging folder of that name already exists; it was left alone.")
	# Exclusive create, then 0700, read back with owner and mode (James 8076232906 point 2):
	# nothing is written until the folder is proven private.
	var made := io.mkdir_private(folder)
	if made != OK:
		if made != ERR_ALREADY_EXISTS:
			io.remove_tree(folder)
		return UpdaterResult.failure("staging_exists" if made == ERR_ALREADY_EXISTS else "staging_failed",
				"The staging folder could not be created as a private folder (%s)." % error_string(made))
	var result := _unpack(f, manifest, folder, io)
	if result.ok:
		result = _finish(manifest, folder, staging_parent, io)
	if not result.ok:
		if io.remove_tree(folder) != OK and not io.killed:
			result.error += " The partial staging folder could not be removed: %s" % folder
		return result
	return UpdaterResult.success(folder)


## Checks a staged or installed version folder against its verified manifest:
## - a real folder (not a link);
## - exactly the manifest's files, with no extra entries, links or sub-folders;
## - every entry owned by this user (one `stat` call, never following links);
## - each file a regular file with its signed mode, size and SHA-256;
## - the folder's own mode: 0500 when `sealed` (accepted, placed or activated); 0500 or 0700 when
##   transitional, the brief window inside a journaled move (James 8077064547 point 1).
## A 0500 folder does not stop its owner from rewriting a 0644 file inside it, so this runs on every
## retry and must run before activation (SU3). Any difference fails closed.
static func verify_staged(folder: String, manifest: Dictionary, sealed := true, io: UpdaterIO = null) -> UpdaterResult:
	var bad := func(why: String) -> UpdaterResult: return UpdaterResult.failure("staged_files_changed", why)
	if io == null:
		io = UpdaterIO.new()
	if manifest.is_empty() or _is_link(folder) or not DirAccess.dir_exists_absolute(folder):
		return bad.call("The version folder is missing or is a link.")
	var d := DirAccess.open(folder)
	if d == null:
		return bad.call("The version folder cannot be read.")
	d.include_hidden = true
	var files: Array = manifest.files
	if not d.get_directories().is_empty() or d.get_files().size() != files.size():
		return bad.call("The version folder holds files the signed description does not list.")
	var args := PackedStringArray(["-c", "%u %f", "--", folder])
	for e: Dictionary in files:
		args.append(folder.path_join(e.path))
	var out: Array = []
	if SafeExec.execute("stat", args, out) != 0:
		return bad.call("A file listed in the signed description is missing.")
	var rows := (out[0] as String).strip_edges().split("\n")
	if rows.size() != files.size() + 1:
		return bad.call("The version folder could not be checked.")
	var me := str(io.uid())
	# %f is the raw st_mode in hex: type bits and permission bits, independent of the locale.
	var top := rows[0].split(" ")
	if top.size() != 2 or top[0] != me or UpdaterIO.kind_from_hex(top[1]) != "dir":
		return bad.call("The version folder is not a folder owned by this user.")
	var dmode := top[1].hex_to_int() & 511
	if not (dmode == 320 or (not sealed and dmode == 448)):
		return bad.call("The version folder has mode %o, not the read-only 500." % dmode)
	for i in files.size():
		var e: Dictionary = files[i]
		var row := rows[i + 1].split(" ")
		if row.size() != 2 or row[0] != me or UpdaterIO.kind_from_hex(row[1]) != "file":
			return bad.call("%s is not a regular file owned by this user." % e.path)
		if row[1].hex_to_int() & 511 != (493 if e.mode == "0755" else 420):
			return bad.call("%s has mode %o, not %s." % [e.path, row[1].hex_to_int() & 511, (e.mode as String).substr(1)])
		var p := folder.path_join(e.path)
		if FileAccess.get_size(p) != e.bytes or UpdaterIO.sha256_file(p) != e.sha256:
			return bad.call("%s does not match its signed SHA-256." % e.path)
	return UpdaterResult.success(folder)


static func _unpack(f: FileAccess, manifest: Dictionary, folder: String, io: UpdaterIO) -> UpdaterResult:
	var tar := _TarStream.new(manifest, folder, io)
	var gz := StreamPeerGZIP.new()
	if gz.start_decompression(false, CHUNK) != OK:
		return UpdaterResult.failure("bad_compression", "Decompression could not start.")
	f.seek(0)
	var pending := PackedByteArray()
	var stalls := 0
	while true:
		if pending.is_empty():
			if f.get_position() >= f.get_length():
				break
			pending = f.get_buffer(CHUNK)
		var put := gz.put_partial_data(pending)
		if put[0] != OK:
			tar.close()
			return UpdaterResult.failure("bad_compression", "The archive's compressed data is damaged.")
		var used: int = put[1]
		pending = pending.slice(used)
		var drained := _drain(gz, tar)
		if drained != "":
			tar.close()
			return tar.failure(drained)
		if used == 0:
			stalls += 1
			if stalls >= 2:
				tar.close()
				return UpdaterResult.failure("trailing_data", "There is data after the end of the compressed stream.")
		else:
			stalls = 0
	var last := _drain(gz, tar)
	if last == "":
		last = tar.finish()
	tar.close()
	if last != "":
		return tar.failure(last)
	return UpdaterResult.success()


static func _drain(gz: StreamPeerGZIP, tar: _TarStream) -> String:
	while gz.get_available_bytes() > 0:
		var got := gz.get_partial_data(mini(CHUNK, gz.get_available_bytes()))
		if got[0] != OK:
			return "bad_compression"
		var err := tar.feed(got[1])
		if err != "":
			return err
	return ""


static func _finish(manifest: Dictionary, folder: String, parent: String, io: UpdaterIO) -> UpdaterResult:
	var paths: Array = []
	for e: Dictionary in manifest.files:
		var p := folder.path_join(e.path)
		if io.chmod(p, 493 if e.mode == "0755" else 420) != OK:
			return UpdaterResult.failure("write_failed", "Could not set the mode of %s." % e.path)
		var h := HashingContext.new()
		h.start(HashingContext.HASH_SHA256)
		var r := FileAccess.open(p, FileAccess.READ)
		if r == null:
			return UpdaterResult.failure("write_failed", "Could not read back %s." % e.path)
		while r.get_position() < r.get_length():
			var part := r.get_buffer(CHUNK)
			if part.is_empty():
				return UpdaterResult.failure("write_failed", "Could not read back %s." % e.path)
			h.update(part)
		if r.get_length() != e.bytes or h.finish().hex_encode() != e.sha256:
			return UpdaterResult.failure("file_digest", "%s did not read back with its signed SHA-256." % e.path)
		paths.append(p)
	paths.append(folder)
	paths.append(parent)
	if io.sync(paths) != OK:
		return UpdaterResult.failure("sync_failed", "Could not flush the staged files to disk.")
	# The folder's final mode is metadata too: change it, then sync the folder and its parent
	# again, so the read-only mode itself is durable.
	if io.chmod(folder, 320) != OK:
		return UpdaterResult.failure("write_failed", "Could not make the staging folder read-only.")
	if io.sync([folder, parent]) != OK:
		return UpdaterResult.failure("sync_failed", "Could not flush the staging folder's mode to disk.")
	return UpdaterResult.success()


static func _is_link(path: String) -> bool:
	var d := DirAccess.open(path.get_base_dir())
	return d != null and d.is_link(path)


static func _exists(path: String) -> bool:
	return FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path) or _is_link(path)


## Removes a staging folder this reader created (regular files only; a link is removed, never
## followed).
static func _remove_tree(folder: String) -> void:
	FileAccess.set_unix_permissions(folder, 448)
	var d := DirAccess.open(folder)
	if d != null:
		d.include_hidden = true
		for n: String in d.get_files():
			DirAccess.remove_absolute(folder.path_join(n))
		for n: String in d.get_directories():
			var sub := folder.path_join(n)
			if d.is_link(sub):
				DirAccess.remove_absolute(sub)
			else:
				_remove_tree(sub)
	DirAccess.remove_absolute(folder)


## The ustar state machine, fed with decompressed bytes in any chunk sizes.
class _TarStream:
	enum S { HEADER, DATA, PAD, END2, TAIL }
	const MESSAGES := {
		"too_large": "The unpacked archive is larger than its signed size (a possible decompression bomb).",
		"truncated": "The archive ends too early.",
		"trailing_data": "There is data after the end of the archive.",
		"bad_header": "An archive header is malformed (checksum, ustar magic, link name or prefix).",
		"bad_entry_type": "The archive contains an entry that is not a plain file (link, device, special header or folder).",
		"unexpected_name": "An archive entry is not the next file the signed description lists.",
		"unexpected_entry": "The archive has more entries than the signed description lists.",
		"missing_entry": "The archive is missing a file the signed description lists.",
		"size_mismatch": "An archive entry's size differs from the signed description.",
		"bad_padding": "An archive entry is followed by non-zero padding.",
		"file_digest": "A file does not match its signed SHA-256.",
		"write_failed": "A file could not be written to the staging folder.",
		"bad_compression": "The archive's compressed data is damaged.",
	}
	var state := S.HEADER
	var buf := PackedByteArray()
	var total := 0
	var cap := 0
	var top := ""
	var files: Array = []
	var folder := ""
	## Entries accepted so far: 0 = expecting the top folder; k ≥ 1 = expecting files[k - 1].
	var done := 0
	## The file being written (index into files).
	var current := -1
	var remaining := 0
	var pad := 0
	var out: FileAccess = null
	var hash: HashingContext = null

	var io: UpdaterIO

	func _init(manifest: Dictionary, p_folder: String, p_io: UpdaterIO) -> void:
		io = p_io
		cap = manifest.archive.tar_bytes
		top = manifest.top_dir
		files = manifest.files
		folder = p_folder

	func failure(code: String) -> UpdaterResult:
		return UpdaterResult.failure(code, MESSAGES.get(code, code))

	func close() -> void:
		if out != null:
			out.close()
			out = null

	func feed(chunk: PackedByteArray) -> String:
		total += chunk.size()
		if total > cap:
			return "too_large"
		buf.append_array(chunk)
		var pos := 0
		while true:
			var avail := buf.size() - pos
			match state:
				S.DATA:
					if avail == 0:
						break
					var n := mini(avail, remaining)
					var part := buf.slice(pos, pos + n)
					out.store_buffer(part)
					if n > 0:
						hash.update(part)
					pos += n
					remaining -= n
					if remaining == 0:
						var e := _end_file()
						if e != "":
							return e
				S.PAD:
					if avail < pad:
						break
					for i in pad:
						if buf[pos + i] != 0:
							return "bad_padding"
					pos += pad
					pad = 0
					state = S.HEADER
				S.TAIL:
					for i in avail:
						if buf[pos + i] != 0:
							return "trailing_data"
					pos += avail
					break
				_:
					if avail < 512:
						break
					var block := buf.slice(pos, pos + 512)
					pos += 512
					var e := _block(block)
					if e != "":
						return e
		buf = buf.slice(pos)
		return ""

	func finish() -> String:
		if total < cap or state != S.TAIL:
			return "truncated"
		return ""

	func _block(block: PackedByteArray) -> String:
		var zero := block.count(0) == 512
		if state == S.END2:
			if not zero:
				return "trailing_data"
			state = S.TAIL
			return ""
		if zero:
			if done < files.size() + 1:
				return "missing_entry"
			state = S.END2
			return ""
		if done >= files.size() + 1:
			return "unexpected_entry"
		if not _checksum_ok(block) or block.slice(257, 265).hex_encode() != MAGIC:
			return "bad_header"
		var type := block[156]
		if type != 0x30 and type != 0x35:
			return "bad_entry_type"
		var expected: String = top + "/" + ("" if done == 0 else String(files[done - 1].path))
		var eb := expected.to_ascii_buffer()
		if eb.size() > 99:
			return "unexpected_name"
		var name_field := PackedByteArray()
		name_field.resize(100)
		for i in eb.size():
			name_field[i] = eb[i]
		if block.slice(0, 100) != name_field:
			return "unexpected_name"
		if (done == 0) != (type == 0x35):
			return "bad_entry_type"
		if block.slice(157, 257).count(0) != 100 or block.slice(345, 500).count(0) != 155:
			return "bad_header"
		var size := _octal(block.slice(124, 136))
		if size < 0:
			return "bad_header"
		var want: int = 0 if done == 0 else files[done - 1].bytes
		if size != want:
			return "size_mismatch"
		done += 1
		if done == 1:
			return ""
		current = done - 2
		var path := folder.path_join(files[current].path)
		if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path) or UstarReader._is_link(path):
			return "unexpected_name"
		if io._gate("write").err != OK: # fault injection point: one per staged file
			return "write_failed"
		out = FileAccess.open(path, FileAccess.WRITE)
		if out == null:
			return "write_failed"
		hash = HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		remaining = size
		if size == 0:
			return _end_file()
		state = S.DATA
		return ""

	func _end_file() -> String:
		var size: int = files[current].bytes
		var failed := out.get_error() != OK
		out.close()
		out = null
		if failed:
			return "write_failed"
		if hash.finish().hex_encode() != files[current].sha256:
			return "file_digest"
		pad = (512 - size % 512) % 512
		state = S.PAD if pad > 0 else S.HEADER
		return ""

	## Strict octal: digits 0–7, then only NUL or space terminators.
	static func _octal(field: PackedByteArray) -> int:
		var v := 0
		var digits := 0
		var ended := false
		for b in field:
			if b == 0 or b == 0x20:
				ended = true
			elif ended or b < 0x30 or b > 0x37:
				return -1
			else:
				v = v * 8 + (b - 0x30)
				digits += 1
		return v if digits > 0 else -1

	static func _checksum_ok(block: PackedByteArray) -> bool:
		var stored := _octal(block.slice(148, 156))
		var sum := 0
		for i in 512:
			sum += 0x20 if (i >= 148 and i < 156) else block[i]
		return stored >= 0 and stored == sum
