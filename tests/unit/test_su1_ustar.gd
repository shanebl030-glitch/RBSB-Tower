## SU1 / T3: the strict update-archive reader (SAFE-UPDATES-DESIGN §7.3, §14.3 (c)).
## Every malformed archive is refused with a named reason and leaves the staging parent exactly
## as it was (no folder, no file). Throwaway folders only.
## Created By Shane BlackbuRn
extends TestCase

const F := preload("res://tests/su1_fixtures.gd")

## Real filesystem paths: the reader and the shell commands below both need them.
var DIR := ProjectSettings.globalize_path(TestCase.scratch("su1_ustar"))
var PARENT := DIR.path_join("parent")
var ARCHIVE := DIR.path_join("update.tar.gz")


func before_each() -> void:
	TestCase.remove_tree(DIR)
	DirAccess.make_dir_recursive_absolute(PARENT)


func after_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)


func _write(bytes: PackedByteArray, path := ARCHIVE) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()


func _listing() -> PackedStringArray:
	var out := PackedStringArray()
	var o: Array = []
	OS.execute("find", [PARENT, "-mindepth", "1", "-printf", "%P %y %m\n"], o)
	for line: String in (o[0] as String).split("\n", false):
		out.append(line)
	out.sort()
	return out


## Builds the archive from tar bytes; the manifest describes `fs` and this exact archive file, so
## the digest check passes and the tar checks are what is under test.
func _run(tar: PackedByteArray, fs: Array = F.files(), gz := PackedByteArray(), name := "") -> UpdaterResult:
	var archive := gz if not gz.is_empty() else F.gz(tar)
	_write(archive)
	var m := F.manifest(fs, F.key(0), 5, archive)
	return UstarReader.extract(ARCHIVE, m, PARENT, name)


func _refused(r: UpdaterResult, code: String, why: String) -> void:
	check(not r.ok, "refused: %s" % why)
	check_eq(r.code, code, "%s (%s)" % [why, r.error])
	check(r.error != "", "%s has a plain reason" % why)
	check_eq(_listing(), PackedStringArray(), "%s: nothing left in the staging parent" % why)


func _entries() -> Array:
	return F.good_entries(F.files())


func _with(i: int, changes: Dictionary) -> Array:
	var es := _entries()
	var e: Dictionary = es[i].duplicate()
	e.merge(changes, true)
	es[i] = e
	return es


func test_a_correct_archive_is_staged_exactly() -> void:
	var r := _run(F.ustar(_entries()))
	check(r.ok, "extracts: %s" % r.error)
	if not r.ok:
		return
	var folder: String = r.value
	check(folder.get_base_dir() == PARENT, "inside the staging parent")
	check(folder.get_file().begins_with("staging-"), "under a fresh staging name")
	for f: Dictionary in F.files():
		var p := folder.path_join(f.path)
		check(FileAccess.get_file_as_bytes(p) == f.data, "%s content" % f.path)
		check_eq(FileAccess.get_unix_permissions(p), 493 if f.mode == "0755" else 420, "%s mode from the manifest" % f.path)
	check_eq(FileAccess.get_unix_permissions(folder), 320, "the staged folder is made read-only (0500)")
	check_eq(DirAccess.get_files_at(folder).size(), 4, "exactly the manifest's files")
	check_eq(_listing().size(), 5, "one folder and four files, nothing else")


func test_an_archive_made_by_gnu_tar_in_ustar_format_is_accepted() -> void:
	var src := DIR.path_join("src")
	DirAccess.make_dir_recursive_absolute(src.path_join(F.TOP))
	var names := PackedStringArray([F.TOP + "/"])
	for f: Dictionary in F.files():
		_write(f.data, src.path_join(F.TOP).path_join(f.path))
		names.append(F.TOP + "/" + f.path)
	var list := DIR.path_join("list.txt")
	_write(("\n".join(names) + "\n").to_utf8_buffer(), list)
	var tarfile := DIR.path_join("gnu.tar")
	var out: Array = []
	var code := OS.execute("tar", ["-C", src, "--format=ustar", "-b", "20", "--no-recursion", "--owner=0", "--group=0",
			"--numeric-owner", "--mtime=2026-12-25 00:00:00", "-cf", tarfile, "-T", list], out, true)
	check_eq(code, 0, "GNU tar ran: %s" % str(out))
	var r := _run(FileAccess.get_file_as_bytes(tarfile))
	check(r.ok, "GNU tar's ustar output is read: %s" % r.error)


func test_the_archive_size_and_digest_are_checked_before_decompressing() -> void:
	var archive := F.gz(F.ustar(_entries()))
	_write(archive)
	var m := F.manifest(F.files(), F.key(0), 5, archive)
	m.archive.bytes += 1
	_refused(UstarReader.extract(ARCHIVE, m, PARENT), "archive_size", "a size other than the manifest's")
	var flipped := archive.duplicate()
	flipped[flipped.size() / 2] ^= 0x01
	_write(flipped)
	m = F.manifest(F.files(), F.key(0), 5, archive)
	_refused(UstarReader.extract(ARCHIVE, m, PARENT), "archive_digest", "one flipped bit in the archive")


