extends TestCase

var DIR := TestCase.scratch("test_saves")

var rules: GameRules
var store: SaveStore


func before_each() -> void:
	rules = shipped_rules()
	_clean()
	store = SaveStore.new(rules, DIR)
	check(not DirAccess.dir_exists_absolute(DIR), "Fixture folder starts empty (no stale files)")


func after_each() -> void:
	_clean()


func _clean() -> void:
	var d := DirAccess.open(DIR)
	if d == null:
		return
	for f: String in d.get_files():
		d.remove(f)
	DirAccess.remove_absolute(DIR)


func _state_with(rooms: int) -> TowerState:
	var s := TowerState.new(rules)
	for i in rooms:
		s.build("lobby", i * 6, 0)
	return s


func _write_raw(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func test_save_and_load_round_trip() -> void:
	var s := _state_with(3)
	var w := store.save_slot(1, s)
	check(w.ok, "saved: %s" % w.error)
	check(FileAccess.file_exists(store.slot_path(1)), "slot file exists")
	check(not FileAccess.file_exists(store.temp_path(1)), "no temporary file left behind")
	check(not FileAccess.file_exists(store.backup_path(1)), "no backup on first save")
	var l := store.load_slot(1)
	check(l.ok, "loaded: %s" % l.error)
	if l.ok:
		check_eq(l.state.room_count(), 3, "rooms restored")
		check_eq(l.state.balance, s.balance, "balance restored")


func test_second_save_keeps_previous_as_backup() -> void:
	store.save_slot(1, _state_with(1))
	store.save_slot(1, _state_with(2))
	var current := store.load_slot(1)
	var backup := store.load_slot(1, true)
	check(current.ok and current.state.room_count() == 2, "slot holds newest save")
	check(backup.ok and backup.state.room_count() == 1, "backup holds the previous save")


func test_interrupted_saves_preserve_existing_save() -> void:
	store.save_slot(1, _state_with(1))
	var original := FileAccess.get_file_as_string(store.slot_path(1))
	for step: int in [1, 2, 3]:
		store.fail_after_step = step
		var w := store.save_slot(1, _state_with(4))
		check(not w.ok, "step %d interruption reported" % step)
		check_eq(FileAccess.get_file_as_string(store.slot_path(1)), original, "step %d: original intact" % step)
		var l := store.load_slot(1)
		check(l.ok and l.state.room_count() == 1, "step %d: original still loads" % step)
	store.fail_after_step = -1
	# A later normal save recovers cleanly despite a stale temporary file.
	check(store.save_slot(1, _state_with(2)).ok, "save after interruptions succeeds")
	check_eq(store.load_slot(1).state.room_count(), 2, "new save in place")


func test_corrupt_slot_does_not_overwrite_valid_backup() -> void:
	store.save_slot(1, _state_with(1))
	store.save_slot(1, _state_with(2)) # backup = 1 room
	_write_raw(store.slot_path(1), "{ corrupted")
	var l := store.load_slot(1)
	check(not l.ok and not l.error.is_empty(), "corrupt slot reported")
	check(store.load_slot(1, true).ok, "backup still valid")
	check(store.save_slot(1, _state_with(3)).ok, "saving over a corrupt slot works")
	var backup := store.load_slot(1, true)
	check(backup.ok and backup.state.room_count() == 1, "valid backup not replaced by corrupt data")


func test_truncated_file_on_disk_fails_safely() -> void:
	store.save_slot(2, _state_with(3))
	var text := FileAccess.get_file_as_string(store.slot_path(2))
	_write_raw(store.slot_path(2), text.left(text.length() / 2))
	var l := store.load_slot(2)
	check(not l.ok and l.state == null, "truncated file rejected")


func test_empty_and_invalid_slots() -> void:
	check(not store.load_slot(1).ok, "empty slot reports failure")
	check(store.load_slot(1).error.contains("empty"), "empty slot message")
	check(not store.load_slot(0).ok, "slot 0 invalid")
	check(not store.save_slot(SaveStore.SLOT_COUNT + 1, _state_with(1)).ok, "slot beyond range invalid")
	check(not store.load_slot(1, true).ok, "missing backup reported")


func test_slot_info() -> void:
	store.save_slot(3, _state_with(2))
	var i := store.info(3)
	check(i.exists and i.valid, "info valid")
	check_eq(i.room_count, 2, "room count")
	check(i.saved_at_unix > 0, "timestamp present")
	var empty := store.info(1)
	check(not empty.exists, "empty slot info")
	_write_raw(store.slot_path(2), "garbage")
	var bad := store.info(2)
	check(bad.exists and not bad.valid and not bad.error.is_empty(), "corrupt slot info")


func test_oversized_file_rejected_without_reading_it_fully() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var f := FileAccess.open(store.slot_path(1), FileAccess.WRITE)
	f.store_buffer(PackedByteArray([32]).duplicate())
	f.seek(SaveCodec.MAX_FILE_BYTES + 10)
	f.store_8(32)
	f.close()
	var l := store.load_slot(1)
	check(not l.ok and l.error.contains("too large"), "oversized file rejected")


## Review finding: step 3 of save_slot read an existing slot file in full before checking its size.
## Every read of a save file now goes through one bounded reader that checks the size first.
func test_saving_over_oversized_invalid_slot_keeps_valid_backup_and_never_reads_it() -> void:
	check(store.save_slot(1, _state_with(1)).ok, "first save")
	check(store.save_slot(1, _state_with(2)).ok, "second save (backup now holds the 1-room save)")
	# Replace the main file with a huge, invalid one (sparse file just over the size limit).
	var f := FileAccess.open(store.slot_path(1), FileAccess.WRITE)
	f.store_8(32)
	f.seek(SaveCodec.MAX_FILE_BYTES + 1024)
	f.store_8(32)
	f.close()
	store.largest_read_bytes = 0
	var w := store.save_slot(1, _state_with(3))
	check(w.ok, "saving over the oversized invalid slot succeeds: %s" % w.error)
	check(store.largest_read_bytes <= SaveCodec.MAX_FILE_BYTES, "no file larger than the limit was read (largest read: %d bytes)" % store.largest_read_bytes)
	var main := store.load_slot(1)
	check(main.ok and main.state.room_count() == 3, "new save is in place")
	var backup := store.load_slot(1, true)
	check(backup.ok and backup.state.room_count() == 1, "valid 1-room backup was not replaced by the invalid file")


func test_save_store_reads_files_only_through_the_bounded_reader() -> void:
	var src := FileAccess.get_file_as_string("res://src/persistence/save_store.gd")
	check_eq(src.count("get_file_as_string("), 1, "exactly one direct read (inside _read_bounded)")
