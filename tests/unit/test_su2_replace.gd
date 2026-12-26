## SU2a / T18: replacing a folder by stage, set aside, place (SAFE-UPDATES-DESIGN §8.6), journaled.
## A kill or injected failure at every operation leaves either the old folder in place (nothing
## else) or the new folder in place with the old one intact under a unique set-aside name.
## Synthetic files only; never a real save.
## Created By Shane BlackbuRn
extends TestCase

var DIR := ProjectSettings.globalize_path(TestCase.scratch("su2_replace"))
var DEST := DIR.path_join("data/saves")
var ASIDE := DIR.path_join("data/set-aside")
var JDIR := DIR.path_join("journal")
var ROOTS := PackedStringArray([DIR])
const OLD := {"slot_1.rbsbsave": "old one", "slot_2.rbsbsave": "old two"}
const NEW := {"slot_1.rbsbsave": "new one", "slot_3.rbsbsave": "new three"}


func before_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)
	for d: String in [DEST, ASIDE, JDIR]:
		DirAccess.make_dir_recursive_absolute(d)
	_fill(DEST, OLD)


func after_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)


func _fill(dir: String, files: Dictionary) -> void:
	for n: String in files:
		var f := FileAccess.open(dir.path_join(n), FileAccess.WRITE)
		f.store_string(files[n])
		f.close()


func _read(dir: String) -> Dictionary:
	var out := {}
	if not DirAccess.dir_exists_absolute(dir):
		return out
	for n: String in DirAccess.get_files_at(dir):
		out[n] = FileAccess.get_file_as_string(dir.path_join(n))
	return out


func _bytes(files: Dictionary) -> Dictionary:
	var out := {}
	for n: String in files:
		out[n] = (files[n] as String).to_utf8_buffer()
	return out


func _replace(io: UpdaterIO, aside_name := "") -> UpdaterResult:
	return UpdateTransactions.replace_folder(io, JDIR, DEST, _bytes(NEW), ASIDE, aside_name)


func _state(why: String) -> String:
	check(Journal.recover(UpdaterIO.new(), JDIR, ROOTS).ok, "%s: recovery" % why)
	var dest := _read(DEST)
	var asides := DirAccess.get_directories_at(ASIDE)
	var extra := DirAccess.get_directories_at(DEST.get_base_dir())
	check_eq(Array(extra).filter(func(n: String) -> bool: return n != "saves" and n != "set-aside"), [], "%s: no staging folder left" % why)
	check_eq(DirAccess.get_files_at(JDIR).size(), 0, "%s: no journal left" % why)
	if dest == OLD:
		check_eq(asides.size(), 0, "%s: old in place and nothing set aside" % why)
		return "old"
	check_eq(dest, NEW, "%s: otherwise exactly the new files" % why)
	check_eq(asides.size(), 1, "%s: with one set-aside copy" % why)
	if asides.size() == 1:
		check_eq(_read(ASIDE.path_join(asides[0])), OLD, "%s: holding exactly the old files" % why)
	return "new"


func test_replace_sets_the_old_folder_aside_under_a_unique_name() -> void:
	var r := _replace(UpdaterIO.new())
	check(r.ok, "replaced: %s" % r.error)
	check_eq(_state("clean"), "new", "new in place")
	var name: String = DirAccess.get_directories_at(ASIDE)[0]
	check(RegEx.create_from_string("^[0-9]{8}T[0-9]{6}Z-[0-9]+-[0-9a-f]{8}$").search(name) != null, "set-aside name <UTC>-<seq>-<random>: %s" % name)


func test_a_kill_at_every_operation_leaves_old_or_new_with_the_old_copy_intact() -> void:
	var clean := UpdaterIO.new()
	_replace(clean)
	var seen := {}
	for k in range(1, clean.ops + 1):
		before_each()
		var io := UpdaterIO.new()
		io.kill_op = k
		_replace(io)
		seen[_state("kill at op %d" % k)] = true
	check(seen.has("old") and seen.has("new"), "both outcomes occur across %d kill points" % clean.ops)


func test_an_injected_failure_at_every_operation_is_undone() -> void:
	var clean := UpdaterIO.new()
	_replace(clean)
	for k in range(1, clean.ops + 1):
		before_each()
		var io := UpdaterIO.new()
		io.fail_op = k
		var r := _replace(io)
		var s := _state("failure at op %d" % k)
		if not r.ok:
			check_eq(s, "new" if r.info.get("committed", false) else "old", "failure at op %d: matches the commit point" % k)


