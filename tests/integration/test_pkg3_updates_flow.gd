## PKG3c: Updates, as the player sees them, through the real game scene. Main menu (or pause menu)
## -> Updates... -> Install from File... -> the update's version, notes and what happens to the
## saves -> Install -> (backup, the new build reads the saves, administrator password, package
## system) -> Restart Now. TEST keys only; pkexec and dpkg-query are a fake runner, and the restart
## is recorded, never performed. CI cannot show the polkit dialog: that is checked on Shano's machine.
## Created By Shane BlackbuRn
extends TestCase

const P := preload("res://tests/pkg3_fixtures.gd")

var ROOT := ProjectSettings.globalize_path(TestCase.scratch("pkg3_flow"))
var DATA := ROOT.path_join("RBSB-Tower-Beta")
var game: GameController
var calls: Array = []
var replies: Dictionary = {}
var restarts := 0


func before_each() -> void:
	OS.execute("chmod", ["-R", "u+w", ROOT])
	TestCase.remove_tree(ROOT)
	DirAccess.make_dir_recursive_absolute(DATA.path_join("saves"))
	calls.clear()
	restarts = 0
	replies = {"pkexec": {"code": 0, "output": "Installing"},
		"dpkg-query": {"code": 0, "output": "install ok installed|0.2.0~beta1"}}
	_package_mode(true)
	GameController.save_dir_override = DATA.path_join("saves")
	GameController.settings_path_override = DATA.path_join("settings.cfg")
	GameController.people_atlas_dir_override = "user://no_private_people_atlas"
	GameController.update_runner_override = func(cmd: String, args: PackedStringArray) -> Dictionary:
		calls.append([cmd, args])
		if cmd == "pkexec" and int(replies.pkexec.code) == 0:
			replies["dpkg-query"] = {"code": 0, "output": "install ok installed|0.2.0~beta2"} # the helper installed it
		return replies.get(cmd, {"code": 127, "output": ""})
	GameController.restart_override = func() -> void: restarts += 1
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
	GameController.update_install_override = null
	GameController.update_runner_override = Callable()
	GameController.restart_override = Callable()
	OS.execute("chmod", ["-R", "u+w", ROOT])
	TestCase.remove_tree(ROOT)


func _package_mode(with_trust: bool, package := true) -> void:
	var info := InstallInfo.new()
	info.mode = InstallInfo.MODE_PACKAGE if package else InstallInfo.MODE_PORTABLE
	info.channel = InstallInfo.CHANNEL_BETA if package else ""
	info.install_dir = P.install_dir(ROOT, with_trust)
	info.data_dir = DATA
	GameController.update_install_override = info


func _pkexec_calls() -> int:
	return calls.filter(func(c: Array) -> bool: return c[0] == "pkexec").size()


func _button(root: Node, button_name: String) -> Button:
	return root.find_child(button_name, true, false) as Button


func _texts(root: Node) -> String:
	var parts: PackedStringArray = []
	for l: Node in root.find_children("*", "Label", true, false):
		parts.append((l as Label).text)
	return "\n".join(parts)


## Waits for the install to finish: the dialog that replaces the progress dialog.
func _await_result(dialog_name: String) -> ModalDialog:
	for i in 600:
		var top := game.top_modal()
		if top != null and top.name == dialog_name:
			return top
		await wait_frames(1)
	return game.top_modal()


func _a_save(slot: int) -> void:
	var state := TowerState.new(game.rules)
	state.build("lobby", 0, 0)
	SaveStore.new(game.rules, DATA.path_join("saves")).save_slot(slot, state, TowerSim.new(state))


func test_the_main_and_pause_menus_offer_updates_and_nothing_checks_online() -> void:
	var updates := _button(game.top_modal(), "UpdatesButton")
	check(updates != null, "the main menu has Updates")
	updates.pressed.emit()
	await wait_frames(2)
	var d := game.top_modal()
	check_eq(str(d.name), "UpdatesDialog", "Updates opens")
	var text := _texts(d)
	check(text.contains("0.2.0~beta1"), "shows the installed version: %s" % text)
	check(text.contains("Created By Shane BlackbuRn"), "with the credit")
	check(not _button(d, "InstallFromFileButton").disabled, "Install from File is available in the set-up package")
	check(d.find_child("*Check*", true, false) == null and not text.to_lower().contains("check for updates"),
			"there is no online check (that is PKG4)")
	d.close()
	game.start_new_game()
	await wait_frames(2)
	game.open_pause_menu()
	await wait_frames(2)
	check(_button(game.top_modal(), "UpdatesButton") != null, "the pause menu has Updates")


