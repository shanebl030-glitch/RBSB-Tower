## SU2b-1: the protected set and verified snapshots (SAFE-UPDATES-DESIGN §6.1, §6.2; James
## 8077934920). Synthetic fixtures in throwaway folders only; never a real save or profile.
## Created By Shane BlackbuRn
extends TestCase

var DIR := ProjectSettings.globalize_path(TestCase.scratch("su2b_snapshot"))
var DATA := DIR.path_join("data")
var SAVES := DATA.path_join("saves")
var BACKUPS := DIR.path_join("backups")


func before_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)
	for d: String in [SAVES, BACKUPS]:
		DirAccess.make_dir_recursive_absolute(d)


func after_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)


static func _save_text(schema: int, day := 3) -> String:
	return "{\"checksum\":\"x\",\"format\":\"rbsb-tower-save\",\"schema_version\":%d,\"state\":{\"day\":%d}}" % [schema, day]


func _put(rel: String, text: String, mode := 420) -> void:
	var p := DATA.path_join(rel)
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	FileAccess.set_unix_permissions(p, mode)


## A typical data root: three categories of slot files, copies, settings and a stray file.
func _fixture() -> void:
	_put("saves/slot_1.rbsbsave", _save_text(9), 416)
	_put("saves/slot_1.rbsbsave.bak", _save_text(9, 2))
	_put("saves/slot_1.v7-1.rbsbsave", _save_text(7))
	_put("saves/slot_3.pre-9-2.rbsbsave", _save_text(8))
	_put("saves/slot_3.rbsbsave", _save_text(9, 40))
	_put("saves/slot_3.rbsbsave.tmp", "{\"format\":\"rbsb-tower-sa")
	_put("saves/notes.txt", "hello")
	_put("settings.cfg", "[display]\nfullscreen=false\n")


func _stat(p: String) -> String:
	var out: Array = []
	OS.execute("stat", ["-c", "%a %.9Y %s", p], out)
	return (out[0] as String).strip_edges()


func _originals() -> Dictionary:
	var out := {}
	for d: String in [DATA, SAVES]:
		for n: String in DirAccess.get_files_at(d):
			var p := d.path_join(n)
			out[p] = _stat(p) + " " + UpdaterIO.sha256_file(p)
	return out


func _take(io: UpdaterIO, reason := "before-test") -> UpdaterResult:
	return SaveSnapshot.take(io, DATA, BACKUPS, reason, 7, "0.2.0-beta2", "test")


func _snapshots() -> PackedStringArray:
	return DirAccess.get_directories_at(BACKUPS)


func test_the_protected_set_names_every_category_and_reports_unknown_files() -> void:
	_fixture()
	var r := SaveSnapshot.protected_set(DATA)
	check(r.ok, "read: %s" % r.error)
	var cats: Dictionary = r.value.categories
	check_eq(cats.get("saves/slot_1.rbsbsave"), "slot", "slot")
	check_eq(cats.get("saves/slot_1.rbsbsave.bak"), "bak", "backup")
	check_eq(cats.get("saves/slot_3.rbsbsave.tmp"), "tmp", "temporary")
	check_eq(cats.get("saves/slot_1.v7-1.rbsbsave"), "v7", "pre-8 copy")
	check_eq(cats.get("saves/slot_3.pre-9-2.rbsbsave"), "pre", "pre-format copy")
	check_eq(cats.get("settings.cfg"), "settings", "settings")
	check_eq(cats.get("saves/notes.txt"), "unknown", "an unknown file is copied and reported, never interpreted")
	check_eq(r.value.missing_slots, [2], "slot 2 is reported missing, distinct from empty or damaged")


func test_a_snapshot_is_complete_verified_read_only_and_keeps_metadata() -> void:
	_fixture()
	var before := _originals()
	var r := _take(UpdaterIO.new())
	check(r.ok, "taken: %s" % r.error)
	check_eq(_snapshots().size(), 1, "one snapshot")
	var snap := BACKUPS.path_join(_snapshots()[0])
	check(RegEx.create_from_string("^[0-9]{8}T[0-9]{6}Z-7-before-test$").search(_snapshots()[0]) != null, "named <UTC>-<seq>-<reason>: %s" % _snapshots()[0])
	check_eq(FileAccess.get_unix_permissions(snap), 320, "folder read-only (0500)")
	var v := SaveSnapshot.verify(snap)
	check(v.ok, "verifies: %s" % v.error)
	var m: Dictionary = v.value
	check_eq(m.files.size(), 8, "every protected and unknown file recorded")
	for e: Dictionary in m.files:
		var orig := DATA.path_join(e.path)
		var copy := snap.path_join("files").path_join(e.path)
		check_eq(UpdaterIO.sha256_file(copy), UpdaterIO.sha256_file(orig), "%s: byte-identical copy" % e.path)
		check_eq(e.sha256, UpdaterIO.sha256_file(orig), "%s: recorded digest" % e.path)
		check_eq("%o %s" % [e.mode, e.mtime_ns], " ".join(_stat(orig).split(" ").slice(0, 2)).replace(".", ""), "%s: original mode and nanosecond time recorded" % e.path)
		check_eq(FileAccess.get_unix_permissions(copy), 256, "%s: the copy is read-only (0400)" % e.path)
	check_eq(_originals(), before, "the originals are untouched: bytes, mode and time")
	check_eq(m.missing_slots, [2], "missing slot recorded")
	check_eq(m.version, "0.2.0-beta2", "active version recorded")
	check_eq(m.operation, "test", "operation recorded")