func test_a_set_aside_name_collision_is_refused_and_overwrites_nothing() -> void:
	DirAccess.make_dir_absolute(ASIDE.path_join("taken"))
	_fill(ASIDE.path_join("taken"), {"keep.txt": "keep"})
	var r := _replace(UpdaterIO.new(), "taken")
	check(not r.ok and r.code == "set_aside_exists", "refused: %s" % r.error)
	check_eq(_read(DEST), OLD, "the old folder is untouched")
	check_eq(_read(ASIDE.path_join("taken")), {"keep.txt": "keep"}, "the colliding folder is untouched")
	check_eq(DirAccess.get_directories_at(ASIDE.path_join("taken")).size(), 0, "nothing nested into it")


func test_unusual_destinations() -> void:
	TestCase.remove_tree(DEST)
	check(_replace(UpdaterIO.new()).ok, "a missing destination is simply placed")
	check_eq(_read(DEST), NEW, "new files")
	check_eq(DirAccess.get_directories_at(ASIDE).size(), 0, "nothing to set aside")
	before_each()
	TestCase.remove_tree(DEST)
	DirAccess.make_dir_absolute(DEST)
	check(_replace(UpdaterIO.new()).ok, "an existing empty folder is set aside like any other")
	check_eq(_read(DEST), NEW, "new files")
	before_each()
	TestCase.remove_tree(DEST)
	_fill(DEST.get_base_dir(), {"saves": "a file"})
	var r := _replace(UpdaterIO.new())
	check(not r.ok and r.code == "bad_destination", "a file where the folder should be is refused: %s" % r.error)
	check_eq(FileAccess.get_file_as_string(DEST), "a file", "and left alone")
	before_each()
	TestCase.remove_tree(DEST)
	OS.execute("ln", ["-s", ASIDE, DEST])
	var r2 := _replace(UpdaterIO.new())
	check(not r2.ok and r2.code == "bad_destination", "a symlinked destination is refused: %s" % r2.error)


# --- SU2a hardening (James 8077064547 point 3) ------------------------------------------------

func _modes(dir: String) -> String:
	var out := "%o" % FileAccess.get_unix_permissions(dir)
	for n: String in DirAccess.get_files_at(dir):
		out += " %s=%o" % [n, FileAccess.get_unix_permissions(dir.path_join(n))]
	return out


func test_set_aside_user_data_keeps_its_original_permissions_through_crashes() -> void:
	var clean := UpdaterIO.new()
	_replace(clean)
	for k in range(0, clean.ops + 1):
		before_each()
		FileAccess.set_unix_permissions(DEST.path_join("slot_1.rbsbsave"), 416) # 0640
		FileAccess.set_unix_permissions(DEST, 488) # 0750
		var want := _modes(DEST)
		var io := UpdaterIO.new()
		io.kill_op = k if k > 0 else -1
		_replace(io)
		var s := _state("modes, kill at op %d" % k)
		if s == "old":
			check_eq(_modes(DEST), want, "kill at op %d: the old folder keeps its modes" % k)
		else:
			check_eq(_modes(ASIDE.path_join(DirAccess.get_directories_at(ASIDE)[0])), want, "kill at op %d: the set-aside copy keeps its modes" % k)


func test_a_rename_across_filesystems_is_refused_never_copied() -> void:
	var io := UpdaterIO.new()
	var other := "/dev/shm/rbsb-su2-%d" % randi()
	DirAccess.make_dir_absolute(other)
	check(DirAccess.dir_exists_absolute(other), "a second filesystem is available (/dev/shm)")
	check(io.device_of(other) != io.device_of(DIR) and io.device_of(DIR) != "", "and it really is a different device (%s vs %s)" % [io.device_of(other), io.device_of(DIR)])
	var e := io.rename_noreplace(DEST, other.path_join("saves"))
	check_eq(e, ERR_UNAVAILABLE, "refused as cross-device")
	check_eq(_read(DEST), OLD, "the source is untouched")
	check(not UpdaterIO.exists_any(other.path_join("saves")), "nothing was copied")
	var r := UpdateTransactions.replace_folder(UpdaterIO.new(), JDIR, DEST, _bytes(NEW), other)
	check(not r.ok and r.code == "different_filesystem", "a set-aside folder on another filesystem is refused up front: %s" % r.code)
	check_eq(_read(DEST), OLD, "nothing changed")
	OS.execute("rm", ["-rf", other])