func test_a_folder_copy_and_a_package_without_a_key_explain_why_they_cannot_install() -> void:
	_package_mode(true, false)
	game.open_updates_dialog()
	await wait_frames(2)
	var d := game.top_modal()
	check(_button(d, "InstallFromFileButton").disabled, "a folder copy cannot install packages")
	check(_texts(d).contains("Only the installed beta package"), "and says why: %s" % _texts(d))
	d.close()
	_package_mode(false)
	game.open_updates_dialog()
	await wait_frames(2)
	d = game.top_modal()
	check(_button(d, "InstallFromFileButton").disabled, "no release key: disabled")
	check(_texts(d).contains("Not set up yet"), "and labelled as not set up: %s" % _texts(d))


func test_a_signed_update_installs_after_the_save_check_and_offers_a_restart() -> void:
	_a_save(1)
	var deb := P.deb(ROOT)
	P.describe(deb, 2, 0, "Faster lifts.\nThe Manager's Office.")
	game.choose_update_file(deb)
	await wait_frames(2)
	var c := game.top_modal()
	check_eq(str(c.name), "UpdateConfirmDialog", "the update is described before anything happens")
	var text := _texts(c)
	for want: String in ["0.2.0~beta2", "0.2.0~beta1", "Faster lifts.", "The Manager's Office.", "Slot 1", "backup", "administrator password"]:
		check(text.contains(want), "it says '%s': %s" % [want, text])
	check_eq(_pkexec_calls(), 0, "nothing handed over before Install")
	_button(c, "InstallButton").pressed.emit()
	var done := await _await_result("UpdateDoneDialog")
	check_eq(str(done.name), "UpdateDoneDialog", "installed: %s" % _texts(done))
	check_eq(_pkexec_calls(), 1, "one hand-off to the helper")
	check(_texts(done).contains("0.2.0~beta2"), "names the new version")
	check(_button(done, "KeepPlayingButton") == null, "the old game does not carry on over the new files")
	_button(done, "RestartNowButton").pressed.emit()
	await wait_frames(2)
	check_eq(restarts, 1, "Restart Now restarts the game")
	check(DirAccess.get_directories_at(DATA.path_join("backups")).size() == 1, "a backup of the saves was kept")


func test_unsaved_changes_stop_the_install_with_save_first() -> void:
	game.start_new_game()
	await wait_frames(2)
	game.state.build("lobby", 20, 0)
	check(game.is_unsaved(), "the tower has unsaved changes")
	var deb := P.deb(ROOT)
	P.describe(deb)
	game.choose_update_file(deb)
	await wait_frames(2)
	_button(game.top_modal(), "InstallButton").pressed.emit()
	var m := await _await_result("MessageDialog")
	check(_texts(m).contains("Save first"), "asks to save first: %s" % _texts(m))
	check_eq(_pkexec_calls(), 0, "nothing handed over")
	check(not DirAccess.dir_exists_absolute(DATA.path_join("backups")), "nothing done at all")


func test_a_refused_file_says_why_and_changes_nothing() -> void:
	var deb := P.deb(ROOT)
	P.describe(deb, 2, 1) # signed by an untrusted test key
	game.choose_update_file(deb)
	await wait_frames(2)
	var m := game.top_modal()
	check_eq(str(m.name), "MessageDialog", "refused straight away")
	check(_texts(m).contains("not signed by a trusted key"), "says why: %s" % _texts(m))
	check_eq(_pkexec_calls(), 0, "nothing handed over")


func test_a_cancelled_password_leaves_the_game_as_it_was() -> void:
	replies["pkexec"] = {"code": 126, "output": ""}
	var deb := P.deb(ROOT)
	P.describe(deb)
	game.choose_update_file(deb)
	await wait_frames(2)
	_button(game.top_modal(), "InstallButton").pressed.emit()
	var m := await _await_result("MessageDialog")
	check(_texts(m).contains("password was not given"), "says it was cancelled: %s" % _texts(m))
	check(_texts(m).contains("unchanged"), "and that nothing changed")
	check_eq(restarts, 0, "no restart")
