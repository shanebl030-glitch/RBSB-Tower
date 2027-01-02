## Owner report 8146982663 / James 8147417833: the game shows which save slot the open tower
## belongs to, in the top bar and in the Save and Load dialogs, and each slot says enough (game day
## and time, people, how many are named) to tell two towers apart. Saving to one slot and loading
## another by accident should never be invisible.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_current_slot_saves")
var SETTINGS := TestCase.scratch("it_current_slot_settings.cfg")

var game: GameController


func before_each() -> void:
	_clean()
	GameController.save_dir_override = SAVE_DIR
	GameController.settings_path_override = SETTINGS
	GameController.people_atlas_dir_override = "user://no_private_people_atlas"
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(5)


func after_each() -> void:
	if is_instance_valid(game):
		game.queue_free()
	await wait_frames(2)
	GameController.save_dir_override = ""
	GameController.people_atlas_dir_override = ""
	GameController.settings_path_override = ""
	_clean()


func _clean() -> void:
	var d := DirAccess.open(SAVE_DIR)
	if d != null:
		for f: String in d.get_files():
			d.remove(f)
	if FileAccess.file_exists(SETTINGS):
		DirAccess.remove_absolute(SETTINGS)


func _node(n: String) -> Node:
	return game.find_child(n, true, false)


func _slot_label() -> String:
	var l := _node("SlotLabel") as Label
	return l.text if l != null and l.is_visible_in_tree() else "<no slot label>"


func _row_text(slot: int) -> String:
	var row := _node("Slot%d" % slot)
	if row == null:
		return "<no row>"
	var parts: Array[String] = []
	for c: Node in row.find_children("*", "Label", true, false):
		parts.append((c as Label).text)
	return " | ".join(parts)


func _people_tower() -> void:
	game.start_new_game()
	game.set_speed(SimClock.Speed.PAUSED)
	await wait_frames(2)
	check_eq(DemoTowers.people_tower(game.build_at), "", "demo tower builds")
	game.close_all_modals()
	game.sim.stage_full_occupancy()
	game.run_ticks(11 * 3600 - game.state.clock.seconds)
	await wait_frames(2)


func test_a_new_tower_is_not_saved_yet() -> void:
	await _people_tower()
	check_eq(_slot_label(), "Not saved yet", "the top bar says the tower has no slot yet")
	game.open_save_dialog()
	await wait_frames(2)
	for slot in range(1, SaveStore.SLOT_COUNT + 1):
		check(not _row_text(slot).contains("This tower"), "slot %d is not marked as this tower" % slot)


func test_saving_marks_the_slot_in_the_top_bar_and_the_dialogs() -> void:
	await _people_tower()
	var ids: Array[int] = []
	for p: Person in game.sim.people.values():
		if p.is_tenant():
			ids.append(p.id)
	ids.sort()
	check_eq(game.rename_person(ids[0], "Ross"), "", "a name")
	check(game.save_to_slot(2), "saved to slot 2")
	await wait_frames(2)
	check_eq(_slot_label(), "Slot 2", "the top bar names the slot")
	game.open_save_dialog()
	await wait_frames(2)
	var row2 := _row_text(2)
	check(row2.contains("This tower"), "slot 2 is marked as this tower: %s" % row2)
	check(row2.contains(game.state.clock.label()), "with its game day and time: %s" % row2)
	check(row2.contains("%d people (1 named)" % game.sim.people.size()), "people and how many are named: %s" % row2)
	check(not _row_text(1).contains("This tower"), "slot 1 is not")
	game.close_all_modals()
	await wait_frames(2)
	# Saving the same tower to another slot moves the mark there.
	check(game.save_to_slot(3), "saved to slot 3 as well")
	await wait_frames(2)
	check_eq(_slot_label(), "Slot 3", "the top bar follows the last save")


func test_loading_marks_the_loaded_slot_and_a_new_game_clears_it() -> void:
	await _people_tower()
	check(game.save_to_slot(1), "slot 1 saved")
	game.run_ticks(3600)
	check(game.save_to_slot(3), "slot 3 saved an hour later")
	check(game.load_from_slot(1), "slot 1 loaded")
	await wait_frames(2)
	check_eq(_slot_label(), "Slot 1", "the top bar names the loaded slot")
	game.open_load_dialog()
	await wait_frames(2)
	check(_row_text(1).contains("This tower"), "the Load dialog marks slot 1: %s" % _row_text(1))
	check(not _row_text(3).contains("This tower"), "not slot 3")
	check(_row_text(1) != _row_text(3), "the two slots read differently (day and time)")
	game.close_all_modals()
	await wait_frames(2)
	game.start_new_game()
	await wait_frames(2)
	check_eq(_slot_label(), "Not saved yet", "a new game has no slot")


func test_a_failed_load_keeps_the_open_towers_slot() -> void:
	await _people_tower()
	check(game.save_to_slot(2), "slot 2 saved")
	var f := FileAccess.open(game.store.slot_path(1), FileAccess.WRITE)
	f.store_string("not a save")
	f.close()
	check(not game.load_from_slot(1), "a damaged slot does not load")
	game.close_all_modals()
	await wait_frames(2)
	check_eq(_slot_label(), "Slot 2", "the open tower still belongs to slot 2")