func test_each_save_is_described_from_its_header_without_loading_the_game() -> void:
	_put("saves/slot_1.rbsbsave", "")
	_put("saves/slot_2.rbsbsave", "not json at all")
	_put("saves/slot_3.rbsbsave", "{\"format\":\"something-else\"}")
	_put("saves/slot_1.rbsbsave.bak", _save_text(12))
	_put("saves/slot_2.rbsbsave.bak", _save_text(9))
	var r := _take(UpdaterIO.new())
	check(r.ok, "taken: %s" % r.error)
	var m: Dictionary = SaveSnapshot.verify(r.value).value
	var by := {}
	for e: Dictionary in m.files:
		by[e.path] = e.header
	check_eq(by["saves/slot_1.rbsbsave"].status, "empty", "empty")
	check_eq(by["saves/slot_2.rbsbsave"].status, "damaged", "not JSON: damaged")
	check_eq(by["saves/slot_3.rbsbsave"].status, "not_a_save", "another format")
	check_eq(by["saves/slot_1.rbsbsave.bak"].status, "save", "a save")
	check_eq(by["saves/slot_1.rbsbsave.bak"].schema, 12, "with its declared format, even one newer than this build supports")
	check_eq(by["saves/slot_2.rbsbsave.bak"].schema, 9, "format 9")


func test_links_folders_and_special_entries_refuse_the_snapshot() -> void:
	_fixture()
	OS.execute("ln", ["-s", "/etc/hostname", SAVES.path_join("slot_2.rbsbsave")])
	var r := _take(UpdaterIO.new())
	check(not r.ok and r.code == "unsupported_entry", "a link among the saves is refused, never followed: %s" % r.error)
	check_eq(_snapshots().size(), 0, "nothing created")
	DirAccess.remove_absolute(SAVES.path_join("slot_2.rbsbsave"))
	DirAccess.make_dir_absolute(SAVES.path_join("extra"))
	var r2 := _take(UpdaterIO.new())
	check(not r2.ok and r2.code == "unsupported_entry", "a folder among the saves is refused: %s" % r2.error)
	check_eq(_snapshots().size(), 0, "nothing created")


func test_too_little_space_is_refused_before_copying() -> void:
	_fixture()
	var io := UpdaterIO.new()
	io.fake_free_bytes = 100
	var r := _take(io)
	check(not r.ok and r.code == "low_space", "refused: %s" % r.error)
	check_eq(_snapshots().size(), 0, "nothing created")
	check(not io.op_names().has("copy"), "nothing was copied")


func test_a_kill_or_failure_at_every_operation_leaves_no_snapshot_or_a_verified_one() -> void:
	_fixture()
	var before := _originals()
	var clean := UpdaterIO.new()
	check(_take(clean).ok, "clean run")
	var seen := {}
	for mode: String in ["kill", "fail"]:
		for k in range(1, clean.ops + 1):
			before_each()
			_fixture()
			before = _originals() # the fixture is recreated, with new file times
			var io := UpdaterIO.new()
			if mode == "kill":
				io.kill_op = k
			else:
				io.fail_op = k
			var r := _take(io)
			var why := "%s at op %d" % [mode, k]
			check(SaveSnapshot.clean_partial(UpdaterIO.new(), BACKUPS).ok, "%s: partial snapshots cleaned" % why)
			var snaps := _snapshots()
			check(snaps.size() <= 1, "%s: at most one snapshot" % why)
			if snaps.size() == 1:
				check(SaveSnapshot.verify(BACKUPS.path_join(snaps[0])).ok, "%s: a snapshot that exists is complete and verifies" % why)
				seen["complete"] = true
			else:
				check(not r.ok, "%s: no snapshot means the call reported failure" % why)
				seen["none"] = true
			check_eq(_originals(), before, "%s: originals untouched" % why)
	check(seen.has("complete") and seen.has("none"), "both outcomes occur")


