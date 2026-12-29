## PKG2: the import as the player does it, through the real game scene. Main menu → "Import from
## an Earlier Beta" → choose a slot for each tower → Import → the towers load with their names,
## the earlier beta's folder is unchanged and a backup was made first. Synthetic towers only.
## Created By Shane BlackbuRn
extends TestCase

var ROOT := ProjectSettings.globalize_path(TestCase.scratch("pkg2_flow"))
var SRC := ROOT.path_join("RBSB-Tower")
var DST := ROOT.path_join("RBSB-Tower-Beta")
var rules := GameRules.load_default()
var game: GameController


func before_each() -> void:
	OS.execute("chmod", ["-R", "u+w", ROOT])
	TestCase.remove_tree(ROOT)
	DirAccess.make_dir_recursive_absolute(DST.path_join("saves"))
	_named_save(SRC, 1, ["Ross", "Sam"])
	_named_save(SRC, 2, ["Michele"])
	GameController.save_dir_override = DST.path_join("saves")
	GameController.settings_path_override = DST.path_join("settings.cfg")
	GameController.people_atlas_dir_override = "user://no_private_people_atlas"
	GameController.import_source_override = SRC
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(5)


func after_each() -> void:
	if is_instance_valid(game):
		game.queue_free()
	await wait_frames(2)
	GameController.save_dir_override = ""
	GameController.settings_path_override = ""
	GameController.people_atlas_dir_override = ""
	GameController.import_source_override = ""
	OS.execute("chmod", ["-R", "u+w", ROOT])
	TestCase.remove_tree(ROOT)


func _named_save(root: String, slot: int, names: Array) -> void:
	var state := TowerState.new(rules)
	for p: Array in [["lobby", 0, 0], ["lobby", 6, 0], ["lobby", 12, 0], ["office", 0, 1], ["office", 8, 1]]:
		state.build(p[0], p[1], p[2])
	state.build("lift", 9, 0, 2)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var ids: Array = sim.people.keys()
	ids.sort()
	var k := 0
	for pid: int in ids:
		if k < names.size() and sim.can_rename(sim.people[pid]):
			sim.set_person_name(pid, names[k])
			k += 1
	DirAccess.make_dir_recursive_absolute(root.path_join("saves"))
	SaveStore.new(rules, root.path_join("saves")).save_slot(slot, state, sim)


func _press(b: Button) -> void:
	var pos := b.get_global_rect().get_center()
	var m := InputEventMouseMotion.new()
	m.position = pos
	tree.root.push_input(m, true)
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = pos
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		tree.root.push_input(e, true)


func _tree(root: String) -> Dictionary:
	var out := {}
	for d: String in [root, root.path_join("saves")]:
		for n: String in DirAccess.get_files_at(d):
			var st: Array = []
			OS.execute("stat", ["-c", "%a %.9Y %s", d.path_join(n)], st)
			out[d.path_join(n)] = (st[0] as String).strip_edges() + UpdaterIO.sha256_file(d.path_join(n))
	return out


func _dialog() -> Dialogs.ImportDialog:
	return game.modal_host.find_child("ImportDialog", true, false) as Dialogs.ImportDialog


func test_the_main_menu_offers_the_import_and_the_dialog_lists_the_earlier_towers() -> void:
	var b: Button = game.modal_host.find_child("ImportButton", true, false)
	check(b != null and b.visible and not b.disabled, "main menu has an enabled Import button")
	var load_b: Button = game.modal_host.find_child("LoadGameButton", true, false)
	check(load_b.disabled, "nothing to load yet")
	_press(b)
	await wait_frames(4)
	var d := _dialog()
	check(d != null, "the import dialog opened")
	if d == null:
		return
	var text := _all_text(d)
	check(text.contains("2 named"), "slot 1 shows its two names: %s" % text)
	check(text.contains("1 named"), "slot 2 shows its name")
	check(text.contains("backup"), "the dialog says a backup is made first")
	var t1: OptionButton = d.find_child("Target1", true, false)
	var t3: OptionButton = d.find_child("Target3", true, false)
	check(t1 != null and not t1.disabled, "slot 1 can be given a destination")
	check(t3 != null and t3.disabled, "the empty slot 3 can't")
	check_eq(t1.get_item_text(t1.selected), "Skip", "nothing is chosen until the player chooses")
	var imp: Button = d.find_child("ImportNowButton", true, false)
	check(imp.disabled, "Import is disabled until something is chosen")