func test_names_outside_the_manifest_are_refused() -> void:
	var f1 := F.TOP + "/"
	_refused(_run(F.ustar(_with(1, {"name": "/etc/passwd"}))), "unexpected_name", "an absolute path")
	_refused(_run(F.ustar(_with(1, {"name": f1 + "../CHANGELOG.md"}))), "unexpected_name", "a '..' path")
	_refused(_run(F.ustar(_with(1, {"name": f1 + "./CHANGELOG.md"}))), "unexpected_name", "a './' path")
	_refused(_run(F.ustar(_with(1, {"name": f1 + "CHANGELOG.md\u0001"}))), "unexpected_name", "a control character")
	_refused(_run(F.ustar(_with(0, {"name": "Other/"}))), "unexpected_name", "another top folder")
	_refused(_run(F.ustar(_with(0, {"name": F.TOP + "/CHANGELOG.md", "type": "0"}))), "unexpected_name", "no top folder entry first")
	var es := _entries()
	es.insert(2, {"name": f1 + "evil.so", "data": F.text("x")})
	_refused(_run(F.ustar(es)), "unexpected_name", "an entry not in the manifest")
	es = _entries()
	es.insert(2, es[1])
	_refused(_run(F.ustar(es)), "unexpected_name", "a duplicate entry")
	es = _entries()
	var t: Dictionary = es[1]
	es[1] = es[2]
	es[2] = t
	_refused(_run(F.ustar(es)), "unexpected_name", "entries out of order")
	es = _entries()
	es.append({"name": f1 + "zzz-extra", "data": F.text("x")})
	_refused(_run(F.ustar(es)), "unexpected_entry", "an extra entry after the last manifest file")
	es = _entries()
	es.pop_back()
	_refused(_run(F.ustar(es)), "missing_entry", "a manifest file missing")


func test_every_entry_type_but_files_and_the_top_folder_is_refused() -> void:
	var kinds := {"1": "a hard link", "2": "a symlink", "3": "a character device", "4": "a block device",
			"6": "a FIFO", "x": "a PAX header", "g": "a global PAX header", "L": "a GNU long name",
			"K": "a GNU long link", "S": "a sparse file", "5": "a folder inside", "7": "a contiguous file"}
	for k: String in kinds:
		_refused(_run(F.ustar(_with(2, {"type": k}))), "bad_entry_type", kinds[k])


func test_headers_sizes_and_padding_are_strict() -> void:
	_refused(_run(F.ustar(_with(1, {"opts": {"checksum_delta": 1}}))), "bad_header", "a wrong header checksum")
	_refused(_run(F.ustar(_with(1, {"opts": {"magic": PackedByteArray([0x75, 0x73, 0x74, 0x61, 0x72, 0x20]), "version": PackedByteArray([0x20, 0])}}))),
			"bad_header", "the GNU magic instead of ustar")
	_refused(_run(F.ustar(_with(1, {"opts": {"linkname": "target"}}))), "bad_header", "a link name on a file")
	_refused(_run(F.ustar(_with(1, {"opts": {"prefix": "x"}}))), "bad_header", "a ustar prefix")
	var fs := F.files()
	var es := _entries()
	var shorter: PackedByteArray = (fs[1].data as PackedByteArray).slice(0, 1999)
	es[1] = {"name": es[1].name, "data": shorter}
	_refused(_run(F.ustar(es)), "size_mismatch", "a file one byte short")
	_refused(_run(F.ustar(_with(1, {"pad": 7}))), "bad_padding", "non-zero padding after a file")


func test_data_after_the_end_and_decompression_bombs_are_refused() -> void:
	var junk := PackedByteArray([1])
	_refused(_run(F.ustar(_entries(), {"after_end": junk})), "trailing_data", "a non-zero byte after the end blocks")
	_refused(_run(F.ustar(_entries(), {"end_blocks": 1, "pad_record": false})), "truncated", "a stream that stops after one end block")
	var tar := F.ustar(_entries())
	var extra := PackedByteArray()
	extra.resize(2 * F.RECORD)
	_refused(_run(tar + extra), "too_large", "a stream larger than tar_bytes although the payload fits")
	var bomb := PackedByteArray()
	bomb.resize(64 * 1024 * 1024)
	_refused(_run(tar + bomb), "too_large", "a 64 MiB decompression bomb")
	var gz := F.gz(tar)
	_refused(_run(tar, F.files(), gz + PackedByteArray([1, 2, 3])), "trailing_data", "bytes after the gzip stream")
	_refused(_run(tar, F.files(), gz + gz), "trailing_data", "a second gzip member")
	var bad_crc := gz.duplicate()
	bad_crc[bad_crc.size() - 6] ^= 0xff
	expected_engine_errors.append("stream_peer_gzip.cpp") # Godot's own message for a corrupt stream
	_refused(_run(tar, F.files(), bad_crc), "bad_compression", "a corrupt gzip checksum")
	_refused(_run(tar, F.files(), gz.slice(0, gz.size() / 2)), "truncated", "a cut-off archive")


func test_the_staging_folder_must_be_new_and_its_parent_real() -> void:
	var existing := PARENT.path_join("staging-taken")
	DirAccess.make_dir_absolute(existing)
	_write(F.text("keep me"), existing.path_join("note.txt"))
	var r := _run(F.ustar(_entries()), F.files(), PackedByteArray(), "staging-taken")
	check(not r.ok and r.code == "staging_exists", "a pre-existing staging folder is refused: %s" % r.error)
	check_eq(FileAccess.get_file_as_string(existing.path_join("note.txt")), "keep me", "and left exactly as it was")
	check_eq(DirAccess.get_files_at(existing).size(), 1, "nothing added to it")
	var link := DIR.path_join("link-parent")
	OS.execute("ln", ["-s", PARENT, link])
	var archive := F.gz(F.ustar(_entries()))
	_write(archive)
	var r2 := UstarReader.extract(ARCHIVE, F.manifest(F.files(), F.key(0), 5, archive), link)
	check(not r2.ok and r2.code == "staging_parent_invalid", "a symlinked staging parent is refused: %s" % r2.error)
	var r3 := UstarReader.extract(ARCHIVE, F.manifest(F.files(), F.key(0), 5, archive), DIR.path_join("missing"))
	check(not r3.ok and r3.code == "staging_parent_invalid", "a missing staging parent is refused")