func test_a_save_written_during_the_snapshot_is_caught() -> void:
	_fixture()
	var io := UpdaterIO.new()
	var target := SAVES.path_join("slot_3.rbsbsave")
	# Files are copied in sorted order; saves/slot_3.rbsbsave is the 6th. The writer acts at that
	# copy: after the original was measured, before its bytes are read.
	var copies := [0]
	io.before_op = func(op: String, _n: int) -> void:
		if op == "copy":
			copies[0] += 1
		if op == "copy" and copies[0] == 6:
			var f := FileAccess.open(target, FileAccess.WRITE)
			f.store_string(_save_text(9, 41))
			f.close()
	var r := _take(io)
	check(not r.ok and r.code == "data_changed", "a file that changed while being copied is refused: %s" % r.error)
	check_eq(_snapshots().size(), 0, "nothing kept")
	check(SaveSnapshot.clean_partial(UpdaterIO.new(), BACKUPS).ok and DirAccess.get_directories_at(BACKUPS).size() == 0, "and nothing partial left")


func test_verify_detects_any_change_to_a_snapshot() -> void:
	var cases := {
		"changed copy": func(snap: String) -> void:
			var f := FileAccess.open(snap.path_join("files/saves/slot_1.rbsbsave"), FileAccess.READ_WRITE)
			f.store_8(0x5a)
			f.close()
			FileAccess.set_unix_permissions(snap.path_join("files/saves/slot_1.rbsbsave"), 256),
		"extra file": func(snap: String) -> void:
			var f := FileAccess.open(snap.path_join("files/saves/extra.txt"), FileAccess.WRITE)
			f.store_string("x")
			f.close()
			FileAccess.set_unix_permissions(snap.path_join("files/saves/extra.txt"), 256),
		"missing file": func(snap: String) -> void:
			DirAccess.remove_absolute(snap.path_join("files/settings.cfg")),
		"edited description": func(snap: String) -> void:
			var p := snap.path_join(SaveSnapshot.DESCRIPTION)
			var t := FileAccess.get_file_as_string(p).replace("\"test\"", "\"tset\"")
			var f := FileAccess.open(p, FileAccess.WRITE)
			f.store_string(t)
			f.close()
			FileAccess.set_unix_permissions(p, 256),
		"copy made writable": func(snap: String) -> void:
			FileAccess.set_unix_permissions(snap.path_join("files/saves/slot_1.rbsbsave"), 420),
	}
	for name: String in cases:
		before_each()
		_fixture()
		var snap: String = _take(UpdaterIO.new()).value
		check(SaveSnapshot.verify(snap).ok, "%s: verifies before the change" % name)
		OS.execute("chmod", ["-R", "u+w", snap])
		(cases[name] as Callable).call(snap)
		OS.execute("chmod", ["u-w", snap, snap.path_join("files"), snap.path_join("files/saves")])
		if name != "copy made writable" and name != "changed copy" and name != "extra file":
			OS.execute("find", [snap, "-type", "f", "-exec", "chmod", "0400", "{}", "+"])
		check(not SaveSnapshot.verify(snap).ok, "%s is detected" % name)


func test_an_empty_data_root_gives_an_empty_snapshot() -> void:
	var r := _take(UpdaterIO.new(), "first-start")
	check(r.ok, "taken: %s" % r.error)
	var m: Dictionary = SaveSnapshot.verify(r.value).value
	check_eq(m.files.size(), 0, "no files")
	check_eq(m.missing_slots, [1, 2, 3], "every slot missing")


## CI run 51865531707: a retry within the same second with the same sequence and reason must not
## collide with the earlier snapshot, which is kept (snapshots are never deleted).
func test_two_snapshots_with_the_same_second_sequence_and_reason_get_distinct_names() -> void:
	_fixture()
	var a := SaveSnapshot.take(UpdaterIO.new(), DATA, BACKUPS, "pre-restore", 2, "0.2.0-beta2", "restore")
	var b := SaveSnapshot.take(UpdaterIO.new(), DATA, BACKUPS, "pre-restore", 2, "0.2.0-beta2", "restore")
	var c := SaveSnapshot.take(UpdaterIO.new(), DATA, BACKUPS, "pre-restore", 2, "0.2.0-beta2", "restore")
	check(a.ok and b.ok and c.ok, "all three taken: %s / %s / %s" % [a.error, b.error, c.error])
	if a.ok and b.ok and c.ok:
		check(a.value != b.value and b.value != c.value and a.value != c.value, "distinct names")
		for s: String in [a.value, b.value, c.value]:
			check(RegEx.create_from_string(SaveSnapshot.NAME_PATTERN).search(s.get_file()) != null, "%s matches the name pattern" % s.get_file())
			check(SaveSnapshot.verify(s).ok, "%s verifies" % s.get_file())