func test_importing_two_towers_through_the_dialog_keeps_their_names_and_the_source() -> void:
	var src_before := _tree(SRC)
	_press(game.modal_host.find_child("ImportButton", true, false))
	await wait_frames(4)
	var d := _dialog()
	var t1: OptionButton = d.find_child("Target1", true, false)
	var t2: OptionButton = d.find_child("Target2", true, false)
	t1.select(_item(t1, "Into slot 3"))
	t1.item_selected.emit(t1.selected)
	t2.select(_item(t2, "Into slot 3"))
	t2.item_selected.emit(t2.selected)
	await wait_frames(2)
	var imp: Button = d.find_child("ImportNowButton", true, false)
	check(imp.disabled, "two towers into one slot: Import stays disabled")
	check(_all_text(d).contains("same slot"), "and the dialog says why")
	t2.select(_item(t2, "Into slot 1"))
	t2.item_selected.emit(t2.selected)
	await wait_frames(2)
	check(not imp.disabled, "distinct slots: Import enabled")
	_press(imp)
	await wait_frames(6)
	var msg := _all_text(game.modal_host)
	check(msg.contains("Import complete"), "the result is shown: %s" % msg)
	check(DirAccess.get_directories_at(DST.path_join("backups")).size() == 1, "one backup made before the copy")
	check_eq(_tree(SRC), src_before, "the earlier beta's folder is unchanged")
	var load_b: Button = game.modal_host.find_child("LoadGameButton", true, false)
	check(load_b != null and not load_b.disabled, "the main menu now offers Load Game")
	check(game.load_from_slot(3), "slot 3 loads")
	for n: String in ["Ross", "Sam"]:
		check_eq(game.sim.find_people(n).size(), 1, "%s found in slot 3" % n)
	check(game.load_from_slot(1), "slot 1 loads")
	check_eq(game.sim.find_people("Michele").size(), 1, "Michele found in slot 1")


## PKG2.1: a slot's healthy, different backup has its own row and its own target, Skip by default,
## labelled with its save time and format; it can't share a slot with anything; it imports as an
## ordinary save and the result says which tower came from a backup.
func test_a_slots_backup_can_be_imported_into_its_own_slot() -> void:
	_named_save(SRC, 1, ["Lena"]) # slot 1's save is now Lena's tower; Ross and Sam's is its .bak
	var src_before := _tree(SRC)
	_press(game.modal_host.find_child("ImportButton", true, false))
	await wait_frames(4)
	var d := _dialog()
	var row: Node = d.find_child("Source1Backup", true, false)
	check(row != null, "slot 1's backup has its own row")
	check(d.find_child("Source2Backup", true, false) == null, "slot 2 has no separate backup, so no row")
	if row == null:
		return
	var row_text := _all_text(row)
	check(row_text.contains("backup") and row_text.contains("saved ") and row_text.contains("format "),
			"labelled as the backup, with its save time and format: %s" % row_text)
	check(row_text.contains("2 named"), "it is the earlier tower, Ross and Sam: %s" % row_text)
	var tb: OptionButton = d.find_child("Target1Backup", true, false)
	var t1: OptionButton = d.find_child("Target1", true, false)
	check_eq(tb.get_item_text(tb.selected), "Skip", "never chosen by default")
	var imp: Button = d.find_child("ImportNowButton", true, false)
	t1.select(_item(t1, "Into slot 1"))
	t1.item_selected.emit(t1.selected)
	tb.select(_item(tb, "Into slot 1"))
	tb.item_selected.emit(tb.selected)
	await wait_frames(2)
	check(imp.disabled, "the save and its backup into one slot: Import stays disabled")
	check(_all_text(d).contains("same slot"), "and the dialog says why")
	tb.select(_item(tb, "Into slot 3"))
	tb.item_selected.emit(tb.selected)
	await wait_frames(2)
	check(not imp.disabled, "distinct slots: Import enabled")
	_press(imp)
	await wait_frames(6)
	var msg := _all_text(game.modal_host)
	check(msg.contains("Import complete"), "the result is shown: %s" % msg)
	check(msg.contains("backup of slot 1") and msg.contains("slot 3"), "the result names the backup's new slot: %s" % msg)
	check_eq(_tree(SRC), src_before, "the earlier beta's folder is unchanged")
	check(not FileAccess.file_exists(DST.path_join("saves/slot_2.rbsbsave")), "nothing else was imported")
	check(game.load_from_slot(1), "slot 1 loads")
	check_eq(game.sim.find_people("Lena").size(), 1, "Lena found in slot 1")
	check(game.load_from_slot(3), "slot 3 loads")
	for n: String in ["Ross", "Sam"]:
		check_eq(game.sim.find_people(n).size(), 1, "%s found in slot 3" % n)


func test_an_occupied_slot_is_not_offered() -> void:
	_named_save(DST, 2, [])
	game.show_main_menu()
	await wait_frames(3)
	_press(game.modal_host.find_child("ImportButton", true, false))
	await wait_frames(4)
	var t1: OptionButton = _dialog().find_child("Target1", true, false)
	var offered: PackedStringArray = []
	for i in t1.item_count:
		offered.append(t1.get_item_text(i))
	check(not offered.has("Into slot 2"), "slot 2 holds a tower, so it isn't offered: %s" % str(offered))
	check(offered.has("Into slot 1") and offered.has("Into slot 3"), "the free slots are")


func _item(o: OptionButton, text: String) -> int:
	for i in o.item_count:
		if o.get_item_text(i) == text:
			return i
	return -1


func _all_text(n: Node) -> String:
	var s := ""
	if n is Label:
		s += (n as Label).text + "\n"
	elif n is Button:
		s += (n as Button).text + "\n"
	for c: Node in n.get_children():
		s += _all_text(c)
	return s


func test_a_standalone_build_has_no_import_button() -> void:
	GameController.import_source_override = ""
	check_eq(OS.get_user_data_dir().get_file(), "RBSB-Tower", "tests run with the standalone data folder")
	game.show_main_menu()
	await wait_frames(3)
	var b: Button = game.modal_host.find_child("ImportButton", true, false)
	check(b == null, "no Import button: its own folder is the standalone one")
