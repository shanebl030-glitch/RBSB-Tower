## Slice U3 save protection (design §12.15 R4, James's clearance 8043626329): the first time a slot
## holding an older-format save (7 or lower) is about to be overwritten by a format 8 save, the
## old file is copied, verified, and kept under a new numbered name that is never overwritten.
## A failed copy or write leaves the slot untouched. Slot reuse and 8 -> 7 -> 8 cycles each keep
## their own copy; the newest copy is the current pre-upgrade snapshot.
## Created By Shane BlackbuRn
extends TestCase

var DIR := TestCase.scratch("test_u3_saves")

var rules: GameRules
var store: SaveStore


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = 50_000_000
	_clean()
	store = SaveStore.new(rules, DIR)


func after_each() -> void:
	_clean()


func _clean() -> void:
	var d := DirAccess.open(DIR)
	if d == null:
		return
	for f: String in d.get_files():
		d.remove(f)
	DirAccess.remove_absolute(DIR)


func _bytes(path: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(path)


func _version(path: String) -> int:
	return int((JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary)["schema_version"])


func _files() -> PackedStringArray:
	var d := DirAccess.open(DIR)
	return d.get_files() if d != null else PackedStringArray()


## A plain tower (format 7); `interior` adds a shaft inside its lobby (format 8).
func _tower(lobby_bay: int, interior: bool) -> TowerState:
	var s := TowerState.new(rules)
	check(s.build("lobby", lobby_bay, 0).is_ok(), "lobby")
	check(s.build("lift", 40, 0, 3).is_ok(), "outside shaft")
	if interior:
		check(s.build("lift", lobby_bay + 3, 0, 3).is_ok(), "interior shaft")
	return s


func test_the_first_format_8_save_keeps_a_verified_copy_of_the_older_save() -> void:
	check(store.save_slot(1, _tower(0, false)).ok, "format 7 save")
	var old := _bytes(store.slot_path(1))
	check_eq(store.pre_upgrade_path(1), "", "no copy yet")
	var w := store.save_slot(1, _tower(0, true))
	check(w.ok, "format 8 save: %s" % w.error)
	check_eq(_version(store.slot_path(1)), 8, "the slot is format 8 now")
	var copy: String = store.pre_upgrade_path(1)
	check(copy.ends_with("slot_1.v7-1.rbsbsave"), "the copy has its own numbered name: %s" % copy)
	check_eq(_bytes(copy), old, "byte for byte the older save")
	check(SaveCodec.decode(FileAccess.get_file_as_string(copy), rules).ok, "and it still loads")
	check(store.save_slot(1, _tower(0, true)).ok, "another format 8 save")
	check_eq(store.pre_upgrade_copies(1).size(), 1, "no further copy while the slot stays format 8")


func test_a_failed_copy_or_write_leaves_the_slot_untouched() -> void:
	check(store.save_slot(1, _tower(0, false)).ok, "format 7 save")
	var old := _bytes(store.slot_path(1))
	store.fail_pre_upgrade_copy = true
	var w := store.save_slot(1, _tower(0, true))
	check(not w.ok, "the save is refused when the copy fails")
	check(w.error.contains("older-format") and w.error.contains("Nothing was changed"), "with a clear reason: %s" % w.error)
	check_eq(_bytes(store.slot_path(1)), old, "the slot is untouched")
	check(not FileAccess.file_exists(store.temp_path(1)), "no temporary file left")
	check_eq(store.pre_upgrade_copies(1).size(), 0, "no partial copy left")
	store.fail_pre_upgrade_copy = false
	store.fail_after_step = 3 # interrupted after the copy and the backup, before the rename
	check(not store.save_slot(1, _tower(0, true)).ok, "interrupted save")
	check_eq(_bytes(store.slot_path(1)), old, "the slot is still untouched")
	store.fail_after_step = -1
	check(store.save_slot(1, _tower(0, true)).ok, "retry succeeds")
	check_eq(store.pre_upgrade_copies(1).size(), 1, "the retry reuses the identical copy instead of adding one")


func test_slot_reuse_and_8_7_8_cycles_keep_every_copy_and_name_the_newest() -> void:
	check(store.save_slot(1, _tower(0, false)).ok, "tower A, format 7")
	var a_old := _bytes(store.slot_path(1))
	check(store.save_slot(1, _tower(0, true)).ok, "tower A, format 8")
	# The slot is reused for another tower, which later gains an interior shaft.
	check(store.save_slot(1, _tower(12, false)).ok, "tower B, format 7, same slot")
	check_eq(_version(store.slot_path(1)), 7, "format 7 again")
	var b_old := _bytes(store.slot_path(1))
	check(store.save_slot(1, _tower(12, true)).ok, "tower B, format 8")
	var copies: PackedStringArray = store.pre_upgrade_copies(1)
	check_eq(copies.size(), 2, "two copies: %s" % copies)
	if copies.size() == 2:
		check_eq(_bytes(copies[0]), a_old, "tower A's copy is preserved untouched")
		check_eq(_bytes(copies[1]), b_old, "tower B's copy is separate")
		check_eq(store.pre_upgrade_path(1), copies[1], "the newest copy is the current pre-upgrade snapshot")
	check_eq(store.pre_upgrade_copies(2).size(), 0, "other slots have none")
	check(not _files().has("slot_1.rbsbsave.tmp"), "no temporary file left")
