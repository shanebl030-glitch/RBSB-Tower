## Slice U4 save protection (docs/RETROFIT-PROPOSAL.md §6.1 and §15): the first time a slot holding
## format 8 or older is about to be overwritten by a format 9 save (a lift through a room), the old
## file is copied, verified and kept as slot_N.pre-9-K.rbsbsave, never overwritten. A 7 -> 9 step
## makes only that copy; the U3 v7 copy stays exactly as it was for 7 -> 8. Failures change nothing.
## Created By Shane BlackbuRn
extends TestCase

var DIR := TestCase.scratch("test_u4_saves")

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


## level 7: no shared cell; 8: a shaft in the lobby; 9: also a shaft through the café.
func _tower(level: int, cafe_bay: int = 20) -> TowerState:
	var s := TowerState.new(rules)
	check(s.build("lobby", 0, 0).is_ok(), "lobby")
	check(s.build("cafe", cafe_bay, 0).is_ok(), "café")
	check(s.build("lift", 50, 0, 3).is_ok(), "outside shaft")
	if level >= 8:
		check(s.build("lift", 2, 0, 3).is_ok(), "shaft in the lobby")
	if level >= 9:
		check(s.build("lift", cafe_bay + 2, 0, 3).is_ok(), "shaft through the café")
	return s


func test_the_first_format_9_save_over_format_8_keeps_a_verified_pre_9_copy() -> void:
	check(store.save_slot(1, _tower(8)).ok, "format 8 save")
	var old := _bytes(store.slot_path(1))
	var w := store.save_slot(1, _tower(9))
	check(w.ok, "format 9 save: %s" % w.error)
	check_eq(_version(store.slot_path(1)), 9, "the slot is format 9")
	var copy := store.pre9_path(1)
	check(copy.ends_with("slot_1.pre-9-1.rbsbsave"), "numbered pre-9 copy: %s" % copy)
	check_eq(_bytes(copy), old, "byte for byte the format 8 save")
	check(SaveCodec.decode(FileAccess.get_file_as_string(copy), rules).ok, "and it still loads")
	check(store.save_slot(1, _tower(9)).ok, "another format 9 save")
	check_eq(store.pre9_copies(1).size(), 1, "no further copy while it stays format 9")


func test_a_7_to_9_step_makes_only_the_pre_9_copy_and_7_to_8_keeps_the_v7_rule() -> void:
	check(store.save_slot(1, _tower(7)).ok, "format 7")
	var old := _bytes(store.slot_path(1))
	check(store.save_slot(1, _tower(9)).ok, "straight to format 9")
	check_eq(store.pre9_copies(1).size(), 1, "one pre-9 copy")
	check_eq(_bytes(store.pre9_path(1)), old, "holding the format 7 file")
	check_eq(store.pre_upgrade_copies(1).size(), 0, "and no v7 copy")
	check(store.save_slot(2, _tower(7)).ok, "slot 2 format 7")
	check(store.save_slot(2, _tower(8)).ok, "slot 2 format 8")
	check_eq(store.pre_upgrade_copies(2).size(), 1, "7 -> 8 still makes the v7 copy")
	check_eq(store.pre9_copies(2).size(), 0, "and no pre-9 copy")


func test_a_failed_pre_9_copy_or_interrupted_save_leaves_the_slot_untouched() -> void:
	check(store.save_slot(1, _tower(8)).ok, "format 8")
	var old := _bytes(store.slot_path(1))
	store.fail_pre_upgrade_copy = true
	var w := store.save_slot(1, _tower(9))
	check(not w.ok and w.error.contains("Nothing was changed"), "refused with a reason: %s" % w.error)
	check_eq(_bytes(store.slot_path(1)), old, "slot untouched")
	check_eq(store.pre9_copies(1).size(), 0, "no partial copy")
	check(not FileAccess.file_exists(store.temp_path(1)), "no temporary file")
	store.fail_pre_upgrade_copy = false
	store.fail_after_step = 3
	check(not store.save_slot(1, _tower(9)).ok, "interrupted")
	check_eq(_bytes(store.slot_path(1)), old, "still untouched")
	store.fail_after_step = -1
	check(store.save_slot(1, _tower(9)).ok, "retry")
	check_eq(store.pre9_copies(1).size(), 1, "the identical copy is reused")


func test_9_8_9_cycles_keep_every_copy_and_never_overwrite_one() -> void:
	check(store.save_slot(1, _tower(8)).ok, "8")
	var first := _bytes(store.slot_path(1))
	check(store.save_slot(1, _tower(9)).ok, "9")
	check(store.save_slot(1, _tower(8, 30)).ok, "back to 8 (another layout)")
	var second := _bytes(store.slot_path(1))
	check(store.save_slot(1, _tower(9, 30)).ok, "9 again")
	var copies := store.pre9_copies(1)
	check_eq(copies.size(), 2, "two copies: %s" % copies)
	if copies.size() == 2:
		check_eq(_bytes(copies[0]), first, "the first is untouched")
		check_eq(_bytes(copies[1]), second, "the second is the newer timeline")
		check_eq(store.pre9_path(1), copies[1], "the newest is the current pre-9 snapshot")
