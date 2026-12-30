## Automated QA scenarios that run inside the real game build. Activated only by command-line
## user arguments (after `--`), never during normal play:
##   --qa=smoke | screenshots | soak | benchmark | hints | people | people-movie | b1-pickup | p2-lift | p2-rush | p2-queue | p3-rooms
##   --qa-out=<absolute folder>      where reports and screenshots are written
##   --qa-minutes=<n>                soak duration (default 30)
##   --qa-seconds=<n>                benchmark duration (default 60)
##                                   (hints = hover-hint matrix: each HUD hint x each follow-up action)
##   --qa-overlay                    show the labelled diagnostic overlay (lifts and travellers)
##   --qa-tag=<text>                 label added to output file names (e.g. the resolution)
##   --qa-soak-rooms=<n>             soak: grow and keep a tower of about n rooms using valid,
##                                   real-input placements (0 = fully random actions)
##   --qa-capital=<n>                QA only: starting capital for this run (rules are otherwise unchanged)
##   --qa-hide=<a,b>                 benchmark profiling only: hide layers (backdrop, ground,
##                                   structure, rooms, anim, ui) to measure what each costs
##   --qa-vsync=off|on               benchmark: vsync during measurement (default off = uncapped)
##   --qa-max-fps=<n>                benchmark: frame-rate cap during measurement (default 0 = none)
##   --qa=b32-rush | b32-movie        B3.2 load-aware lift choice on the 4-shaft rush tower (stills
##                                   at 08:20/08:50 and Finances at 10:00, or a 3x clip from 08:00 with
##                                   --write-movie); --qa-dispatch=classic for the before-B3.2 choice;
##                                   --qa-zoned for the B3.3 low/high zones
##   --qa=rl1-life | rl1-movie        RL1 room life (docs/ROOM-LIFE-INVESTIGATION.md): flats in the
##                                   evening, at bedtime, asleep, waking and by day, offices at work,
##                                   at close, normal and far zoom; the movie mode films 10x, 1x and 3x
##   --qa-at=HH:MM                    zoom-compare: the time of day measured (default 08:00); with it
##                                   the mid and close views look at the flats
##   --qa=m1-founder | m1-founder-movie   M1: Shano's manager day on the demo people tower (Classic
##                                   figures): stills of each task with the inspector; the movie
##                                   follows him at 10x (--write-movie; --qa-seconds, default 60)
##   --qa=shaft-numbers | shaft-numbers-movie   numbered lift shafts (docs/SHAFT-FLOOR-NUMBERS.md):
##                                   stills by day and night at close, normal and far zoom with the
##                                   basements; the movie mode films the moving car (run with
##                                   --write-movie; --qa-seconds per segment, default 10)
##   --qa=zoom-compare               U4c/James 8055239643: the same busy tower and simulation work at
##                                   wide, mid and close zoom; --qa-seconds is per view (default 60),
##                                   --qa-speed=1|3|10 (default 1), --qa-max-fps (default 60),
##                                   --qa-rest=<s> idle pause between views (default 10)
##   --qa-office-floors=<n>          zoom-compare: office floors above the lobby (default 9; the rest
##                                   of the 29 floors are flats). More office floors, more people:
##                                   use it for the B1 600/1,000-person runs (the population is reported)
##   --qa-people-style=classic|makehuman   zoom-compare (B1): draw people in this style for the run
##                                   (only the QA profile's settings change; makehuman needs the
##                                   atlases installed, otherwise the run fails rather than measure Classic)
## QA runs use an isolated per-process folder (user://qa_runs/<pid>) so player saves are never
## touched and parallel QA runs cannot interfere; it is deleted when the run ends.
## The process exit code is 0 when the scenario passed and 1 when it failed.
class_name QaDriver
extends Node

var game: GameController
## What the running scenario is doing right now; attached to any engine error it logs.
static var current_step: String = "startup"
var scenario: String = ""
var out_dir: String = ""
var tag: String = ""
## B3.2 evidence: "classic" runs the fixed-estimate lift choice (as before B3.2) for comparison.
var dispatch: String = "load-aware"
## B3.3: --qa-zoned (b32-rush/b32-movie): split the shafts into a low and a high zone first.
var zoned := false
## B3.3: --qa-speed=1|3|10 (b32-movie): the game speed filmed (default 3).
var movie_speed := SimClock.Speed.FAST
## zoom-compare: seconds of the day to measure at (-1: 08:00).
var qa_at: int = -1
## --qa-overlay: the diagnostic overlay is shown for the whole run.
var overlay: bool = false
var qa_source := ""
var qa_find: PackedStringArray = []
var qa_import_from := ""
## PKG3c: an update package to show (its description and signature beside it); a test install folder
## to treat as the installed package (with its trust file); and whether to walk through the hand-off
## with a SIMULATED runner (never the real pkexec).
var qa_update_file := ""
var qa_update_install := ""
var qa_simulate_handoff := false
var minutes: float = 30.0
var seconds: float = 60.0
var hide_layers: PackedStringArray = PackedStringArray()
var bench_vsync: bool = false
var bench_max_fps: int = 0
var zoom_speed: int = 1
var zoom_rest: float = 10.0
## B1: people style for zoom-compare ("" = leave the setting as it is).
var people_style: String = ""
## zoom-compare: how many of floors 1-29 are offices (default 9).
var office_floors: int = 9
var soak_rooms: int = 0
var capital: int = -1
var _capture := QaErrorLog.new()
var _failures: PackedStringArray = PackedStringArray()


static func requested_scenario() -> String:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--qa="):
			return a.trim_prefix("--qa=")
	return ""


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--qa="):
			scenario = a.trim_prefix("--qa=")
		elif a.begins_with("--qa-out="):
			out_dir = a.trim_prefix("--qa-out=")
		elif a.begins_with("--qa-minutes="):
			minutes = a.trim_prefix("--qa-minutes=").to_float()
		elif a.begins_with("--qa-speed="):
			zoom_speed = a.trim_prefix("--qa-speed=").to_int()
		elif a.begins_with("--qa-rest="):
			zoom_rest = clampf(a.trim_prefix("--qa-rest=").to_float(), 0.0, 600.0)
		elif a.begins_with("--qa-seconds="):
			seconds = a.trim_prefix("--qa-seconds=").to_float()
		elif a.begins_with("--qa-soak-rooms="):
			soak_rooms = a.trim_prefix("--qa-soak-rooms=").to_int()
		elif a.begins_with("--qa-capital="):
			capital = a.trim_prefix("--qa-capital=").to_int()
		elif a.begins_with("--qa-vsync="):
			bench_vsync = a.trim_prefix("--qa-vsync=") == "on"
		elif a.begins_with("--qa-max-fps="):
			bench_max_fps = clampi(a.trim_prefix("--qa-max-fps=").to_int(), 0, 1000)
		elif a.begins_with("--qa-hide="):
			hide_layers = a.trim_prefix("--qa-hide=").split(",", false)
		elif a.begins_with("--qa-at="):
			var hm := a.trim_prefix("--qa-at=").split(":")
			if hm.size() == 2:
				qa_at = clampi(hm[0].to_int(), 0, 23) * 3600 + clampi(hm[1].to_int(), 0, 59) * 60
		elif a.begins_with("--qa-dispatch="):
			dispatch = a.trim_prefix("--qa-dispatch=")
		elif a == "--qa-zoned":
			zoned = true
		elif a.begins_with("--qa-speed="):
			movie_speed = {"1": SimClock.Speed.NORMAL, "10": SimClock.Speed.FASTEST}.get(a.trim_prefix("--qa-speed="), SimClock.Speed.FAST)
		elif a.begins_with("--qa-tag="):
			tag = a.trim_prefix("--qa-tag=")
		elif a.begins_with("--qa-office-floors="):
			office_floors = clampi(a.trim_prefix("--qa-office-floors=").to_int(), 0, 29)
		elif a.begins_with("--qa-people-style="):
			people_style = a.trim_prefix("--qa-people-style=")
		elif a == "--qa-overlay":
			overlay = true
		elif a.begins_with("--qa-source="):
			qa_source = a.trim_prefix("--qa-source=")
		elif a.begins_with("--qa-find="):
			qa_find = a.trim_prefix("--qa-find=").split(",", false)
		elif a.begins_with("--qa-import-from="):
			qa_import_from = a.trim_prefix("--qa-import-from=")
		elif a.begins_with("--qa-update-file="):
			qa_update_file = a.trim_prefix("--qa-update-file=")
		elif a.begins_with("--qa-update-install="):
			qa_update_install = a.trim_prefix("--qa-update-install=")
		elif a == "--qa-simulate-handoff":
			qa_simulate_handoff = true
	if out_dir.is_empty():
		out_dir = OS.get_user_data_dir().path_join("qa_out")
	DirAccess.make_dir_recursive_absolute(out_dir)
	OS.add_logger(_capture)
	if overlay:
		game.view.sim_layer.diagnostics = true
	_run.call_deferred()


func _run() -> void:
	await _frames(10)
	match scenario:
		"smoke":
			await _smoke()
		"screenshots":
			await _screenshots()
		"pkg-find":
			await _pkg_find()
		"pkg-import":
			await _pkg_import()
		"pkg3-updates":
			await _pkg3_updates()
		"soak":
			await _soak()
		"hints":
			await _hints()
		"benchmark":
			await _benchmark()
		"people":
			await _people()
		"people-movie":
			await _people_movie()
		"b1-pickup":
			await _b1_pickup()
		"p2-lift":
			await _p2_lift()
		"p2-queue":
			await _p2_queue()
		"p2-rush":
			await _p2_rush()
		"p3-rooms":
			await _p3_rooms()
		"u1-ui":
			await _u1_ui()
		"u1-zoom-pan":
			await _u1_zoom_pan()
		"u2-handles":
			await _u2_handles()
		"l-lobbies":
			await _l_lobbies()
		"u3-shafts":
			await _u3_shafts()
		"p32-lights":
			await _p32_lights()
		"p32-movie":
			await _p32_movie()
		"u4-wip":
			await _u4_wip()
		"zoom-compare":
			await _zoom_compare()
		"u4-movie":
			await _u4_movie()
		"u4d-move":
			await _u4d_move()
		"rl1-life":
			await _rl1(false)
		"rl1-movie":
			await _rl1(true)
		"shaft-numbers":
			await _shaft_numbers(false)
		"shaft-numbers-movie":
			await _shaft_numbers(true)
		"fs1-founder":
			await _fs1_founder()
		"m1-founder":
			await _m1_founder(false)
		"m1-founder-movie":
			await _m1_founder(true)
		"m3-office":
			await _m3_office()
		"b3-rush":
			await _b3_rush()
		"street-routes":
			await _street_routes(false)
		"street-routes-movie":
			await _street_routes(true)
		"street-unreachable":
			await _street_unreachable()
		"follow-person":
			await _follow_person(false)
		"follow-person-movie":
			await _follow_person(true)
		"interior-stairs":
			await _interior_stairs(false)
		"interior-stairs-movie":
			await _interior_stairs(true)
		"l1-lunch":
			await _l1_lunch(false)
		"l1-lunch-movie":
			await _l1_lunch(true)
		"b32-rush":
			await _b32_rush(false)
		"b32-movie":
			await _b32_rush(true)
		"credits":
			await _credits()
		_:
			_failures.append("Unknown QA scenario '%s'." % scenario)
	var errors := _capture.take()
	for e: String in errors:
		_failures.append("Engine error: " + e)
	OS.remove_logger(_capture)
	var ok := _failures.is_empty()
	_write_json("qa-%s%s-result.json" % [scenario, _suffix()], {
		"scenario": scenario, "passed": ok, "failures": Array(_failures),
		"engine": Engine.get_version_info()["string"], "game_version": ProjectSettings.get_setting("application/config/version"),
		"os": OS.get_name(), "distro": OS.get_distribution_name(), "os_version": OS.get_version(),
		"cpu": OS.get_processor_name(), "cpu_threads": OS.get_processor_count(),
		"adapter": RenderingServer.get_video_adapter_name(), "adapter_vendor": RenderingServer.get_video_adapter_vendor(),
		"api": RenderingServer.get_video_adapter_api_version(), "renderer": ProjectSettings.get_setting("rendering/renderer/rendering_method"),
		"window_size": [get_window().size.x, get_window().size.y], "logical_size": [get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y],
	})
	_remove_run_dir()
	print("QA %s: %s" % [scenario, "PASS" if ok else "FAIL"])
	for f: String in _failures:
		print("  - " + f)
	get_tree().quit(0 if ok else 1)


## PKG1 (tools/tests/test_deb_lifecycle.sh): the INSTALLED package's own game loads a named tower
## through the real Load path and finds each named person by name. --qa-source is only ever read:
## its bytes are copied into this run's isolated folder (user://qa_runs/<pid>) first.
func _pkg_find() -> void:
	await _frames(10)
	var install := InstallInfo.current()
	var found := {}
	var report := {"install_mode": install.mode, "channel": install.channel, "data_dir": install.data_dir,
			"build": BuildInfo.label(), "found": found}
	_expect(not qa_find.is_empty(), "--qa-find must list the names to look for")
	var bytes := FileAccess.get_file_as_bytes(qa_source) if not qa_source.is_empty() else PackedByteArray()
	_expect(bytes.size() > 0, "--qa-source must name a readable save")
	if bytes.size() > 0:
		DirAccess.make_dir_recursive_absolute(game.store.slot_path(1).get_base_dir())
		var f := FileAccess.open(game.store.slot_path(1), FileAccess.WRITE)
		_expect(f != null, "the QA run's save folder is writable")
		if f != null:
			f.store_buffer(bytes)
			f.close()
		_expect(game.load_from_slot(1), "the save loads through the game's Load path")
		await _frames(5)
		_expect(game.current_slot == 1, "the top bar names the loaded slot")
		for n: String in qa_find:
			var exact := game.sim.find_people(n).filter(func(pid: int) -> bool: return game.sim.names.get(pid, "") == n)
			found[n] = exact.size()
			_expect(exact.size() == 1, "%s found exactly once after loading (found %d)" % [n, exact.size()])
	_write_json("qa-pkg-find%s.json" % _suffix(), report)


## PKG2: the import as the player does it, through the real main menu and dialog. Imports source
## slot 1 into the first free slot of this run's isolated folder (user://qa_runs/<pid>), loads it,
## finds each --qa-find name exactly once, and checks the source save is byte-identical
## afterwards. The source is the standalone profile beside the beta data folder (the installed
## package's real behaviour) unless --qa-import-from names another folder. Never written.
func _pkg_import() -> void:
	await _frames(10)
	if qa_import_from != "":
		GameController.import_source_override = qa_import_from
		game.show_main_menu()
		await _frames(5)
	var source := game.import_source()
	var src_save := source.path_join("saves/slot_1.rbsbsave")
	var before := UpdaterIO.sha256_file(src_save) if FileAccess.file_exists(src_save) else ""
	var found := {}
	var report := {"install_mode": InstallInfo.current().mode, "source": InstallInfo.shown(source, OS.get_environment("HOME")),
			"build": BuildInfo.label(), "found": found, "imported_into": 0}
	_expect(before != "", "the source profile has a save in slot 1 (%s)" % source)
	var ib: Button = game.modal_host.find_child("ImportButton", true, false)
	_expect(ib != null and not ib.disabled, "the main menu offers Import from an Earlier Beta")
	if ib != null and before != "":
		_press_button(ib)
		await _frames(5)
		var d: Node = game.modal_host.find_child("ImportDialog", true, false)
		_expect(d != null, "the import dialog opens")
		var t: OptionButton = d.find_child("Target1", true, false) if d != null else null
		_expect(t != null and not t.disabled and t.item_count > 1, "slot 1 can be given a free slot")
		if t != null and t.item_count > 1:
			t.select(1)
			t.item_selected.emit(1)
			var into: int = t.get_item_metadata(1)
			report.imported_into = into
			await _frames(3)
			if DisplayServer.get_name() != "headless":
				await _shot("pkg2-import-dialog")
			var go: Button = d.find_child("ImportNowButton", true, false)
			_press_button(go)
			await _frames(8)
			if DisplayServer.get_name() != "headless":
				await _shot("pkg2-import-done")
			var shown := _text_of(game.modal_host)
			report.result = "complete" if shown.contains("Import complete") else ("not done: " + shown.substr(shown.find("Import not done")).left(400).c_escape())
			_expect(shown.contains("Import complete"), "the import completes")
			# A refused import (for example no backup possible) leaves nothing to load: report the
			# refusal and stop here, rather than search a tower that was never loaded.
			if shown.contains("Import complete"):
				_expect(game.load_from_slot(into), "the imported tower loads through the game's Load path")
				await _frames(5)
				if game.sim != null:
					for n: String in qa_find:
						var exact := game.sim.find_people(n).filter(func(pid: int) -> bool: return game.sim.names.get(pid, "") == n)
						found[n] = exact.size()
						_expect(exact.size() == 1, "%s found exactly once after the import (found %d)" % [n, exact.size()])
	_expect(UpdaterIO.sha256_file(src_save) == before, "the source save is unchanged")
	_write_json("qa-pkg-import%s.json" % _suffix(), report)


## PKG3c: the Updates dialog, then (with --qa-update-file) the checked update's description, then
## (only with --qa-simulate-handoff) progress and the installed dialog through a SIMULATED runner.
## The real pkexec is never run here; Restart Now is never pressed.
func _pkg3_updates() -> void:
	await _frames(10)
	if qa_update_install != "":
		var info := InstallInfo.new()
		info.mode = InstallInfo.MODE_PACKAGE
		info.channel = InstallInfo.CHANNEL_BETA
		info.install_dir = qa_update_install
		info.data_dir = OS.get_user_data_dir()
		GameController.update_install_override = info
	var installed_now := ["0.2.0~beta1"] # an array: lambdas capture locals by value
	if qa_simulate_handoff or qa_update_install != "":
		GameController.update_runner_override = func(cmd: String, _args: PackedStringArray) -> Dictionary:
			if cmd == "pkexec":
				installed_now[0] = "0.2.0~beta2"
				return {"code": 0, "output": "Installing (simulated)"}
			if cmd == "dpkg-query":
				return {"code": 0, "output": "install ok installed|" + str(installed_now[0])}
			return {"code": 127, "output": "not run in QA"}
	GameController.restart_override = func() -> void: pass
	var report := {"install_mode": game._install_info().mode, "build": BuildInfo.label(), "simulated_handoff": qa_simulate_handoff}
	var ub: Button = game.modal_host.find_child("UpdatesButton", true, false)
	_expect(ub != null, "the main menu offers Updates")
	if ub != null:
		_press_button(ub)
		await _frames(5)
	var d: Node = game.modal_host.find_child("UpdatesDialog", true, false)
	_expect(d != null, "the Updates dialog opens")
	var fb: Button = d.find_child("InstallFromFileButton", true, false) if d != null else null
	report.install_from_file_enabled = fb != null and not fb.disabled
	report.updates_text = _text_of(d).c_escape() if d != null else ""
	if DisplayServer.get_name() != "headless":
		await _shot("pkg3-updates-dialog")
	if qa_update_file != "" and d != null:
		(d as ModalDialog).close()
		await _frames(2)
		game.choose_update_file(qa_update_file)
		await _frames(5)
		var c: Node = game.modal_host.find_child("UpdateConfirmDialog", true, false)
		report.confirm_shown = c != null
		report.confirm_text = _text_of(game.modal_host).c_escape()
		_expect(c != null, "the update is described before anything is done: %s" % report.confirm_text.left(300))
		if DisplayServer.get_name() != "headless":
			await _shot("pkg3-update-confirm")
		if c != null and qa_simulate_handoff:
			_press_button(c.find_child("InstallButton", true, false))
			await _frames(2)
			if DisplayServer.get_name() != "headless" and game.modal_host.find_child("UpdateProgressDialog", true, false) != null:
				await _shot("pkg3-update-progress")
			for i in 600:
				if game.modal_host.find_child("UpdateProgressDialog", true, false) == null:
					break
				await _frames(1)
			await _frames(5)
			var shown := _text_of(game.modal_host)
			report.result = shown.c_escape().left(600)
			_expect(game.modal_host.find_child("UpdateDoneDialog", true, false) != null, "the simulated install completes: %s" % shown.left(300))
			if DisplayServer.get_name() != "headless":
				await _shot("pkg3-update-done")
	_write_json("qa-pkg3-updates%s.json" % _suffix(), report)


func _text_of(n: Node) -> String:
	var s := ""
	if n is Label:
		s += (n as Label).text + "\n"
	for c: Node in n.get_children():
		s += _text_of(c)
	return s


func _remove_run_dir() -> void:
	var run_dir := GameController.save_dir_override.get_base_dir()
	if not run_dir.begins_with("user://qa_runs/"):
		return
	# PKG2: an import's snapshot (read-only by design) lives in the run folder's backups/.
	var backups := ProjectSettings.globalize_path(run_dir.path_join("backups"))
	if DirAccess.dir_exists_absolute(backups) and backups.contains("/qa_runs/"):
		SafeExec.execute("chmod", ["-R", "u+w", backups])
		SafeExec.execute("rm", ["-rf", "--", backups])
	for sub: String in [GameController.save_dir_override, run_dir]:
		var d := DirAccess.open(sub)
		if d != null:
			for f: String in d.get_files():
				d.remove(f)
		DirAccess.remove_absolute(sub)


func _suffix() -> String:
	return "" if tag.is_empty() else "-" + tag


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _expect(cond: bool, message: String) -> void:
	if not cond:
		_failures.append(message)


func _write_json(file_name: String, data: Dictionary) -> void:
	var f := FileAccess.open(out_dir.path_join(file_name), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()


func _shot(file_name: String) -> void:
	await _frames(3)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join("%s%s.png" % [file_name, _suffix()]))


# --- input helpers (real events through the viewport, like a player) --------------------------

func _move(pos: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	get_viewport().warp_mouse(pos)
	get_viewport().push_input(e, true)


func _click(pos: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	_move(pos)
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = pos
		e.global_position = pos
		e.button_index = button
		e.pressed = pressed
		get_viewport().push_input(e, true)


func _key(code: Key, ctrl: bool = false, shift: bool = false) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.ctrl_pressed = ctrl
		e.shift_pressed = shift
		e.pressed = pressed
		get_viewport().push_input(e, true)


func _world_to_screen(world: Vector2) -> Vector2:
	var cam := game.camera
	return (world - cam.position) * cam.zoom.x + get_viewport().get_visible_rect().size * 0.5


func _cell_screen(bay: float, floor_index: int) -> Vector2:
	return _world_to_screen(Vector2(bay * WorldGrid.BAY_W, -(floor_index + 0.5) * WorldGrid.FLOOR_H))


func _press_button(b: Button) -> void:
	_click(b.get_global_rect().get_center())


## A real left press on `b`, held for `frames` frames, released at the same point.
func _held_press(b: Button, frames: int) -> void:
	var p := b.get_global_rect().get_center()
	_u1_mouse(p, p, MOUSE_BUTTON_LEFT, null, 0)
	await _frames(1)
	_u1_mouse(p, p, MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
	await _frames(frames)
	_u1_mouse(p, p, MOUSE_BUTTON_LEFT, false, 0)
	await _frames(2)


# --- scenarios --------------------------------------------------------------------------------

func _start_new_game() -> void:
	QaDriver.current_step = "start new game"
	var b: Button = game.modal_host.find_child("NewGameButton", true, false)
	_expect(b != null, "Main menu has a New Game button")
	if b != null:
		_press_button(b)
	await _frames(5)
	_expect(game.mode == GameController.Mode.PLAYING, "New Game starts play")


func _smoke() -> void:
	await _start_new_game()
	game.camera.set_zoom_level(1.0)
	game.camera.centre_on(Vector2(20 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2))
	await _frames(30)
	_press_button(game.hud.tool_buttons["lobby"])
	await _frames(2)
	_click(_cell_screen(23, 0))
	await _frames(5)
	_expect(game.state.room_count() == 1, "Clicking in the world builds a lobby (rooms=%d)" % game.state.room_count())
	_expect(game.save_to_slot(1), "Saving to slot 1 succeeds")
	var balance := game.state.balance
	_expect(game.load_from_slot(1), "Loading slot 1 succeeds")
	_expect(game.state.room_count() == 1 and game.state.balance == balance, "Loaded state matches")
	await _frames(30)


func _sample_tower() -> void:
	var plan: Array[Array] = [
		["lobby", 16, 0], ["lobby", 22, 0], ["lobby", 28, 0], ["cafe", 34, 0], ["lobby", 40, 0],
		["office", 16, 1], ["office", 24, 1], ["apartment", 32, 1], ["cafe", 44, 1] , ["office", 16, 2], ["apartment", 24, 2],
		["cafe", 36, 2], ["office", 18, 3], ["office", 26, 3], ["apartment", 20, 4],
	]
	for p: Array in plan:
		game.build_at(p[0], p[1], p[2])
	game.close_all_modals()


func _screenshots() -> void:
	await _frames(40)
	await _shot("01-main-menu")
	_layout_check("main-menu")
	await _start_new_game()
	await _frames(20)
	await _shot("02-new-game")
	_sample_tower()
	await _frames(60)
	game.camera.centre_on(Vector2(30 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.6))
	game.camera.set_zoom_level(0.75)
	await _frames(60)
	_press_button(game.hud.tool_buttons["office"])
	_move(_cell_screen(38, 3))
	await _frames(20)
	await _shot("03-tower-valid-preview")
	_layout_check("gameplay")
	_move(_cell_screen(10, 5))
	await _frames(10)
	await _shot("04-invalid-preview")
	_key(KEY_ESCAPE)
	game.camera.set_zoom_level(2.2)
	game.camera.centre_on(Vector2(30 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 1.4))
	await _frames(60)
	_move(Vector2(5, 5))
	await _shot("05-detail-zoom")
	await _basement_shot()
	await _transport_shot()
	game.camera.set_zoom_level(0.75)
	game.camera.centre_on(Vector2(30 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.6))
	await _frames(40)
	game.open_finances()
	await _frames(5)
	await _shot("06-finances")
	_layout_check("finances")
	game.close_all_modals()
	game.open_save_dialog()
	await _frames(10)
	await _shot("07-save-dialog")
	_layout_check("save-dialog")
	game.close_all_modals()
	# Owner report 8146982663: once saved, the top bar names the slot and the dialog marks it
	# "This tower", with the game day, time and people on every filled slot.
	_expect(game.save_to_slot(2), "saved to slot 2")
	game.open_save_dialog()
	await _frames(10)
	await _shot("07b-save-dialog-this-tower")
	_layout_check("save-dialog-this-tower")
	game.close_all_modals()
	game.open_pause_menu()
	await _frames(10)
	await _shot("08-pause-menu")
	_layout_check("pause-menu")
	game.close_all_modals()
	game.open_settings()
	await _frames(10)
	_expect(game.find_child("InterfaceSizeChoice0", true, false) != null, "Settings offers interface size")
	await _shot("08b-settings")
	_layout_check("settings")
	game.close_all_modals()
	game.open_about()
	await _frames(5)
	_press_button(game.find_child("SystemreportButton", true, false) as Button)
	await _frames(10)
	_expect(game.find_child("SystemReportDialog", true, false) != null, "System report opens from About")
	await _shot("09b-system-report")
	_layout_check("system-report")
	game.close_all_modals()
	game.open_about()
	await _frames(10)
	await _shot("09-about")
	game.close_all_modals()
	game.open_help()
	await _frames(10)
	await _shot("10-controls")
	_layout_check("controls")
	# The last Help row must be reachable: scroll to the end with the mouse wheel over the rows
	# and check it lies inside the visible scroll area in the rendered frame.
	var help_rows := game.modal_host.find_child("HelpRows", true, false) as ScrollContainer
	_expect(help_rows != null, "Help rows sit in a scroll area")
	if help_rows != null:
		var help_grid := help_rows.get_child(0) as Control
		var help_last := help_grid.get_child(help_grid.get_child_count() - 1) as Control
		for i in 40:
			_wheel(help_rows.get_global_rect().get_center(), false)
			await _frames(1)
		await _frames(5)
		_expect(help_rows.get_global_rect().grow(0.5).encloses(help_last.get_global_rect()),
				"Last Help row visible after scrolling to the end (%s in %s, scroll %d)" % [help_last.get_global_rect(), help_rows.get_global_rect(), help_rows.scroll_vertical])
		await _shot("10b-controls-scrolled-end")
	game.close_all_modals()
	await _frames(5)
	# Hover hint on a tool button (drawn by HoverTip; must stay inside the window).
	_move(game.hud.tool_buttons["demolish"].get_global_rect().get_center())
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < int(HoverTip.DELAY * 1000.0) + 400:
		await get_tree().process_frame
	_expect(not game.hover_tip.shown_text().is_empty(), "Hover hint appears after resting on a button")
	_expect(get_viewport().get_visible_rect().encloses(game.hover_tip.get_global_rect()), "Hover hint lies inside the window")
	await _shot("11-hover-hint")
	_move(Vector2(5, 5))
	await _frames(5)
	await _resize_and_fullscreen()


## Digs basements with the real mouse flow (tool button, then clicks on the grid) and checks
## that each click below the street built the expected room.
func _basement_shot() -> void:
	game.camera.set_zoom_level(0.75)
	game.camera.centre_on(Vector2(26 * WorldGrid.BAY_W, WorldGrid.FLOOR_H * 0.4))
	await _frames(60)
	var before := game.state.room_count()
	_press_button(game.hud.tool_buttons["cafe"])
	for c: Vector2i in [Vector2i(19, -1), Vector2i(25, -1), Vector2i(19, -2)]:
		_click(_cell_screen(c.x, c.y))
		await _frames(5)
		var r := game.state.room_at(c.x, c.y)
		_expect(r != null and r.type_id == "cafe" and r.floor_index == c.y,
				"Basement click at bay %d floor %d built a café" % [c.x, c.y])
	_expect(game.state.room_count() == before + 3, "Three basement rooms built")
	# Hover the deepest-level grid to show the unsupported preview below B2's neighbour.
	_move(_cell_screen(31, -2))
	await _frames(20)
	await _shot("05b-basements")
	_key(KEY_ESCAPE)
	await _frames(5)


## A mouse event through the Input singleton, like hardware (keeps Input's button state true
## during a drag, which the lift drag uses to detect releases it never received).
func _hw_mouse(pos: Vector2, pressed: Variant = null) -> void:
	var e: InputEventMouse
	if pressed == null:
		var m := InputEventMouseMotion.new()
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			m.button_mask = MOUSE_BUTTON_MASK_LEFT
		e = m
	else:
		var b := InputEventMouseButton.new()
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = pressed
		if pressed:
			b.button_mask = MOUSE_BUTTON_MASK_LEFT
		e = b
	# Input takes window pixels; `pos` is in the stretched canvas (as _cell_screen returns).
	var window_pos := get_viewport().get_final_transform() * pos
	e.position = window_pos
	e.global_position = window_pos
	get_viewport().warp_mouse(pos)
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## S2: stairs by click and a lift shaft by press-drag-release (real input), then the close-up
## and the lift inspector. The car is drawn parked: it moves once the S3/S4 simulation exists.
func _transport_shot() -> void:
	game.build_at("lobby", 46, 0) # ground for the stairs (staging, like the sample tower)
	game.camera.set_zoom_level(0.62)
	game.camera.centre_on(Vector2(46 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.2))
	await _frames(40)
	_press_button(game.hud.tool_buttons["stairs"])
	for f: int in [1, 3]:
		_click(_cell_screen(47, f))
		await _frames(5)
		var st := game.state.room_at(46, f)
		_expect(st != null and st.type_id == "stairs" and st.floor_index == f and st.height == 2,
				"Stairs click on floor %d built two-storey stairs" % f)
	_press_button(game.hud.tool_buttons["lift"])
	await _frames(2)
	var before := game.state.room_count()
	_hw_mouse(_cell_screen(53, -1))
	_hw_mouse(_cell_screen(53, -1), true)
	await _frames(3)
	_hw_mouse(_cell_screen(53, 5))
	await _frames(20)
	_expect(game.is_dragging_lift(), "Lift drag in progress")
	_expect(game.hud.cursor_tip_text().contains("(7 floors)"), "Drag tip shows 7 floors: %s" % game.hud.cursor_tip_text())
	await _shot("12a-lift-drag-preview")
	_hw_mouse(_cell_screen(53, 5), false)
	await _frames(5)
	var lift := game.state.room_at(53, 2)
	_expect(game.state.room_count() == before + 1 and lift != null and lift.type_id == "lift"
			and lift.floor_index == -1 and lift.height == 7, "Drag built a lift shaft over B1–5")
	_move(Vector2(5, 5))
	await _frames(30)
	await _shot("12b-transport-overview")
	game.camera.set_zoom_level(1.7)
	game.camera.centre_on(Vector2(50 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 1.0))
	_key(KEY_ESCAPE)
	await _frames(60)
	await _shot("12c-transport-closeup")
	if lift != null:
		_key(KEY_Q)
		_click(_cell_screen(53, 1))
		await _frames(5)
		_expect(game.selected_room_id == lift.id, "Lift selected for inspection")
		var up: Button = game.hud.lift_buttons["extend_up"]
		_expect(not up.disabled, "Extend up is available")
		_press_button(up)
		await _frames(5)
		_expect(game.state.get_room(lift.id).height == 8, "Extend up added a floor")
		_move(Vector2(5, 5))
		await _frames(20)
		await _shot("12d-lift-inspector")
		_layout_check("lift-inspector")
		_key(KEY_ESCAPE)
		await _frames(5)


# --- people and lifts (0.2.0 S4) ----------------------------------------------------------------

func _demo_build(t: String, bay: int, f: int, h: int) -> ActionResult:
	return game.build_at(t, bay, f, h)


## Builds DemoTowers.people_tower through the game controller (toasts and all) and pauses time.
## With --qa-capital the block is staged 14 storeys tall (more people, so a busier picture);
## without it, it is the 6-storey version a new game can afford.
func _people_setup() -> RoomInstance:
	if capital > 0:
		game.rules.starting_balance = mini(capital, GameRules.MAX_MONEY)
	await _start_new_game()
	game.set_speed(SimClock.Speed.PAUSED)
	var problem := DemoTowers.people_tower(_demo_build, 14 if capital >= 5_000_000 else 6)
	_expect(problem == "", "Demo tower builds: %s" % problem)
	# Staged lived-in: every unit let now, so the morning rush happens on day 1.
	game.sim.stage_full_occupancy()
	game.close_all_modals()
	game.hud.toasts.clear()
	return game.state.room_at(28, 0)


## Runs single ticks until `want` holds (at most `limit` ticks). Returns whether it did.
func _tick_until(want: Callable, limit: int) -> bool:
	for i in limit:
		if want.call():
			return true
		game.run_ticks(1)
	return want.call()


## Centres the given world point in the visible tower area (U1: not under the docked HUD).
func _frame_world(center_bay: float, center_floor: float, zoom: float) -> void:
	game.camera.set_zoom_level(zoom)
	game.camera.zoom = Vector2(zoom, zoom)
	game.camera.centre_on(Vector2(center_bay * WorldGrid.BAY_W, -center_floor * WorldGrid.FLOOR_H))


## Frames the whole demo block.
func _frame_block() -> void:
	var top := game.state.room_at(28, 0).top_floor() if game.state.room_at(28, 0) != null else 6
	_frame_world(29, (top + 1) * 0.5 - 0.7, minf(0.8, 620.0 / ((top + 1) * WorldGrid.FLOOR_H + 160.0)))


func _people() -> void:
	var lift := await _people_setup()
	_expect(lift != null and game.sim.cars.has(lift.id), "The lift has a simulated car")
	if lift == null or not game.sim.cars.has(lift.id):
		return
	var car: LiftCar = game.sim.cars[lift.id]
	var sim := game.sim
	# Time controls: paused stands still; running advances by whole ticks at the chosen speed.
	var t0 := game.state.clock.seconds
	await _frames(20)
	_expect(game.state.clock.seconds == t0, "Paused: the clock stands still")
	_press_button(game.hud.speed_buttons[SimClock.Speed.FASTEST])
	await _frames(30)
	_expect(game.speed == SimClock.Speed.FASTEST and game.state.clock.seconds > t0, "10× runs the clock (%d s)" % (game.state.clock.seconds - t0))
	_key(KEY_SPACE)
	await _frames(2)
	var t1 := game.state.clock.seconds
	await _frames(20)
	_expect(game.speed == SimClock.Speed.PAUSED and game.state.clock.seconds == t1, "Space pauses")
	# Morning rush: a moment with the car's doors open, people aboard and a queue on the landing.
	game.run_ticks(maxi(8 * 3600 + 600 - game.state.clock.seconds, 0))
	var busy := func() -> bool:
		return car.door == LiftCar.Door.OPEN and car.waiting_count() >= 1 and car.passengers.size() >= 2
	_expect(await _tick_until(busy, 5400), "Found a busy moment at the lift (open doors, riders, a queue)")
	game.view.sim_layer.alpha = 0.0
	_frame_block()
	_move(Vector2(5, 5))
	await _frames(10)
	_expect(game.view.sim_layer.drawn_cars == 1, "The car is drawn")
	_expect(game.view.sim_layer.drawn_people >= 1, "People are drawn outside the car (%d)" % game.view.sim_layer.drawn_people)
	await _shot("13a-people-overview")
	var car_floor := car.floor_index()
	_frame_world(29.5, car_floor + 0.55, 2.3)
	await _frames(10)
	await _shot("13b-lift-doors-queue-closeup")
	# Stairs in use.
	var climbing := func() -> bool: return sim.count_in_state(Person.State.ON_STAIRS) > 0
	_expect(await _tick_until(climbing, 12 * 3600), "Someone climbs the stairs")
	var climber: Person = null
	for p: Person in sim.people.values():
		if p.state == Person.State.ON_STAIRS:
			climber = p
			break
	if climber != null:
		# Half-way up the flight for the picture.
		var mid := func() -> bool: return climber.state != Person.State.ON_STAIRS or climber.timer <= TransportNetwork.STAIR_TICKS_PER_FLOOR / 2
		await _tick_until(mid, 120)
		_frame_world(42.5, 1.0, 2.0)
		await _frames(10)
		await _shot("13c-stairs-closeup")
	# The inspector reports the car live.
	_frame_block()
	await _frames(5)
	_key(KEY_Q)
	_click(_cell_screen(29, 2))
	await _frames(10)
	_expect(game.selected_room_id == lift.id, "Lift selected")
	_expect(game.hud._info_body.text.contains("Aboard:"), "Inspector shows the car's load: %s" % game.hud._info_body.text)
	_move(Vector2(5, 5))
	await _frames(10)
	await _shot("13d-lift-inspector-live")
	_key(KEY_ESCAPE)
	# Save mid-journey through the game, load it back, and compare the whole simulation.
	var travelling := func() -> bool:
		return game.sim.count_in_state(Person.State.RIDING) > 0 and game.sim.count_in_state(Person.State.WAITING) > 0
	_expect(await _tick_until(travelling, 12 * 3600), "People riding and waiting before the save")
	var snap := JSON.stringify(game.sim.snapshot())
	var moving := game.sim.count_in_state(Person.State.WALKING) + game.sim.count_in_state(Person.State.WAITING) + game.sim.count_in_state(Person.State.RIDING)
	_expect(game.save_to_slot(3), "Saved mid-journey")
	_expect(game.load_from_slot(3), "Loaded it back")
	_expect(JSON.stringify(game.sim.snapshot()) == snap, "Every person, queue and car restored exactly (%d travelling)" % moving)
	_expect(game.speed == SimClock.Speed.PAUSED, "A loaded game starts paused")
	# Evening: everyone heading home.
	car = game.sim.cars[game.state.room_at(28, 0).id]
	sim = game.sim
	game.run_ticks(maxi(17 * 3600 + 2700 - game.state.clock.seconds, 0))
	await _tick_until(busy, 3600)
	game.view.sim_layer.alpha = 0.0
	_frame_block()
	_move(Vector2(5, 5))
	await _frames(10)
	await _shot("13e-evening-rush")
	_expect(game.sim.verify().is_empty(), "Simulation consistent at the end: %s" % [game.sim.verify()])
	# A week on: the accounts with a full history.
	game.run_ticks(7 * SimClock.SECONDS_PER_DAY)
	game.hud.toasts.clear()
	game.open_finances()
	await _frames(5)
	_expect(game.find_child("YesterdayColumn", true, false) != null, "Finances shows yesterday's accounts")
	await _shot("13f-finances-week")
	_layout_check("finances-week")
	game.close_all_modals()
	_expect(game.state.ledger_balanced(), "Ledger balances after a week")
	_expect(game.sim.verify().is_empty(), "Simulation consistent after a week: %s" % [game.sim.verify()])


## For a short video (run with --write-movie): the lift close-up at 1×, then the whole block at 3×.
func _people_movie() -> void:
	var lift := await _people_setup()
	if lift == null:
		return
	game.run_ticks(maxi(8 * 3600 + 300 - game.state.clock.seconds, 0))
	_frame_world(29.5, 2.6, 1.45)
	_move(Vector2(5, 5))
	game.set_speed(SimClock.Speed.NORMAL)
	var seconds_close := seconds if seconds > 0.0 else 10.0
	await _frames(int(seconds_close * 30))
	_frame_block()
	game.set_speed(SimClock.Speed.FAST)
	await _frames(int(seconds_close * 30))
	_expect(game.sim.verify().is_empty(), "Simulation consistent after the capture")


## P1 evidence (run with --write-movie for a clip): a café in B1, no staging. Waits until a café
## visitor is queueing on B1 to leave, then films the lift close-up at 1x for --qa-seconds
## (default 12) and records whether, and when, the car collected them. Writes b1-pickup.json.
func _b1_pickup() -> void:
	await _start_new_game()
	game.set_speed(SimClock.Speed.PAUSED)
	var problem := DemoTowers.basement_cafe_tower(_demo_build)
	_expect(problem == "", "Basement café tower builds: %s" % problem)
	game.close_all_modals()
	game.hud.toasts.clear()
	var lift := game.state.room_at(28, 0)
	if lift == null or not game.sim.cars.has(lift.id):
		_expect(false, "The lift has a car")
		return
	var car: LiftCar = game.sim.cars[lift.id]
	var waiting_on_b1 := func() -> bool: return not car.waiting.get(-1, []).is_empty()
	var found := _tick_until(waiting_on_b1, 2 * SimClock.SECONDS_PER_DAY)
	_expect(found, "A café visitor queues on B1 within two days")
	if not found:
		return
	var caller: int = car.waiting[-1][0]
	var queued_at := game.sim.now()
	_frame_world(29.5, 0.4, 1.3)
	_move(Vector2(5, 5))
	game.set_speed(SimClock.Speed.NORMAL)
	var boarded_at := -1
	var real_seconds := seconds if seconds > 0.0 else 12.0
	for i in int(real_seconds * 30):
		await get_tree().process_frame
		if boarded_at < 0 and car.passengers.has(caller):
			boarded_at = game.sim.now()
	game.set_speed(SimClock.Speed.PAUSED)
	var report := {"caller": caller, "queued_at": queued_at, "boarded_at": boarded_at,
		"queue_seconds": boarded_at - queued_at if boarded_at >= 0 else -1,
		"filmed_game_seconds": game.sim.now() - queued_at, "car_floor_at_end": car.floor_index(),
		"still_waiting_on_b1": car.waiting.get(-1, []).size(), "waits_recorded_today": game.sim.book.waits,
		"average_wait_today": game.sim.book.average_wait(), "average_ride_today": game.sim.book.average_ride()}
	_write_json("b1-pickup%s.json" % _suffix(), report)
	_expect(boarded_at >= 0, "The car collected the B1 caller while filmed (%s)" % [report])
	_expect(game.sim.verify().is_empty(), "Simulation consistent: %s" % [game.sim.verify()])


## FS1 check for the private package: MakeHuman style, a café tower, run to just after 09:00,
## then Find Shano. Reports whether his own sprite set is installed and used. The screenshot is
## only written with --qa-out and shows his likeness when the set is installed: PRIVATE (G5).
## B3.2 evidence: the 4-shaft b3-rush tower (bays 8, 24, 40, 56) with load-aware lift choice, or
## the classic fixed estimate with --qa-dispatch=classic. Stills of the ground floor at 08:20 and
## 08:50 (the queues at the four shafts) and Finances at 10:00. b32-movie (run with --write-movie)
## films the ground floors at 3x from 08:00 for --qa-seconds (default 30). Writes b32-rush.json:
## each shaft's queue at both stills and the 10:00 figures. B3.3: --qa-zoned splits the shafts
## into a low and a high zone first (tools/b3_rush.gd zone()); file names gain "-zoned".
func _b32_rush(movie: bool) -> void:
	await _start_new_game()
	var Rush := _b3_rush_script()
	if Rush == null:
		return
	var shafts: Array[int] = [8, 24, 40, 56]
	var state: TowerState = Rush.build(GameRules.load_default(), shafts)
	if zoned:
		Rush.zone(state)
	game._begin_play(state)
	game.set_speed(SimClock.Speed.PAUSED)
	game.sim.founder_visits = false
	game.sim.load_aware_lifts = dispatch != "classic"
	game.sim.stage_full_occupancy()
	game.close_all_modals()
	game.hud.toasts.clear()
	game.set_tool(Hud.TOOL_SELECT)
	var queues := func() -> Dictionary:
		var q := {}
		for b: int in shafts:
			var car: LiftCar = game.sim.cars[state.shaft_at(b, 0).id]
			q["bay %d" % b] = car.waiting_count()
		return q
	var report := {"dispatch": dispatch, "zoned": zoned, "people": game.sim.people.size()}
	var label := dispatch + ("-zoned" if zoned else "")
	var day := game.sim.day_start(1)
	_frame_world(32, 3.0, 0.42)
	_move(Vector2(5, 5)) # no hover tooltip over the view
	if movie:
		game.run_ticks(day + 8 * 3600 - game.sim.now())
		await _frames(10)
		game.set_speed(movie_speed)
		await _frames(int((seconds if seconds > 0.0 else 30.0) * 30))
		game.set_speed(SimClock.Speed.PAUSED)
		report["speed"] = SimClock.GAME_SECONDS_PER_REAL_SECOND[movie_speed] / 30
		report["movie_end"] = game.sim.now() - day
		report["queues_at_movie_end"] = queues.call()
	else:
		for hm: Array in [[8, 20], [8, 50]]:
			game.run_ticks(day + hm[0] * 3600 + hm[1] * 60 - game.sim.now())
			await _frames(20)
			report["queues_%02d%02d" % hm] = queues.call()
			if out_dir != "":
				await _shot("b32-rush-%s-%02d%02d" % [label, hm[0], hm[1]])
		if zoned and out_dir != "":
			# B3.3: the low-zone shaft's inspector, scrolled to its floor chips.
			game.selected_room_id = state.shaft_at(shafts[0], 0).id
			game._show_selected_info()
			await _frames(5)
			game.hud.info_scroll.ensure_control_visible(game.hud.find_child("LiftFloorService", true, false))
			await _frames(5)
			await _shot("b32-rush-%s-inspector-0850" % label)
			game.selected_room_id = -1
			game.set_tool(Hud.TOOL_SELECT)
		game.run_ticks(day + 10 * 3600 - game.sim.now())
		game.open_finances()
		await _frames(10)
		var s := game.transport_stats.summary()
		report["at_1000"] = {"boardings": s["n"], "p50": s["p50"], "p95": s["p95"], "max": s["max"],
			"long_share": s["long_share"], "switches": game.sim.lift_switches}
		if out_dir != "":
			await _shot("b32-rush-%s-finances-1000" % label)
		game.close_all_modals()
	_expect(game.sim.verify().is_empty(), "Simulation consistent: %s" % [game.sim.verify()])
	_write_json("%s-%s%s.json" % ["b32-movie" if movie else "b32-rush", label, _suffix()], report)


## The b3-rush tower builder (tools/b3_rush.gd). It is a developer tool and is not exported, so
## in a packaged game these evidence scenarios fail with a reason instead of calling a missing
## script (which crashes the release template).
func _b3_rush_script() -> GDScript:
	const PATH := "res://tools/b3_rush.gd"
	if not ResourceLoader.exists(PATH):
		_failures.append("This scenario needs the source tree (%s is not in a packaged game)." % PATH)
		return null
	return load(PATH)


## B3.1 evidence: the b3-rush tower (tools/b3_rush.gd) in the real game. Stills of the shaft
## inspector in the 08:20 rush and of Finances' lift waits at 10:00; writes b3-rush.json with the
## inspector text and the figures Finances shows.
func _b3_rush() -> void:
	await _start_new_game()
	var Rush := _b3_rush_script()
	if Rush == null:
		return
	var shafts: Array[int] = [16, 40]
	var state: TowerState = Rush.build(GameRules.load_default(), shafts)
	game._begin_play(state)
	game.set_speed(SimClock.Speed.PAUSED)
	game.sim.founder_visits = false
	game.sim.stage_full_occupancy()
	game.close_all_modals()
	game.hud.toasts.clear()
	game.run_ticks(game.sim.day_start(1) + 8 * 3600 + 20 * 60 - game.sim.now()) # 08:20
	var lift := state.shaft_at(16, 0)
	_expect(lift != null, "the shaft at bay 16")
	game.set_tool(Hud.TOOL_SELECT)
	game.selected_room_id = lift.id
	game._show_selected_info()
	_frame_world(24, 3.5, 0.55)
	await _frames(20)
	var inspector := RoomStatus.describe(game.sim, lift)
	_expect(inspector.contains("est."), "the inspector gives an estimate in the rush: %s" % inspector)
	if out_dir != "":
		await _shot("b3-rush-1-inspector-0820")
	game.run_ticks(game.sim.day_start(1) + 10 * 3600 - game.sim.now()) # 10:00
	game.open_finances()
	await _frames(10)
	var s := game.transport_stats.summary()
	_expect(int(s["n"]) > 0 and game.find_child("TransportColumn", true, false) != null, "Finances shows the lift waits")
	if out_dir != "":
		await _shot("b3-rush-2-finances-1000")
	var peaks := {}
	for lid: int in (s["peaks"] as Dictionary):
		peaks[str(lid)] = [s["peaks"][lid].x, s["peaks"][lid].y]
	_write_json("b3-rush%s.json" % _suffix(), {"inspector_0820": inspector, "people": game.sim.people.size(),
		"at_1000": {"boardings": s["n"], "p50": s["p50"], "p95": s["p95"], "max": s["max"],
			"long_share": s["long_share"], "busiest_hour": s["busiest_hour"], "peaks": peaks}})
	game.close_all_modals()


## The L1 test tower (tests/unit/test_l1_lunch.gd): 64 bays, lobbies on G, lifts G-5 at bays 16
## and 40; on floors 1-4 six offices (bays 0-47) and two cafés (48-59); flats and a café on 5.
func _l1_tower() -> TowerState:
	var rules := GameRules.load_default()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	var state := TowerState.new(rules)
	var next := 1
	var put := func(t: String, x: int, f: int, h: int, n: int) -> void:
		state.restore_room(RoomInstance.new(n, t, x, f, rules.get_type(t).width_bays, h))
	var plan: Array = []
	for sx: int in [16, 40]:
		plan.append(["lift", sx, 0, 6])
	for x in range(0, 60, 6):
		plan.append(["lobby", x, 0, 1])
	for f in range(1, 5):
		for x in range(0, 48, 8):
			plan.append(["office", x, f, 1])
		plan.append(["cafe", 48, f, 1])
		plan.append(["cafe", 54, f, 1])
	for x in range(0, 48, 12):
		plan.append(["apartment", x, 5, 1])
	plan.append(["cafe", 48, 5, 1])
	for e: Array in plan:
		put.call(e[0], e[1], e[2], e[3], next)
		next += 1
	state.restore_counters(rules.starting_balance, 0, 0, next)
	return state


## L1 (docs/OFFICE-LUNCH-PROPOSAL.md): office workers' lunch breaks on the L1 test tower, Classic
## figures. Stills: a café at 12:35 with its lunch guests and inspector, a worker's panel at lunch,
## an office's inspector, the same floor after lunch, and next morning's Finances; the JSON holds
## the inspector texts and the day's lunch histogram (5-minute bins). `movie`: the lunch hour at
## 3x for --write-movie (no stills).
## ST1-ST3: the synthetic two-building tower of test_st1_street_routes (built with the player's
## build rules): left building with the Manager's Office, an office and cafés (one in B1); a 12-bay
## gap; right building with lobbies and office R, and no café. Never the owner's save.
## `right_ground`: "lobby" (the right building has lobbies D, E, F and so entrances) or "cafe" (the
## same building with cafés on its ground floor instead: no entrance, so unreachable by street).
func _street_tower(right_ground: String = "lobby") -> TowerState:
	var rules := GameRules.load_default()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	var state := TowerState.new(rules)
	state.restore_counters(rules.starting_balance, 0, 0, 1)
	for e: Array in [["lobby", 0, 0], ["stairs", 6, -1], ["cafe", 8, 0], ["lobby", 14, 0], ["stairs", 20, 0],
			["cafe", 8, -1], ["office", 12, 1], ["manager_office", 6, 1],
			[right_ground, 34, 0], ["stairs", 40, 0], [right_ground, 42, 0], [right_ground, 48, 0], ["office", 42, 1]]:
		var r := state.build(e[0], e[1], e[2])
		_expect(r.is_ok(), "street tower: %s at %d/%d: %s" % [e[0], e[1], e[2], r.message])
	return state


## The middle of the open ground between the two buildings of _street_tower (x units).
const MID_GAP := Vector2i(250, 300)


## ST1-ST3: people walking between the two buildings along the street. Stills (Classic people):
## someone mid-way along the pavement at lunchtime, both buildings, their panel, Shano crossing;
## JSON: how many crossed, format, consistency. Movie: both buildings, 11:30-13:45 at 3x, with how
## many people were filmed crossing.

## ST3: the unreachable case. The right building has cafés instead of lobbies on its ground floor,
## so no entrance: no street, nobody walks in through a wall, and its office stays vacant, its panel
## saying why. Still: the office's panel at 11:00 on day 1; JSON: street, reachability, panel.
func _street_unreachable() -> void:
	await _start_new_game()
	var state := _street_tower("cafe")
	game._begin_play(state)
	game.set_speed(SimClock.Speed.PAUSED)
	game.settings.people_style = SettingsStore.PEOPLE_CLASSIC
	game._apply_settings()
	game.close_all_modals()
	game.hud.toasts.clear()
	game.run_ticks(game.sim.day_start(1) + 11 * 3600 - game.sim.now())
	var office := state.room_at(43, 1)
	_expect(office != null, "office R stands on floor 1 of the right building")
	if office == null:
		return
	_expect(not TransportNetwork.has_street(state), "no ground-floor entrance on the right: no street")
	_expect(not game.sim._reachable(office.id), "office R cannot be reached")
	var inside := 0
	for p: Person in game.sim.people.values():
		if p.state == Person.State.IN_ROOM and game.sim.place_of(p) == office.id:
			inside += 1
	_expect(inside == 0, "nobody is in it (%d)" % inside)
	_frame_world(34.0, 1.2, 1.3)
	await _frames(10)
	_click(_cell_screen(43, 1))
	await _frames(20)
	_expect(game.selected_room_id == office.id, "office R selected")
	var panel := RoomStatus.describe(game.sim, office)
	_expect(panel.contains("Vacant: no tenant will move in until it can be reached from a ground-floor lobby."),
			"its panel says why it stays empty: %s" % panel)
	if out_dir != "":
		await _shot("street-unreachable-office-panel")
	_write_json("street-unreachable%s.json" % _suffix(), {"has_street": TransportNetwork.has_street(state),
		"office_reachable": game.sim._reachable(office.id), "office_panel": RoomStatus.describe(game.sim, office),
		"people_in_office": inside, "verify": Array(game.sim.verify())})


func _street_routes(movie: bool) -> void:
	await _start_new_game()
	var state := _street_tower()
	game._begin_play(state)
	game.set_speed(SimClock.Speed.PAUSED)
	game.settings.people_style = SettingsStore.PEOPLE_CLASSIC
	game._apply_settings()
	game.sim.stage_full_occupancy()
	game.close_all_modals()
	game.hud.toasts.clear()
	var frame := func(zoom: float) -> void:
		_frame_world(27.0, 0.8, zoom)
	if movie:
		game.run_ticks(game.sim.day_start(1) + 11 * 3600 + 30 * 60 - game.sim.now())
		_frame_world(27.0, 1.2, 0.95) # both buildings and the whole crossing
		await _frames(3)
		var f0 := Engine.get_frames_drawn()
		var t0 := game.state.clock.seconds
		# Who is filmed on the open pavement between the buildings (the lambda holds the game, not
		# the simulation, and is disconnected after filming).
		var crossers := {}
		var g := game
		var count := func(_t: int) -> void:
			for p: Person in g.sim.people.values():
				if g.sim.on_street(p) and not g.sim.network.is_walkable(p.floor, p.x):
					crossers[p.id] = true
		game.sim.ticked.connect(count)
		game.set_speed(SimClock.Speed.FAST) # 3x: the whole lunch window (11:30-13:45) in 90 s
		await _frames(45 * 60)
		game.set_speed(SimClock.Speed.PAUSED)
		game.sim.ticked.disconnect(count)
		var founder := game.sim.founder()
		_write_json("street-routes-movie%s.json" % _suffix(), {"start_frame": f0, "end_frame": Engine.get_frames_drawn(),
			"start_tick": t0, "end_tick": game.state.clock.seconds, "speed": "3x", "people_style": "classic",
			"people_filmed_crossing": crossers.size(), "founder_filmed_crossing": founder != null and crossers.has(founder.id),
			"verify": Array(game.sim.verify())})
		return
	var crossed := {}
	var on_open := func() -> Person:
		var ids: Array = game.sim.people.keys()
		ids.sort()
		for pid: int in ids:
			var p: Person = game.sim.people[pid]
			if game.sim.on_street(p):
				crossed[pid] = true
				if p.x >= MID_GAP.x and p.x <= MID_GAP.y:
					return p
		return null
	game.run_ticks(game.sim.day_start(1) + 11 * 3600 + 30 * 60 - game.sim.now())
	var walker: Array = [null]
	var found := _tick_until(func() -> bool:
		walker[0] = on_open.call()
		return walker[0] != null, 3 * 3600)
	_expect(found, "someone walks the open pavement between the buildings at lunchtime (mid-way)")
	var shots: Array = []
	if found:
		var p: Person = walker[0]
		frame.call(2.2)
		await _frames(20)
		if out_dir != "":
			await _shot("street-routes-1-pavement")
		_frame_world(27.0, 1.2, 0.95) # both buildings, the gap and the pavement between them
		await _frames(20)
		if out_dir != "":
			await _shot("street-routes-1b-both-buildings")
		frame.call(2.2)
		await _frames(5)
		game.select_person(p.id)
		await _frames(20)
		var who := PersonStatus.describe(game.sim, game.state, p)
		if out_dir != "":
			await _shot("street-routes-2-walker-panel")
		shots.append({"file": "street-routes-2-walker-panel", "tick": game.sim.now(), "person": who})
		game.close_all_modals()
	# Shano on the street, any time over two days.
	var founder_out := _tick_until(func() -> bool:
		on_open.call()
		var f := game.sim.founder()
		return f != null and game.sim.on_street(f) and f.x >= MID_GAP.x and f.x <= MID_GAP.y, 2 * SimClock.SECONDS_PER_DAY - game.sim.now() % SimClock.SECONDS_PER_DAY)
	_expect(founder_out, "Shano crosses between the buildings (seen mid-way)")
	if founder_out:
		var f := game.sim.founder()
		game.select_person(f.id)
		frame.call(2.2)
		await _frames(20)
		var ftext := PersonStatus.describe(game.sim, game.state, f)
		if out_dir != "":
			await _shot("street-routes-3-founder-crossing")
		shots.append({"file": "street-routes-3-founder-crossing", "tick": game.sim.now(), "person": ftext})
		game.close_all_modals()
	_write_json("street-routes%s.json" % _suffix(), {"shots": shots, "people": game.sim.people.size(),
		"crossed_the_street": crossed.size(), "format": SaveCodec.version_for(game.state, game.sim),
		"verify": Array(game.sim.verify())})
	_expect(game.sim.verify().is_empty(), "Simulation consistent: %s" % [game.sim.verify()])


func _l1_lunch(movie: bool) -> void:
	await _start_new_game()
	var state := _l1_tower()
	game._begin_play(state)
	game.set_speed(SimClock.Speed.PAUSED)
	game.settings.people_style = SettingsStore.PEOPLE_CLASSIC
	game._apply_settings()
	game.sim.founder_visits = false
	game.sim.stage_full_occupancy()
	game.close_all_modals()
	game.hud.toasts.clear()
	var bins := {} # 5-minute bin -> [set off, at the café, back, desk lunches started]
	var ev_index := {Lunch.Event.SET_OFF: 0, Lunch.Event.AT_CAFE: 1, Lunch.Event.BACK: 2, Lunch.Event.DESK_START: 3}
	game.sim.lunch_logged.connect(func(_pid: int, ev: int, _room: int, _why: int) -> void:
		if not ev_index.has(ev):
			return
		var b := (game.sim.now() % SimClock.SECONDS_PER_DAY) / 300
		var row: Array = bins.get(b, [0, 0, 0, 0])
		row[ev_index[ev]] += 1
		bins[b] = row)
	var floor_f := 2
	var frame := func(zoom: float) -> void:
		_frame_world(40.0, floor_f + 0.5, zoom)
	if movie:
		game.run_ticks(game.sim.day_start(1) + 11 * 3600 + 40 * 60 - game.sim.now())
		frame.call(1.3)
		await _frames(3)
		var f0 := Engine.get_frames_drawn()
		var t0 := game.state.clock.seconds
		game.set_speed(SimClock.Speed.FAST)
		await _frames(30 * 60)
		game.set_speed(SimClock.Speed.PAUSED)
		_write_json("l1-lunch-movie%s.json" % _suffix(), {"start_frame": f0, "end_frame": Engine.get_frames_drawn(),
			"start_tick": t0, "end_tick": game.state.clock.seconds, "people_style": "classic", "verify": Array(game.sim.verify())})
		return
	var shots: Array = []
	var snap := func(file: String, text: String) -> void:
		shots.append({"file": file, "tick": game.sim.now(), "inspector": text})
	game.run_ticks(game.sim.day_start(1) + 12 * 3600 + 35 * 60 - game.sim.now())
	# The busiest café on floor 2 at 12:35.
	var cafe: RoomInstance = null
	var best := -1
	for r: RoomInstance in state.rooms():
		if r.type_id == "cafe" and r.floor_index == floor_f and game.sim.lunch_counts().get(r.id, 0) > best:
			best = game.sim.lunch_counts().get(r.id, 0)
			cafe = r
	_expect(cafe != null and best > 0, "a café on floor 2 has lunch guests at 12:35 (%d)" % best)
	if cafe == null:
		return
	game.set_tool(Hud.TOOL_SELECT)
	game.selected_room_id = cafe.id
	game._show_selected_info()
	_frame_world(cafe.bay + cafe.width * 0.5, floor_f + 0.5, 2.0)
	await _frames(20)
	var cafe_text := RoomStatus.describe(game.sim, cafe)
	_expect(cafe_text.contains("Lunch: "), "the café inspector shows its lunch guests: %s" % cafe_text)
	if out_dir != "":
		await _shot("l1-lunch-1-cafe-1235")
	snap.call("l1-lunch-1-cafe-1235", cafe_text)
	var eater: Person = null
	for l: Lunch in game.sim.lunches.values():
		if l.cafe_id == cafe.id and l.phase == Lunch.Phase.EATING:
			eater = game.sim.people[l.person_id]
			break
	_expect(eater != null, "someone is eating there")
	var office: RoomInstance = null
	if eater != null:
		game.select_person(eater.id)
		await _frames(20)
		var who := PersonStatus.describe(game.sim, game.state, eater)
		_expect(who.contains("At lunch: "), "their panel says they are at lunch: %s" % who)
		if out_dir != "":
			await _shot("l1-lunch-2-worker-at-lunch")
		snap.call("l1-lunch-2-worker-at-lunch", who)
		office = state.get_room(eater.room_id)
	if office != null:
		game.selected_room_id = office.id
		game._show_selected_info()
		_frame_world(office.bay + office.width * 0.5, office.floor_index + 0.5, 2.0)
		await _frames(20)
		var otext := RoomStatus.describe(game.sim, office)
		_expect(otext.contains("at lunch"), "the office counts staff at lunch: %s" % otext)
		if out_dir != "":
			await _shot("l1-lunch-3-office-1235")
		snap.call("l1-lunch-3-office-1235", otext)
	game.run_ticks(game.sim.day_start(1) + 15 * 3600 - game.sim.now())
	game.selected_room_id = cafe.id
	game._show_selected_info()
	_frame_world(cafe.bay + cafe.width * 0.5, floor_f + 0.5, 2.0)
	await _frames(20)
	_expect(game.sim.lunches.is_empty(), "every lunch is over by 15:00 (%d under way)" % game.sim.lunches.size())
	if out_dir != "":
		await _shot("l1-lunch-4-after-lunch-1500")
	snap.call("l1-lunch-4-after-lunch-1500", RoomStatus.describe(game.sim, cafe))
	game.run_ticks(game.sim.day_start(2) + 9 * 3600 - game.sim.now())
	game.open_finances()
	await _frames(10)
	var r1 := game.sim.book.last_report()
	_expect(int(r1.get("lunch_income", 0)) > 0, "day 1 booked lunch takings")
	if out_dir != "":
		await _shot("l1-lunch-5-finances-day2")
	game.close_all_modals()
	var hist := []
	var keys := bins.keys()
	keys.sort()
	for b: int in keys:
		hist.append(["%02d:%02d" % [b * 5 / 60, b * 5 % 60]] + bins[b])
	_write_json("l1-lunch%s.json" % _suffix(), {"shots": shots, "people": game.sim.people.size(),
		"day1": {"lunch_guests": r1.get("lunch_guests", 0), "lunch_income": r1.get("lunch_income", 0),
			"visitors": r1.get("visitors", 0), "cafe_income": r1["income"].get("cafe", 0)},
		"histogram_columns": ["bin start", "set off", "at the café", "back at the desk", "desk lunches started"],
		"histogram": hist, "verify": Array(game.sim.verify())})
	_expect(game.sim.verify().is_empty(), "Simulation consistent: %s" % [game.sim.verify()])


func _fs1_founder() -> void:
	await _start_new_game()
	game.settings.people_style = SettingsStore.PEOPLE_MAKEHUMAN
	game._apply_settings()
	game.set_speed(SimClock.Speed.PAUSED)
	var problem := DemoTowers.people_tower(_demo_build)
	_expect(problem == "", "People tower builds: %s" % problem)
	game.close_all_modals()
	game.hud.toasts.clear()
	var arrived := func() -> bool:
		var f := game.sim.founder()
		return f != null and (f.state == Person.State.WALKING or f.state == Person.State.ON_STAIRS)
	var found := _tick_until(arrived, 2 * SimClock.SECONDS_PER_DAY)
	_expect(found, "Shano is walking in within two days")
	var layer := game.view.sim_layer
	var msg := game.show_founder()
	var sprite_frames := 0
	var classic_frames := 0
	for i in 20:
		await get_tree().process_frame
		sprite_frames += layer.drawn_founder_sprites
		classic_frames += layer.drawn_founder_classic
	var report := {"generic_set_installed": layer.sprites != null, "founder_set_installed": layer.founder_sprites != null,
		"find_message": msg, "frames_with_founder_sprite": sprite_frames, "frames_with_founder_classic": classic_frames,
		"founder_name": game.sim.person_name(game.sim.founder()) if game.sim.founder() != null else ""}
	_write_json("fs1-founder%s.json" % _suffix(), report)
	if out_dir != "":
		await _shot("fs1-founder-PRIVATE")
	_expect(layer.founder_sprites == null or sprite_frames > 0, "With his set installed he is drawn with it: %s" % [report])
	_expect(layer.founder_sprites != null or classic_frames > 0, "Without it he is his Classic figure: %s" % [report])
	_expect(game.sim.verify().is_empty(), "Simulation consistent: %s" % [game.sim.verify()])


## M1 evidence (docs/FOUNDER-MANAGER-PROPOSAL.md): Shano's manager day on the demo people tower,
## Classic figures. Stills: each time he settles into a new task (up to eight), he is selected
## and framed, and the inspector shows his task, where he is and why; m1-founder.json lists every
## decision of the day with those texts. Movie mode (--write-movie at 30 fps): the camera follows
## him from 08:58 at 10x game speed for --qa-seconds of video (default 60: about five game hours).
func _m1_founder(movie: bool) -> void:
	await _people_setup()
	game.settings.people_style = SettingsStore.PEOPLE_CLASSIC
	game._apply_settings()
	var decisions: Array = []
	game.sim.founder_decided.connect(func(task: int, room_id: int, reason: int, detail: Array) -> void:
		var r := game.state.get_room(room_id)
		decisions.append({"tick": game.sim.now(), "task": Outing.Task.keys()[task], "reason": Outing.Reason.keys()[reason],
			"room": room_id, "room_type": r.type_id if r != null else "", "floor": r.floor_index if r != null else 0, "detail": detail}))
	game.run_ticks(maxi(game.sim.day_start(1) + 8 * 3600 + 58 * 60 - game.sim.now(), 0))
	var follow := func() -> void:
		var f := game.sim.founder()
		if f != null:
			game.camera.centre_on(Vector2(game.view.sim_layer.x_to_world(f.x), game.view.sim_layer.floor_surface_y(f.floor) - WorldGrid.FLOOR_H * 0.4))
	var shots: Array = []
	if movie:
		_frame_world(29, 2.0, 1.6)
		var per := seconds if seconds > 0.0 else 60.0
		var f0 := Engine.get_frames_drawn()
		var t0 := game.sim.now()
		game.set_speed(SimClock.Speed.FASTEST)
		while Engine.get_frames_drawn() < f0 + int(per * 30.0):
			follow.call()
			var f := game.sim.founder()
			if f != null and game.selected_person_id != f.id:
				game.select_person(f.id)
			await _frames(1)
		game.set_speed(SimClock.Speed.PAUSED)
		shots.append({"what": "following Shano at 10x", "start_frame": f0, "end_frame": Engine.get_frames_drawn(), "start_tick": t0, "end_tick": game.sim.now()})
	else:
		var last_key := ""
		while game.sim.now() < game.sim.day_start(1) + 17 * 3600 + 45 * 60 and shots.size() < 8:
			game.run_ticks(30)
			var f := game.sim.founder()
			var o := game.sim.founder_outing()
			if f == null or o == null or f.state != Person.State.IN_ROOM or game.sim.now() - f.room_since < 60:
				continue
			var key := "%d:%d:%d" % [o.task, o.room_id, o.until]
			if key == last_key:
				continue
			last_key = key
			game.select_person(f.id)
			_frame_world(29, 2.0, 1.4)
			follow.call()
			await _frames(20)
			var text := PersonStatus.describe(game.sim, game.state, f)
			var name := "m1-founder-%d-%s" % [shots.size() + 1, String(Outing.Task.keys()[o.task]).to_lower()]
			if out_dir != "":
				await _shot(name)
			shots.append({"file": name, "tick": game.sim.now(), "inspector": text})
		var kinds := {}
		for d: Dictionary in decisions:
			kinds[d["task"]] = true
		_expect(not decisions.is_empty() and decisions[0]["task"] == "OFFICE", "his first task is office work: %s" % [decisions.slice(0, 1)])
		_expect(kinds.has("ROUND"), "he makes inspection rounds: %s" % [kinds.keys()])
		_expect(shots.size() >= 4, "several settled tasks were filmed (%d)" % shots.size())
		for s: Dictionary in shots:
			_expect(String(s["inspector"]).contains("Task: ") and String(s["inspector"]).contains("Why: "), "the inspector says his task and why: %s" % s["inspector"])
	_write_json("%s%s.json" % ["m1-founder-movie" if movie else "m1-founder", _suffix()],
		{"decisions": decisions, "shots": shots, "people_style": game.settings.people_style})
	_expect(game.sim.verify().is_empty(), "Simulation consistent: %s" % [game.sim.verify()])


## M3: Shano's Manager's Office in the game (Classic figures only: the MakeHuman sprites stay
## private). Built on floor 1 next to the offices; stills of him working at his desk, the room
## inspector, his own panel, his office empty at lunch-time and dark at night.
func _m3_office() -> void:
	await _people_setup()
	game.settings.people_style = SettingsStore.PEOPLE_CLASSIC
	game._apply_settings()
	var r := game.build_at("manager_office", 14, 1)
	_expect(r.is_ok(), "his office builds on floor 1: %s" % r.message)
	var mo := game.state.room_at(14, 1)
	_expect(mo != null and mo.type_id == "manager_office", "it stands at bay 14, floor 1")
	var second := game.build_at("manager_office", 14, 2)
	_expect(not second.is_ok() and second.message.contains("Only one"), "a second is refused with the reason: %s" % second.message)
	game.close_all_modals()
	game.hud.toasts.clear()
	if mo == null:
		return
	var shots: Array = []
	var f := game.sim.founder()
	var at_desk := func() -> bool:
		var p := game.sim.founder()
		var o := game.sim.founder_outing()
		return p != null and o != null and p.state == Person.State.IN_ROOM and p.room_id == mo.id \
				and o.task == Outing.Task.OFFICE and game.sim.now() - p.room_since >= 30
	game.run_ticks(maxi(game.sim.day_start(1) + 8 * 3600 + 50 * 60 - game.sim.now(), 0))
	var ok := _tick_until(at_desk, 6 * 3600)
	_expect(ok, "he works at his desk in his office (tick %d)" % game.sim.now())
	f = game.sim.founder()
	var centre := func(zoom: float) -> void:
		game.camera.set_zoom_level(zoom)
		game.camera.centre_on(Vector2(game.view.sim_layer.x_to_world(mo.bay * TransportNetwork.X_UNITS_PER_BAY + mo.width * 5), game.view.sim_layer.floor_surface_y(1) - WorldGrid.FLOOR_H * 0.5))
	if ok:
		for step: Array in [["m3-office-1-at-his-desk", 2.6, "none"], ["m3-office-2-room-inspector", 2.0, "room"], ["m3-office-3-his-panel", 2.0, "person"]]:
			if step[2] == "room":
				game.selected_room_id = mo.id
				game._show_selected_info()
			elif step[2] == "person":
				game.select_person(f.id)
			centre.call(step[1])
			await _frames(20)
			var text := PersonStatus.describe(game.sim, game.state, f) if step[2] == "person" else RoomStatus.describe(game.sim, mo)
			if out_dir != "":
				await _shot(step[0])
			shots.append({"file": step[0], "tick": game.sim.now(), "inspector": text})
		_expect(String(shots[1]["inspector"]).contains("Shano is in his office."), "the room inspector says he is in: %s" % shots[1]["inspector"])
		_expect(String(shots[2]["inspector"]).contains("Working in his office."), "his panel says he works in his office: %s" % shots[2]["inspector"])
	# Out of his office (on a circuit or at lunch): the room is empty and its light is off.
	var out := _tick_until(func() -> bool:
		var p := game.sim.founder()
		var inside := p != null and p.floor == mo.floor_index and p.x >= mo.bay * TransportNetwork.X_UNITS_PER_BAY \
				and p.x <= mo.end_bay() * TransportNetwork.X_UNITS_PER_BAY
		return p != null and not inside and not (p.state == Person.State.IN_ROOM and p.room_id == mo.id), 4 * 3600)
	if out:
		game.selected_room_id = mo.id
		game._show_selected_info()
		centre.call(2.0)
		await _frames(20)
		if out_dir != "":
			await _shot("m3-office-4-out-on-his-rounds")
		shots.append({"file": "m3-office-4-out-on-his-rounds", "tick": game.sim.now(), "inspector": RoomStatus.describe(game.sim, mo)})
	game.run_ticks(maxi(game.sim.day_start(1) + 22 * 3600 - game.sim.now(), 0))
	game.selected_room_id = mo.id
	game._show_selected_info()
	centre.call(1.6)
	await _frames(20)
	if out_dir != "":
		await _shot("m3-office-5-night")
	shots.append({"file": "m3-office-5-night", "tick": game.sim.now(), "inspector": RoomStatus.describe(game.sim, mo)})
	_write_json("m3-office%s.json" % _suffix(), {"shots": shots, "people_style": game.settings.people_style})
	_expect(game.sim.verify().is_empty(), "Simulation consistent: %s" % [game.sim.verify()])


## Runtime window changes: resize to the minimum and a wide size, then toggle fullscreen.
func _resize_and_fullscreen() -> void:
	var w := get_window()
	var original := w.size
	var results: Array[Dictionary] = []
	for target: Vector2i in [Vector2i(1024, 720), Vector2i(1500, 1000)]:
		w.size = target
		await _frames(15)
		results.append({"requested": [target.x, target.y], "actual": [w.size.x, w.size.y],
			"logical": [get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y]})
		_layout_check("resized-%dx%d" % [target.x, target.y])
	w.size = original
	await _frames(15)
	game.toggle_fullscreen()
	await _frames(20)
	var mode_after := DisplayServer.window_get_mode()
	results.append({"fullscreen_requested": true, "window_mode": mode_after, "size": [w.size.x, w.size.y]})
	_layout_check("fullscreen")
	game.toggle_fullscreen()
	await _frames(20)
	results.append({"fullscreen_requested": false, "window_mode": DisplayServer.window_get_mode(), "size": [w.size.x, w.size.y]})
	_expect(not game.settings.fullscreen, "Fullscreen toggles back off")
	_write_json("window-changes%s.json" % _suffix(), {"steps": results,
		"note": "window_mode 0=windowed, 3=fullscreen, 4=exclusive fullscreen. Under Xvfb there is no window manager."})


## Verifies that every visible interactive control lies fully inside the viewport and that
## the main HUD regions don't overlap each other.
func _layout_check(label: String) -> void:
	var vp := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	var report: Array[String] = []
	var controls: Array[Control] = []
	_collect(game.ui_layer, controls)
	for c: Control in controls:
		var r := c.get_global_rect()
		if r.size.x < 1 or r.size.y < 1:
			continue
		if not vp.grow(0.5).encloses(r):
			report.append("%s '%s' %s outside viewport %s" % [c.get_class(), c.name, r, vp.size])
	if game.mode == GameController.Mode.PLAYING and not game.has_modal():
		var regions: Array[Control] = [game.hud.top_bar, game.hud.right_column, game.hud.bottom_strip]
		for i in regions.size():
			for j in range(i + 1, regions.size()):
				if regions[i].visible and regions[j].visible and regions[i].get_global_rect().intersects(regions[j].get_global_rect()):
					report.append("%s overlaps %s" % [regions[i].name, regions[j].name])
		for b: Button in game.hud.tool_buttons.values():
			for l: Label in _labels_in(b):
				if l.get_minimum_size().x > b.size.x:
					report.append("Tool button text clipped: %s" % l.text)
	for line: String in report:
		_failures.append("[layout %s] %s" % [label, line])
	_write_json("layout-%s%s.json" % [label, _suffix()], {"viewport": [vp.size.x, vp.size.y], "problems": report, "controls_checked": controls.size()})


func _collect(node: Node, out: Array[Control]) -> void:
	for c: Node in node.get_children():
		if c is Control:
			var ctl := c as Control
			if not ctl.is_visible_in_tree():
				continue
			if ctl is BaseButton:
				out.append(ctl)
		_collect(c, out)


func _labels_in(node: Node) -> Array[Label]:
	var out: Array[Label] = []
	for c: Node in node.get_children():
		if c is Label:
			out.append(c as Label)
		out.append_array(_labels_in(c))
	return out


func _soak() -> void:
	if capital > 0:
		game.rules.starting_balance = mini(capital, GameRules.MAX_MONEY)
	await _start_new_game()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261219
	var end_ms := Time.get_ticks_msec() + int(minutes * 60000.0)
	var actions := 0
	var builds := 0
	var demolitions := 0
	var saves := 0
	var loads := 0
	var undos := 0
	var frame_samples: PackedFloat32Array = PackedFloat32Array()
	var rss_start := _rss_mb()
	var rss_peak := rss_start
	var last_report := Time.get_ticks_msec()
	var timeline: Array[Dictionary] = []
	var minute_frames := PackedFloat32Array()
	var max_rooms := 0
	var dialogs_closed := 0
	while Time.get_ticks_msec() < end_ms:
		# Random clicks reach the HUD on purpose, including its Menu button. A player who opens a
		# dialog by accident closes it with Escape before going on; without this, later clicks
		# could press Quit, and the soak would end with no result.
		if game.has_modal():
			_key(KEY_ESCAPE)
			await _frames(2)
			if game.has_modal():
				_failures.append("Soak: a dialog did not close with Escape")
				break
			dialogs_closed += 1
			continue
		var roll := rng.randf()
		var vp := get_viewport().get_visible_rect().size
		var growing := soak_rooms > 0 and game.state.room_count() < soak_rooms
		QaDriver.current_step = "soak action %d (roll %.2f)" % [actions, roll]
		if soak_rooms > 0 and (roll < 0.45 or (growing and roll < 0.6)):
			if await _soak_build_valid(rng):
				builds += 1
		elif soak_rooms > 0 and roll < 0.6:
			if await _soak_demolish_valid(rng):
				demolitions += 1
		elif roll < 0.45:
			var ids := game.rules.type_ids()
			var tool_id: String = ids[rng.randi() % ids.size()]
			_press_button(game.hud.tool_buttons[tool_id])
			await _frames(1)
			var target := _cell_screen(rng.randi_range(0, game.rules.plot_width), rng.randi_range(0, mini(game.state.highest_floor() + 2, game.rules.floor_count)))
			var before := game.state.room_count()
			_click(target)
			if game.state.room_count() > before:
				builds += 1
		elif roll < 0.6:
			_press_button(game.hud.tool_buttons["demolish"])
			var rooms := game.state.rooms()
			if not rooms.is_empty():
				var r: RoomInstance = rooms[rng.randi() % rooms.size()]
				var before := game.state.room_count()
				_click(_cell_screen(r.bay + 0.5, r.floor_index))
				if game.state.room_count() < before:
					demolitions += 1
		elif roll < 0.64 and _first_lift() != null:
			await _soak_resize_lift(rng)
		elif roll < 0.68 and not growing:
			_key(KEY_Z, true)
			undos += 1
		elif roll < 0.72:
			_key(KEY_Y, true)
		elif roll < 0.82:
			# Camera: wheel zoom at a random point, keyboard pan, occasional reset.
			_wheel(Vector2(rng.randf() * vp.x, rng.randf() * vp.y), rng.randf() < 0.5)
			if rng.randf() < 0.1:
				_key(KEY_HOME)
		elif roll < 0.86:
			# Clicks on HUD controls must never build.
			var before_rooms := game.state.room_count()
			_press_button(game.hud.tool_buttons["office"])
			_click(game.hud.top_bar.get_global_rect().get_center())
			_click(game.hud.build_bar.get_global_rect().position + Vector2(3, 3))
			_expect(game.state.room_count() == before_rooms, "Clicking HUD panels never builds")
			_key(KEY_ESCAPE)
		elif roll < 0.9:
			game.open_pause_menu()
			await _frames(2)
			var before_rooms := game.state.room_count()
			_click(Vector2(vp.x * 0.1, vp.y * 0.5)) # click on the dim backdrop behind the menu
			_expect(game.state.room_count() == before_rooms, "Clicks behind a modal never reach the world")
			game.close_all_modals()
		elif roll < 0.95:
			var slot := rng.randi_range(1, SaveStore.SLOT_COUNT)
			var snapshot := JSON.stringify(SaveCodec.state_to_dict(game.state), "", true)
			if game.save_to_slot(slot):
				saves += 1
				var loaded := game.store.load_slot(slot)
				_expect(loaded.ok and JSON.stringify(SaveCodec.state_to_dict(loaded.state), "", true) == snapshot, "Saved slot %d reloads identically" % slot)
			game.close_all_modals()
		else:
			var slot := rng.randi_range(1, SaveStore.SLOT_COUNT)
			if game.store.info(slot).valid:
				var expected := JSON.stringify(SaveCodec.state_to_dict(game.store.load_slot(slot).state), "", true)
				game.saved_revision = game.state.revision # treat as saved so no discard prompt appears
				if game.load_from_slot(slot):
					loads += 1
					_expect(JSON.stringify(SaveCodec.state_to_dict(game.state), "", true) == expected, "Loaded slot %d matches file" % slot)
			game.close_all_modals()
		actions += 1
		var t0 := Time.get_ticks_usec()
		await get_tree().process_frame
		frame_samples.append((Time.get_ticks_usec() - t0) / 1000.0)
		minute_frames.append(frame_samples[frame_samples.size() - 1])
		max_rooms = maxi(max_rooms, game.state.room_count())
		var problems := game.state.verify_integrity()
		if not problems.is_empty():
			_failures.append("Integrity failure after %d actions: %s" % [actions, problems[0]])
			break
		if game.view.visual_count() != game.state.room_count():
			await _frames(2)
			_expect(game.view.visual_count() == game.state.room_count(), "View and state room counts agree")
		_expect(game.state.balance == game.rules.starting_balance - game.state.total_spent + game.state.total_refunded, "Ledger balanced")
		if _failures.size() > 20:
			break
		if actions % 50 == 0:
			rss_peak = maxf(rss_peak, _rss_mb())
		if Time.get_ticks_msec() - last_report > 60000:
			last_report = Time.get_ticks_msec()
			var mstats := _stats(minute_frames)
			minute_frames = PackedFloat32Array()
			timeline.append({"minute": timeline.size() + 1, "actions": actions, "rooms": game.state.room_count(),
				"rss_mb": _rss_mb(), "frame_ms_avg": mstats.get("avg", 0.0), "frame_ms_p95": mstats.get("p95", 0.0),
				"frame_ms_max": mstats.get("max", 0.0), "errors_so_far": _capture.count(),
				"objects": Performance.get_monitor(Performance.OBJECT_COUNT), "nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
				"fps": Engine.get_frames_per_second()})
			print("soak minute %d: %d actions, %d rooms, %.1f MB RSS, %d nodes, frame avg %.1f ms" % [timeline.size(), actions, game.state.room_count(), _rss_mb(), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), mstats.get("avg", 0.0)])
	_write_json("soak-report%s.json" % _suffix(), {
		"minutes_requested": minutes, "dialogs_closed": dialogs_closed, "target_rooms": soak_rooms, "max_rooms": max_rooms,
		"starting_capital": game.rules.starting_balance, "actions": actions, "builds": builds, "demolitions": demolitions,
		"undo_presses": undos, "lift_resizes": _lift_resized, "lift_refused_presses": _lift_refused, "saves_verified": saves, "loads_verified": loads, "final_rooms": game.state.room_count(),
		"rss_start_mb": rss_start, "rss_peak_mb": rss_peak, "rss_end_mb": _rss_mb(),
		"timeline": timeline, "frame_ms": _stats(frame_samples),
	})


## Large-tower soak: finds a placement the rules accept, frames it on screen and builds it with
## a real tool-button press and mouse click. Returns true if the click built the room.
func _soak_build_valid(rng: RandomNumberGenerator) -> bool:
	# Random guesses almost never hit a free, supported spot once the tower is dense, so scan
	# floors in random order and pick a random accepted placement on the first floor that has one.
	var ids := game.rules.type_ids()
	var tool_id: String = ids[rng.randi() % ids.size()]
	var w := game.rules.get_type(tool_id).width_bays
	var floors: Array = range(0, mini(game.state.highest_floor() + 2, game.rules.floor_count))
	for i in range(floors.size() - 1, 0, -1): # seeded shuffle keeps the soak reproducible
		var j := rng.randi_range(0, i)
		var tmp: int = floors[i]
		floors[i] = floors[j]
		floors[j] = tmp
	for f: int in floors:
		var bays: Array[int] = []
		for bay in range(0, game.rules.plot_width - w + 1):
			if game.state.check_build(tool_id, bay, f).is_ok():
				bays.append(bay)
		if bays.is_empty():
			continue
		var bay: int = bays[rng.randi() % bays.size()]
		_press_button(game.hud.tool_buttons[tool_id])
		game.camera.centre_on(Vector2((bay + w * 0.5) * WorldGrid.BAY_W, -(f + 0.5) * WorldGrid.FLOOR_H))
		await _frames(1)
		var target := _cell_screen(bay + w * 0.5, f)
		if _over_hud(target):
			return false
		var before := game.state.room_count()
		_click(target)
		return game.state.room_count() > before
	return false


var _lift_resized := 0
var _lift_refused := 0


## A screen point inside `lift`'s shaft where no person is drawn, or (-1, -1) if every candidate
## point has someone on it. Checked against the game's own person hit test.
func _free_lift_point(lift: RoomInstance) -> Vector2:
	for f in range(lift.floor_index, lift.floor_index + lift.height):
		for fy: float in [0.9, 0.5, 0.15]:
			for bx: float in [1.5, 0.5, 2.5]:
				var world := Vector2((lift.bay + bx) * WorldGrid.BAY_W, -(f + fy) * WorldGrid.FLOOR_H)
				if game.state.room_at(int(lift.bay + bx), f) != lift:
					continue
				if game.view.sim_layer.person_at(world) != 0:
					continue
				return _world_to_screen(world)
	return Vector2(-1.0, -1.0)


func _first_lift() -> RoomInstance:
	for r: RoomInstance in game.state.rooms():
		if r.type_id == "lift":
			return r
	return null


## Selects a lift shaft by real click and presses one of its inspector buttons. A disabled
## button must change nothing; an enabled one must change the shaft's span by exactly one floor.
func _soak_resize_lift(rng: RandomNumberGenerator) -> void:
	var lifts: Array[RoomInstance] = []
	for r: RoomInstance in game.state.rooms():
		if r.type_id == "lift":
			lifts.append(r)
	var lift := lifts[rng.randi() % lifts.size()]
	_key(KEY_Q)
	game.camera.centre_on(Vector2((lift.bay + 1.5) * WorldGrid.BAY_W, -(lift.floor_index + 0.5) * WorldGrid.FLOOR_H))
	await _frames(1)
	# A click on a person selects that person first (F2), and riders and queues stand in the
	# shaft: aim at a point of the shaft with nobody drawn there.
	var target := _free_lift_point(lift)
	if target.x < 0.0 or _over_hud(target):
		return
	_click(target)
	await _frames(1)
	if game.selected_room_id != lift.id:
		_failures.append("Soak: clicking a lift shaft did not select it")
		return
	var actions: Array = game.hud.lift_buttons.keys()
	var b: Button = game.hud.lift_buttons[actions[rng.randi() % actions.size()]]
	var before := lift.copy()
	var snapshot := JSON.stringify(SaveCodec.state_to_dict(game.state))
	# Read before pressing: a successful resize refreshes the inspector, which may then disable
	# the same button (e.g. the shaft now touches a neighbour).
	var was_disabled := b.disabled
	_press_button(b)
	await _frames(1)
	var after := game.state.get_room(lift.id)
	if was_disabled:
		_lift_refused += 1
		_expect(JSON.stringify(SaveCodec.state_to_dict(game.state)) == snapshot, "A disabled lift button changes nothing")
	else:
		_lift_resized += 1
		_expect(after != null and absi(after.height - before.height) == 1, "A lift button changes the shaft by one floor")
	_key(KEY_ESCAPE)


## Demolishes, by real click, a room the rules allow to be removed (nothing above it).
func _soak_demolish_valid(rng: RandomNumberGenerator) -> bool:
	var candidates: Array[RoomInstance] = []
	for r: RoomInstance in game.state.rooms():
		if game.state.check_demolish(r.id).is_ok():
			candidates.append(r)
	if candidates.is_empty():
		return false
	var r := candidates[rng.randi() % candidates.size()]
	_press_button(game.hud.tool_buttons["demolish"])
	game.camera.centre_on(Vector2((r.bay + r.width * 0.5) * WorldGrid.BAY_W, -(r.floor_index + 0.5) * WorldGrid.FLOOR_H))
	await _frames(1)
	var target := _cell_screen(r.bay + r.width * 0.5, r.floor_index)
	if _over_hud(target):
		return false
	var before := game.state.room_count()
	_click(target)
	return game.state.room_count() < before


## A real mouse sends every wheel step as a press followed by a release. Sending only the press
## leaves Godot believing a button is held on whatever control was under the cursor, which then
## keeps mouse focus (and produced stray tooltips plus engine errors in an earlier soak).
func _wheel(pos: Vector2, up: bool) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = pos
		e.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
		e.pressed = pressed
		e.factor = 1.0
		get_viewport().push_input(e, true)


func _over_hud(p: Vector2) -> bool:
	return not game.hud.world_rect().grow(-4).has_point(p)


## Hover-hint matrix on the real exported build: for every HUD button with a hint, rest the mouse
## on it until the hint shows, then perform each kind of action a player might take next, and
## require the hint to behave and no engine error to be logged. This exists because Godot 4.7.2
## *release* templates log errors whenever an engine tooltip popup closes, which only an exported
## build can show (see src/ui/hover_tip.gd).
func _hints() -> void:
	await _start_new_game()
	game.hover_tip.delay = 0.15
	for i in 3:
		_press_button(game.hud.tool_buttons["lobby"])
		await _frames(1)
		_click(_cell_screen(2 + i * 7, 0))
		await _frames(1)
	var buttons: Array[Button] = []
	for n: Node in game.hud.find_children("*", "Button", true, false):
		var b := n as Button
		if b.is_visible_in_tree() and not HoverTip.hint_of(b).is_empty():
			buttons.append(b)
	_expect(buttons.size() >= 8, "HUD buttons have hover hints (%d found)" % buttons.size())
	var actions: Array[String] = ["move_away", "click_world", "undo", "redo", "wheel", "home", "escape",
		"pause", "save", "load", "other_tool", "build_room", "demolish_room", "press_same"]
	var vp := get_viewport().get_visible_rect().size
	var combos := 0
	for b: Button in buttons:
		for act: String in actions:
			QaDriver.current_step = "hint %s then %s" % [b.name, act]
			if not b.is_visible_in_tree():
				continue
			_move(b.get_global_rect().get_center())
			var t := Time.get_ticks_msec()
			while Time.get_ticks_msec() - t < 400:
				await get_tree().process_frame
			_expect(game.hover_tip.shown_text() == HoverTip.hint_of(b), "Hint shown for %s before %s (shown: \"%s\")" % [b.name, act, game.hover_tip.shown_text()])
			match act:
				"move_away": _move(Vector2(vp.x * 0.5, vp.y * 0.45))
				"click_world": _click(Vector2(vp.x * 0.5, vp.y * 0.45))
				"undo": _key(KEY_Z, true)
				"redo": _key(KEY_Y, true)
				"wheel": _wheel(b.get_global_rect().get_center(), true)
				"home": _key(KEY_HOME)
				"escape": _key(KEY_ESCAPE)
				"pause":
					game.open_pause_menu()
					await _frames(2)
					game.close_all_modals()
				"save":
					game.save_to_slot(1)
					game.close_all_modals()
				"load":
					game.saved_revision = game.state.revision
					if game.store.info(1).valid:
						game.load_from_slot(1)
					game.close_all_modals()
				"other_tool": _press_button(game.hud.tool_buttons["office"])
				"build_room":
					_press_button(game.hud.tool_buttons["lobby"])
					await _frames(1)
					_click(_cell_screen(40, 0))
				"demolish_room":
					_press_button(game.hud.tool_buttons["demolish"])
					await _frames(1)
					_click(_cell_screen(40.5, 0))
				"press_same": _click(b.get_global_rect().get_center())
			await _frames(3)
			_move(Vector2(vp.x * 0.5, vp.y * 0.4))
			await _frames(3)
			_expect(game.hover_tip.shown_text() == "", "Hint hidden after %s then moving to the world" % act)
			game.close_all_modals() # Escape may have opened the pause menu
			await _frames(2)
			combos += 1
	var popups := get_tree().root.find_children("*", "Popup", true, false).size()
	_expect(popups == 0, "No engine Popup windows created (%d found)" % popups)
	_write_json("hints-report%s.json" % _suffix(), {"buttons": buttons.size(), "combinations": combos, "engine_popups": popups})


func _benchmark() -> void:
	await _start_new_game()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bench_vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = bench_max_fps
	# Deterministic dense-tower rendering scenario (money is irrelevant here, so rooms are placed
	# with restore_room, which still enforces every geometry rule): lobbies across the ground,
	# then rows of offices / apartments / cafés on floors 1-24.
	var s := TowerState.new(game.rules)
	var next := 1
	var b := 0
	while b + 6 <= game.rules.plot_width:
		s.restore_room(RoomInstance.new(next, "lobby", b, 0, 6))
		next += 1
		b += 6
	var pattern: Array[String] = ["office", "apartment", "cafe"]
	for f in range(1, 25):
		var t: String = pattern[f % 3]
		var w := game.rules.get_type(t).width_bays
		var x := 0
		while x + w <= 60:
			if s.restore_room(RoomInstance.new(next, t, x, f, w)).is_ok():
				next += 1
			x += w
	s.restore_counters(game.rules.starting_balance, 0, 0, next)
	_expect(s.verify_integrity().is_empty(), "Benchmark tower is valid")
	game._begin_play(s)
	game.close_all_modals()
	await _frames(120) # let construction effects finish
	_apply_hidden_layers()
	var vp_rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	var rooms := s.room_count()
	var samples := PackedFloat32Array()
	var render_cpu := PackedFloat32Array()
	var render_gpu := PackedFloat32Array()
	var start := Time.get_ticks_usec()
	var duration_us := int(seconds * 1_000_000.0)
	var last := start
	var top := -25.0 * WorldGrid.FLOOR_H
	while Time.get_ticks_usec() - start < duration_us:
		var p := float(Time.get_ticks_usec() - start) / duration_us
		# Fixed camera path: sweep across the tower while zooming between 0.5x and 1.6x.
		game.camera.set_zoom_level(1.05 + 0.55 * sin(p * TAU * 2.0))
		game.camera.position = Vector2(game.rules.plot_width * WorldGrid.BAY_W * (0.5 + 0.35 * sin(p * TAU)), top * (0.5 + 0.4 * cos(p * TAU * 1.5)))
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		samples.append((now - last) / 1000.0)
		last = now
		render_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu())
		render_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp_rid))
	var env := _display_environment()
	var frame := _stats(samples)
	_write_json("benchmark%s.json" % _suffix(), {
		"rooms": rooms, "seconds": seconds, "hidden_layers": Array(hide_layers),
		"vsync": "enabled" if DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED else "disabled",
		"vsync_requested": "enabled" if bench_vsync else "disabled",
		"max_fps": Engine.max_fps, "environment": env,
		"frame_ms": frame, "process_rss_mb": _rss_mb(),
		"render_cpu_ms": _stats(render_cpu), "render_gpu_ms": _stats(render_gpu),
		"draw_calls_last_frame": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"canvas_items_last_frame": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
	})


	# Plain summary for pasting into a report.
	print("BENCH gpu=\"%s\" vendor=\"%s\" api=\"%s\" method=%s driver=%s" % [
		env["adapter"], env["adapter_vendor"], env["api_version"], env["rendering_method"], env["rendering_driver"]])
	# vsync: what the driver actually reports, with the request alongside (some drivers, e.g.
	# Xvfb/llvmpipe, refuse to change it).
	print("BENCH window=%dx%d screen=%dx%d refresh=%s mode=%s vsync=%s (requested %s) max_fps=%d" % [
		env["window_size"][0], env["window_size"][1], env["screen_size"][0], env["screen_size"][1],
		("%.1fHz" % env["refresh_hz"]) if env["refresh_hz"] > 0.0 else "unknown", env["window_mode"],
		"on" if DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED else "off",
		"on" if bench_vsync else "off", Engine.max_fps])
	print("BENCH rooms=%d frame_ms avg=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f avg_fps=%.1f" % [
		rooms, frame["avg"], frame["p50"], frame["p95"], frame["p99"], frame["max"], frame["avg_fps"]])


## What the game is actually rendering with (the selected adapter, not merely the detected ones),
## plus the display mode and any GPU-offload variables the user set when launching.
func _display_environment() -> Dictionary:
	var win := get_window()
	var screen := DisplayServer.window_get_current_screen()
	var offload := {}
	for v: String in ["__NV_PRIME_RENDER_OFFLOAD", "__GLX_VENDOR_LIBRARY_NAME", "__VK_LAYER_NV_optimus", "DRI_PRIME", "MESA_VK_DEVICE_SELECT"]:
		if OS.has_environment(v):
			offload[v] = OS.get_environment(v)
	var modes := {Window.MODE_WINDOWED: "windowed", Window.MODE_MINIMIZED: "minimized", Window.MODE_MAXIMIZED: "maximized",
		Window.MODE_FULLSCREEN: "fullscreen", Window.MODE_EXCLUSIVE_FULLSCREEN: "exclusive-fullscreen"}
	return {
		"adapter": RenderingServer.get_video_adapter_name(),
		"adapter_vendor": RenderingServer.get_video_adapter_vendor(),
		"adapter_type": RenderingServer.get_video_adapter_type(),
		"api_version": RenderingServer.get_video_adapter_api_version(),
		"rendering_method": RenderingServer.get_current_rendering_method(),
		"rendering_driver": RenderingServer.get_current_rendering_driver_name(),
		"display_server": DisplayServer.get_name(),
		"window_size": [win.size.x, win.size.y],
		"window_mode": modes.get(win.mode, str(win.mode)),
		"screen_size": [DisplayServer.screen_get_size(screen).x, DisplayServer.screen_get_size(screen).y],
		# -1 or NaN when the display server cannot tell (e.g. Xvfb); stored as -1 = unknown.
		"refresh_hz": _known_rate(DisplayServer.screen_get_refresh_rate(screen)),
		"screen_dpi": DisplayServer.screen_get_dpi(screen),
		"screen_scale": DisplayServer.screen_get_scale(screen),
		"offload_env": offload,
	}


static func _known_rate(hz: float) -> float:
	return hz if not is_nan(hz) and hz > 0.0 else -1.0


func _apply_hidden_layers() -> void:
	for layer: String in hide_layers:
		match layer:
			"backdrop": game.backdrop.visible = false
			"ground": game.view.ground.visible = false
			"structure": game.view.structure.visible = false
			"rooms": # rooms and the shafts drawn above them (U3 shaft layer)
				game.view.rooms_root.visible = false
				game.view.shafts_root.visible = false
			"ui": game.ui_layer.visible = false
			"anim":
				for v: Node in game.view.rooms_root.get_children() + game.view.shafts_root.get_children():
					if v is RoomVisual and (v as RoomVisual)._anim != null:
						(v as RoomVisual)._anim.visible = false
			_: _failures.append("Unknown --qa-hide layer '%s'." % layer)


## Resident memory of this process in MiB (Linux /proc; -1 where unavailable). Godot's own
## static-memory monitor reports 0 in release builds, so it isn't used.
func _rss_mb() -> float:
	if OS.get_name() != "Linux":
		return -1.0
	# /proc files report a length of 0, so read line by line instead of get_file_as_string.
	var f := FileAccess.open("/proc/self/status", FileAccess.READ)
	if f == null:
		return -1.0
	for i in 80:
		var line := f.get_line()
		if line.begins_with("VmRSS:"):
			return line.get_slice(":", 1).strip_edges().get_slice(" ", 0).to_float() / 1024.0
	return -1.0


func _stats(samples: PackedFloat32Array) -> Dictionary:
	if samples.is_empty():
		return {}
	var sorted := samples.duplicate()
	sorted.sort()
	var total := 0.0
	for v: float in samples:
		total += v
	var avg := total / samples.size()
	var pick := func(q: float) -> float: return sorted[clampi(int(q * (sorted.size() - 1)), 0, sorted.size() - 1)]
	return {"frames": samples.size(), "avg": avg, "avg_fps": 1000.0 / avg, "p50": pick.call(0.5), "p95": pick.call(0.95),
		"p99": pick.call(0.99), "max": sorted[sorted.size() - 1], "min": sorted[0]}


class QaErrorLog extends Logger:
	var _m := Mutex.new()
	var _e: PackedStringArray = PackedStringArray()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, bt: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		var where := ""
		for b: ScriptBacktrace in bt:
			if b.get_frame_count() > 0:
				where = " <- %s:%d %s" % [b.get_frame_file(0), b.get_frame_line(0), b.get_frame_function(0)]
				break
		_m.lock()
		_e.append("%s (%s:%d %s)%s [during: %s]" % [rationale if not rationale.is_empty() else code, file, line, function, where, QaDriver.current_step])
		_m.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass

	func count() -> int:
		_m.lock()
		var n := _e.size()
		_m.unlock()
		return n

	func take() -> PackedStringArray:
		_m.lock()
		var c := _e.duplicate()
		_e.clear()
		_m.unlock()
		return c


# --- P2 evidence --------------------------------------------------------------------------------

## Builds one room with the real mouse flow: its tool button, then a click centred on the room.
func _mouse_build(type_id: String, bay: int, floor_index: int) -> bool:
	var t := game.rules.get_type(type_id)
	_press_button(game.hud.tool_buttons[type_id])
	await _frames(2)
	_click(_cell_screen(bay + t.width_bays / 2.0, floor_index))
	await _frames(3)
	var r := game.state.room_at(bay, floor_index)
	return r != null and r.type_id == type_id and r.bay == bay and r.floor_index == floor_index


## P2-DESIGN 7.5 evidence (run with --write-movie for a clip): a tower built from an empty plot
## with the mouse through the normal build tools, no stage_full_occupancy. Tenants move in on their
## own; the run looks ahead (on a copy) for the first natural stop where 2+ get off and 2+ get
## on, then films the lift close-up at 1x around it, logs every door crossing of the filmed
## window to p2-transfers.jsonl, and takes stills with and without the diagnostic overlay plus a
## far-zoom badge still. Writes p2-lift.json (frame numbers, so the clip can be cut exactly).
func _p2_lift() -> void:
	# New Game starts at 1x; pause in the same frame as the click so no game time passes in
	# real time (otherwise the clock, and so the whole run, depends on frame timing).
	var b: Button = game.modal_host.find_child("NewGameButton", true, false)
	_expect(b != null, "Main menu has a New Game button")
	if b == null:
		return
	_press_button(b)
	game.set_speed(SimClock.Speed.PAUSED)
	var start_clock := game.state.clock.seconds
	await _frames(5)
	_expect(game.mode == GameController.Mode.PLAYING, "New Game starts play")
	_frame_world(27, 3.0, 0.55)
	await _frames(20)
	var plan: Array[Array] = [["lobby", 16, 0], ["lobby", 22, 0], ["lobby", 31, 0], ["lobby", 37, 0], ["cafe", 10, 0]]
	for f in range(1, 7):
		plan.append(["office", 20, f])
		plan.append(["apartment", 31, f])
	var built := 0
	for p: Array in plan:
		if await _mouse_build(p[0], p[1], p[2]):
			built += 1
		else:
			_failures.append("Mouse build failed: %s at bay %d floor %d" % p)
	# The shaft: press on the ground floor, drag up to floor 6, release (bays 28-30).
	_press_button(game.hud.tool_buttons["lift"])
	await _frames(2)
	_hw_mouse(_cell_screen(29.5, 0))
	_hw_mouse(_cell_screen(29.5, 0), true)
	await _frames(3)
	_hw_mouse(_cell_screen(29.5, 6))
	await _frames(10)
	_hw_mouse(_cell_screen(29.5, 6), false)
	await _frames(5)
	var lift := game.state.room_at(28, 3)
	_expect(lift != null and lift.type_id == "lift" and lift.floor_index == 0 and lift.height == 7, "Mouse drag built the lift G-6")
	_expect(built == plan.size(), "Every room built by mouse (%d of %d)" % [built, plan.size()])
	_key(KEY_ESCAPE)
	game.close_all_modals()
	game.hud.toasts.clear()
	if lift == null:
		return
	var build_clock := game.state.clock.seconds
	_expect(build_clock == start_clock, "No game time passed while building (%d -> %d)" % [start_clock, build_clock])
	var build_hash := SaveCodec.encode(game.state, 1, game.sim).sha256_text()
	# Tenants move in by themselves; run into day 3 so offices and flats are let.
	game.run_ticks(maxi(game.sim.day_start(3) + 7 * 3600 + 1800 - game.state.clock.seconds, 0))
	var lets := game.sim.units_let()
	# Look ahead on a copy for the first natural busy stop (deterministic: the game repeats it).
	var copy := SaveCodec.decode(SaveCodec.encode(game.state, 1, game.sim), game.rules)
	var stop_at := -1
	var stop_floor := 0
	if copy.ok:
		var ccar: LiftCar = copy.sim.cars[lift.id]
		for i in 3 * 86400:
			copy.sim.tick()
			if ccar.door == LiftCar.Door.OPENING and ccar.timer == 1:
				var off := 0
				for pid: int in ccar.passengers:
					if copy.sim.people[pid].current_leg().to_floor == ccar.floor_index():
						off += 1
				if off >= 2 and ccar.waiting.get(ccar.floor_index(), []).size() >= 2:
					stop_at = copy.sim.now() + 1
					stop_floor = ccar.floor_index()
					break
	_expect(stop_at > 0, "A natural stop with 2+ getting off and 2+ getting on occurred (units let: %d)" % lets)
	if stop_at < 0:
		return
	game.run_ticks(stop_at - 45 - game.state.clock.seconds)
	# Saved here so the stills can be taken at the very same stop after filming it.
	_expect(game.save_to_slot(3), "Saved before the stop")
	game.hud.toasts.clear() # day-closed and save notices would cover the landing in the clip
	var log: Array[String] = []
	var car: LiftCar = game.sim.cars[lift.id]
	var on_transfer := func(pid: int, car_id: int, fl: int, boarded: bool, t: int) -> void:
		var p: Person = game.sim.people.get(pid)
		var dest := p.current_leg().to_floor if p != null and p.current_leg() != null else -99
		log.append(JSON.stringify({"tick": t, "clock": "%02d:%02d:%02d" % [(t / 3600) % 24, (t / 60) % 60, t % 60],
			"person": pid, "car": car_id, "floor": fl, "event": "on" if boarded else "off", "dest_after": dest,
			"aboard_after": car.passengers.size(), "capacity": car.capacity, "waiting_here_after": car.waiting.get(fl, []).size()}))
	game.sim.transferred.connect(on_transfer)
	_frame_world(29.5, stop_floor + 0.55, 2.3)
	_move(Vector2(5, 5))
	var clip_start_frame := Engine.get_frames_drawn()
	var clip_start_tick := game.state.clock.seconds
	game.set_speed(SimClock.Speed.NORMAL)
	var film := seconds if seconds > 0.0 else 8.0
	await _frames(int(film * 30))
	# However fast frames come, keep filming until the stop is over (doors closing).
	while game.state.clock.seconds < stop_at + 60:
		await _frames(1)
	game.set_speed(SimClock.Speed.PAUSED)
	var clip_end_frame := Engine.get_frames_drawn()
	var clip_end_tick := game.state.clock.seconds
	game.sim.transferred.disconnect(on_transfer)
	# Stills of the same stop: reload the save made before it, then pause at its moments.
	_expect(game.load_from_slot(3), "Reloaded the save made before the stop")
	game.close_all_modals()
	game.hud.toasts.clear()
	car = game.sim.cars[lift.id]
	_frame_world(29.5, stop_floor + 0.55, 2.3)
	_move(Vector2(5, 5))
	game.hud.toasts.clear()
	var shots := [[stop_at + 2, "p2-stop-1-first-exit"], [stop_at + 6, "p2-stop-2-second-exit"],
		[stop_at + 10, "p2-stop-3-first-boarding"]]
	for sh: Array in shots:
		game.run_ticks(maxi(int(sh[0]) - game.state.clock.seconds, 0))
		game.view.sim_layer.alpha = 0.5
		await _frames(5)
		await _shot(sh[1])
	game.view.sim_layer.diagnostics = true
	await _frames(3)
	await _shot("p2-stop-3-first-boarding-overlay")
	game.view.sim_layer.diagnostics = false
	_frame_block()
	await _frames(5)
	await _shot("p2-block")
	# Far zoom on the same stop once the boarders are aboard: the exact "×N" count on the car.
	game.run_ticks(maxi(stop_at + 20 - game.state.clock.seconds, 0))
	game.camera.set_zoom_level(0.01) # the camera's minimum, as far out as the player can go
	game.camera.centre_on(Vector2(29 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 3.0))
	await _frames(40)
	var badge := game.view.sim_layer.badge_total
	var scale := game.view.sim_layer.screen_scale()
	await _shot("p2-zoomed-out-badge")
	_expect(car.passengers.size() >= 1, "Riders aboard for the zoomed-out still (%d)" % car.passengers.size())
	_expect(game.view.sim_layer.drawn_riders == car.passengers.size(), "Every rider drawn when zoomed out")
	# The count shows only where riders are simple shapes; on a large window the camera's
	# minimum zoom still draws them in full, countable by eye, and no badge is wanted.
	var want := car.passengers.size() if scale < SimLayer.DETAIL_ZOOM else 0
	_expect(badge == want, "Zoomed-out badge shows %d, expected %d (screen scale %.2f)" % [badge, want, scale])
	var f := FileAccess.open(out_dir.path_join("p2-transfers%s.jsonl" % _suffix()), FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(log) + "\n")
		f.close()
	_write_json("p2-lift%s.json" % _suffix(), {"build_clock": build_clock, "build_state_sha256": build_hash,
		"rooms": game.state.rooms().map(func(r: RoomInstance) -> String: return "%s@%d,%d h%d" % [r.type_id, r.bay, r.floor_index, r.height]),
"commit_note": "see the PR comment for the commit", "built_by_mouse": built,
		"units_let": lets, "stop_tick": stop_at, "stop_floor": stop_floor, "clip_start_frame": clip_start_frame,
		"clip_end_frame": clip_end_frame, "clip_start_tick": clip_start_tick, "clip_end_tick": clip_end_tick,
		"transfers_logged": log.size(), "badge_shown": badge, "zoomed_out_screen_scale": scale, "verify": Array(game.sim.verify())})
	_expect(log.size() >= 4, "The filmed stop logged its transfers (%d)" % log.size())
	_expect(game.sim.verify().is_empty(), "Simulation consistent at the end: %s" % [game.sim.verify()])


## Starts a new game paused in the very frame of the New Game click (see _p2_lift). Returns the
## clock at that moment, or -1 when the menu has no New Game button.
func _new_game_paused() -> int:
	var b: Button = game.modal_host.find_child("NewGameButton", true, false)
	_expect(b != null, "Main menu has a New Game button")
	if b == null:
		return -1
	_press_button(b)
	game.set_speed(SimClock.Speed.PAUSED)
	var start_clock := game.state.clock.seconds
	await _frames(5)
	_expect(game.mode == GameController.Mode.PLAYING, "New Game starts play")
	return start_clock


## Builds one room by mouse with the camera centred on it first (so no HUD panel is in the way).
func _mouse_build_framed(type_id: String, bay: int, floor_index: int, zoom: float) -> bool:
	var t := game.rules.get_type(type_id)
	_frame_world(bay + t.width_bays / 2.0, floor_index + 0.5, zoom)
	await _frames(1)
	return await _mouse_build(type_id, bay, floor_index)


## Drags a lift shaft by mouse from `bottom` (default the ground floor) to `top` at `bay` (its
## left bay).
func _mouse_lift(bay: int, top: int, bottom: int = 0) -> RoomInstance:
	_press_button(game.hud.tool_buttons["lift"])
	await _frames(2)
	_hw_mouse(_cell_screen(bay + 1.5, bottom))
	_hw_mouse(_cell_screen(bay + 1.5, bottom), true)
	await _frames(3)
	_hw_mouse(_cell_screen(bay + 1.5, top))
	await _frames(8)
	_hw_mouse(_cell_screen(bay + 1.5, top), false)
	await _frames(5)
	_key(KEY_ESCAPE)
	await _frames(2)
	return game.state.room_at(bay, 1)


## P2 evidence, rush hour (run with --write-movie for a clip): an office tower of 10 storeys, six
## offices a floor, two lift shafts, built by mouse from an empty plot; starting capital for the
## build comes from --qa-capital (default 7,000,000), the rules are otherwise unchanged and
## nothing is staged. Tenants move in by themselves on day 1. On day 2 the normal 07:30-09:00
## arrivals overload the lifts; the run looks ahead (on a copy) for the first car to leave the
## ground floor with all 16 aboard, films both shafts at 1x around it (from 150 s before), logs
## every door crossing and the cars' state each 5 s, and takes stills of the full car (plain and
## overlay) and zoomed out. Writes p2-rush.json.
const RUSH_SHAFTS: Array[int] = [18, 39]
const RUSH_LOBBIES: Array[int] = [0, 6, 12, 21, 27, 33, 42, 48, 54]
const RUSH_OFFICES: Array[int] = [0, 8, 21, 29, 42, 50]
const RUSH_TOP := 10

func _p2_rush() -> void:
	game.rules.starting_balance = mini(capital if capital > 0 else 7_000_000, GameRules.MAX_MONEY)
	var start_clock := await _new_game_paused()
	if start_clock < 0:
		return
	var planned := 0
	var built := 0
	for b: int in RUSH_LOBBIES:
		planned += 1
		if await _mouse_build_framed("lobby", b, 0, 0.6):
			built += 1
		else:
			_failures.append("Mouse build failed: lobby at bay %d" % b)
	_frame_world(30, 5.0, 0.45)
	await _frames(3)
	var lifts: Array[RoomInstance] = []
	for b: int in RUSH_SHAFTS:
		var l := await _mouse_lift(b, RUSH_TOP)
		_expect(l != null and l.type_id == "lift" and l.floor_index == 0 and l.height == RUSH_TOP + 1,
				"Mouse drag built the lift at bay %d over G-%d" % [b, RUSH_TOP])
		if l != null:
			lifts.append(l)
	for f in range(1, RUSH_TOP + 1):
		for b: int in RUSH_OFFICES:
			planned += 1
			if await _mouse_build_framed("office", b, f, 0.6):
				built += 1
			else:
				_failures.append("Mouse build failed: office at bay %d floor %d" % [b, f])
	_key(KEY_ESCAPE)
	game.close_all_modals()
	game.hud.toasts.clear()
	_expect(built == planned, "Every room built by mouse (%d of %d)" % [built, planned])
	var build_clock := game.state.clock.seconds
	_expect(build_clock == start_clock, "No game time passed while building (%d -> %d)" % [start_clock, build_clock])
	var build_hash := SaveCodec.encode(game.state, 1, game.sim).sha256_text()
	if lifts.size() != RUSH_SHAFTS.size():
		return
	# Day 1: tenants move in by themselves. Day 2: the ordinary morning rush.
	game.run_ticks(maxi(game.sim.day_start(2) + 7 * 3600 + 1200 - game.state.clock.seconds, 0))
	var lets := game.sim.units_let()
	var copy := SaveCodec.decode(SaveCodec.encode(game.state, 1, game.sim), game.rules)
	var full_at := -1
	var full_car := -1
	if copy.ok:
		for i in 3 * 3600:
			copy.sim.tick()
			for id: int in copy.sim.cars:
				var c: LiftCar = copy.sim.cars[id]
				if c.door == LiftCar.Door.CLOSING and c.timer == LiftCar.DOOR_TICKS and c.floor_index() == 0 and c.passengers.size() == c.capacity:
					full_at = copy.sim.now()
					full_car = id
					break
			if full_at > 0:
				break
	_expect(full_at > 0, "A car left the ground floor with all 16 aboard in the natural rush (units let: %d)" % lets)
	if full_at < 0:
		return
	var film_from := full_at - 150
	game.run_ticks(film_from - game.state.clock.seconds)
	_expect(game.save_to_slot(3), "Saved before the full car")
	game.hud.toasts.clear()
	var log: Array[String] = []
	var cars_log: Array[String] = []
	var both_busy := [0]
	var on_transfer := func(pid: int, car_id: int, fl: int, boarded: bool, t: int) -> void:
		var p: Person = game.sim.people.get(pid)
		var c: LiftCar = game.sim.cars[car_id]
		var dest := p.current_leg().to_floor if p != null and p.current_leg() != null else -99
		log.append(JSON.stringify({"tick": t, "clock": "%02d:%02d:%02d" % [(t / 3600) % 24, (t / 60) % 60, t % 60],
			"person": pid, "car": car_id, "floor": fl, "event": "on" if boarded else "off", "dest_after": dest,
			"aboard_after": c.passengers.size(), "capacity": c.capacity, "waiting_here_after": c.waiting.get(fl, []).size()}))
	# Sampled once per drawn frame (with --write-movie at 1x that is every tick).
	var sample := func() -> void:
		var t := game.state.clock.seconds
		var busy := 0
		for id: int in game.sim.cars:
			if not game.sim.cars[id].passengers.is_empty():
				busy += 1
		if busy >= 2:
			both_busy[0] += 1
		if t % 5 == 0:
			var row := {"tick": t}
			for id: int in game.sim.cars:
				var c: LiftCar = game.sim.cars[id]
				row[str(id)] = {"floor": snappedf(c.bottom + float(c.pos) / c.steps_per_floor, 0.01), "door": LiftCar.Door.keys()[c.door], "aboard": c.passengers.size(),
					"waiting": c.waiting_count()}
			cars_log.append(JSON.stringify(row))
	game.sim.transferred.connect(on_transfer)
	_frame_world(29.5, 1.9, 0.95)
	_move(Vector2(5, 5))
	var clip_start_frame := Engine.get_frames_drawn()
	var clip_start_tick := game.state.clock.seconds
	game.set_speed(SimClock.Speed.NORMAL)
	var last := -1
	var frames_left := int((seconds if seconds > 0.0 else 25.0) * 30)
	while frames_left > 0 or game.state.clock.seconds < full_at + 200:
		await _frames(1)
		frames_left -= 1
		if game.state.clock.seconds != last:
			last = game.state.clock.seconds
			sample.call()
	game.set_speed(SimClock.Speed.PAUSED)
	var clip_end_frame := Engine.get_frames_drawn()
	var clip_end_tick := game.state.clock.seconds
	game.sim.transferred.disconnect(on_transfer)
	# Stills of the same moment: reload, step to one tick before the doors start closing.
	_expect(game.load_from_slot(3), "Reloaded the save made before the full car")
	game.close_all_modals()
	game.hud.toasts.clear()
	game.run_ticks(full_at - 1 - game.state.clock.seconds)
	var car: LiftCar = game.sim.cars[full_car]
	_expect(car.passengers.size() == car.capacity, "The car is full in the reloaded game too (%d)" % car.passengers.size())
	var car_room := game.state.get_room(full_car)
	var car_bay := car_room.bay + 1.5 if car_room != null else 30.0
	game.view.sim_layer.alpha = 0.0
	_frame_world(car_bay, 0.55, 2.3)
	_move(Vector2(5, 5))
	await _frames(5)
	var drawn_in_car := game.view.sim_layer.drawn_riders
	await _shot("p2-rush-full-car")
	game.view.sim_layer.diagnostics = true
	await _frames(3)
	await _shot("p2-rush-full-car-overlay")
	game.view.sim_layer.diagnostics = false
	_frame_world(29.5, 1.9, 0.95)
	await _frames(5)
	await _shot("p2-rush-both-shafts")
	game.camera.set_zoom_level(0.01)
	game.camera.centre_on(Vector2(30 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 5.0))
	await _frames(40)
	var badge := game.view.sim_layer.badge_total
	var scale := game.view.sim_layer.screen_scale()
	var aboard_all := 0
	for id: int in game.sim.cars:
		aboard_all += game.sim.cars[id].passengers.size()
	await _shot("p2-rush-zoomed-out")
	var want := aboard_all if scale < SimLayer.DETAIL_ZOOM else 0
	_expect(badge == want, "Zoomed-out badges total %d, expected %d (screen scale %.2f)" % [badge, want, scale])
	_expect(drawn_in_car >= car.capacity, "All 16 riders drawn in the full car (%d riders drawn on screen)" % drawn_in_car)
	var boards_full := 0
	for line: String in log:
		var d: Dictionary = JSON.parse_string(line)
		if int(d["car"]) == full_car and d["event"] == "on" and int(d["floor"]) == 0 and int(d["tick"]) <= full_at:
			boards_full += 1
	_expect(both_busy[0] > 0, "Both cars carried riders at the same time during the film (%d samples)" % both_busy[0])
	_expect(game.sim.verify().is_empty(), "Simulation consistent at the end: %s" % [game.sim.verify()])
	for pair: Array in [["p2-rush-transfers", log], ["p2-rush-cars", cars_log]]:
		var f := FileAccess.open(out_dir.path_join("%s%s.jsonl" % [pair[0], _suffix()]), FileAccess.WRITE)
		if f != null:
			f.store_string("\n".join(pair[1]) + "\n")
			f.close()
	_write_json("p2-rush%s.json" % _suffix(), {"build_clock": build_clock, "build_state_sha256": build_hash,
		"built_by_mouse": built, "planned": planned, "starting_balance": game.rules.starting_balance, "units_let": lets,
		"people": game.sim.people.size(), "full_car": full_car, "full_departure_tick": full_at,
		"boarded_at_full_stop_in_film": boards_full, "samples_with_both_cars_carrying": both_busy[0],
		"clip_start_frame": clip_start_frame, "clip_end_frame": clip_end_frame, "clip_start_tick": clip_start_tick,
		"clip_end_tick": clip_end_tick, "transfers_logged": log.size(), "drawn_riders_full_car_still": drawn_in_car,
		"badge_total_zoomed_out": badge, "zoomed_out_screen_scale": scale, "verify": Array(game.sim.verify())})


## P2 review 7980106966 evidence (run with --write-movie): a mixed tower like p2-rush (a flat, a
## café and four offices a floor) with both shafts dug down to B1 and three basement cafés, all built by mouse from an empty plot, nothing
## staged. Café visitors (from 10:00) go down from the lobby while others go up, so a lobby queue
## holds both directions. The run looks ahead (on a copy) on day 2 for a ground-floor boarding
## with 2+ still waiting there each way, films that lobby at 1x from 300 s before to 300 s after
## (20 s of video), and logs every door crossing. Writes p2-queue.json.
## Next to the shafts (a basement floor is only walkable where it is built).
const QUEUE_CAFES: Array[int] = [12, 33, 42]
## Each upper floor: a flat, a café and four offices (residents coming home go up from the lobby
## while café visitors go down).
const QUEUE_FLOOR: Array[Array] = [["apartment", 0], ["cafe", 12], ["office", 21], ["office", 29], ["office", 42], ["office", 50]]
## The p2-queue tower, built from an empty plot by mouse like a player: lobbies, B1 cafés beside
## the shafts, two lifts B1-10, and on every floor a flat, a café and four offices. Returns
## {ok, built, planned, build_clock, build_hash}.
func _build_queue_tower() -> Dictionary:
	var out := {"ok": false, "built": 0, "planned": 0, "build_clock": -1, "build_hash": ""}
	game.rules.starting_balance = mini(capital if capital > 0 else 7_000_000, GameRules.MAX_MONEY)
	var start_clock := await _new_game_paused()
	if start_clock < 0:
		return out
	var planned := 0
	var built := 0
	for b: int in RUSH_LOBBIES:
		planned += 1
		if await _mouse_build_framed("lobby", b, 0, 0.6):
			built += 1
		else:
			_failures.append("Mouse build failed: lobby at bay %d" % b)
	for b: int in QUEUE_CAFES:
		planned += 1
		if await _mouse_build_framed("cafe", b, -1, 0.6):
			built += 1
		else:
			_failures.append("Mouse build failed: café at bay %d B1" % b)
	_frame_world(30, 4.5, 0.45)
	await _frames(3)
	var lifts: Array[RoomInstance] = []
	for b: int in RUSH_SHAFTS:
		var l := await _mouse_lift(b, RUSH_TOP, -1)
		_expect(l != null and l.type_id == "lift" and l.floor_index == -1 and l.height == RUSH_TOP + 2,
				"Mouse drag built the lift at bay %d over B1-%d" % [b, RUSH_TOP])
		if l != null:
			lifts.append(l)
	for f in range(1, RUSH_TOP + 1):
		for spec: Array in QUEUE_FLOOR:
			planned += 1
			if await _mouse_build_framed(spec[0], spec[1], f, 0.6):
				built += 1
			else:
				_failures.append("Mouse build failed: %s at bay %d floor %d" % [spec[0], spec[1], f])
	_key(KEY_ESCAPE)
	game.close_all_modals()
	game.hud.toasts.clear()
	_expect(built == planned, "Every room built by mouse (%d of %d)" % [built, planned])
	var build_clock := game.state.clock.seconds
	_expect(build_clock == start_clock, "No game time passed while building (%d -> %d)" % [start_clock, build_clock])
	var build_hash := SaveCodec.encode(game.state, 1, game.sim).sha256_text()
	out.merge({"built": built, "planned": planned, "build_clock": build_clock, "build_hash": build_hash}, true)
	out["ok"] = lifts.size() == RUSH_SHAFTS.size()
	return out


func _p2_queue() -> void:
	var tower := await _build_queue_tower()
	if not tower["ok"]:
		return
	var built: int = tower["built"]
	var planned: int = tower["planned"]
	var build_clock: int = tower["build_clock"]
	var build_hash: String = tower["build_hash"]
	game.run_ticks(maxi(game.sim.day_start(2) + 7 * 3600 - game.state.clock.seconds, 0))
	var copy := SaveCodec.decode(SaveCodec.encode(game.state, 1, game.sim), game.rules)
	var at := -1
	var at_car := -1
	if copy.ok:
		for i in 14 * 3600:
			copy.sim.tick()
			for id: int in copy.sim.cars:
				var c: LiftCar = copy.sim.cars[id]
				if c.floor_index() != 0 or c.step != LiftCar.TRANSFER_TICKS or not c.passengers.has(c.crossing):
					continue
				var up := 0
				var down := 0
				for pid: int in c.waiting.get(0, []):
					if copy.sim.people[pid].lift_direction() > 0:
						up += 1
					else:
						down += 1
				if up >= 2 and down >= 2:
					at = copy.sim.now()
					at_car = id
					break
			if at > 0:
				break
	_expect(at > 0, "A ground-floor boarding with 2+ waiting each way came up naturally on day 2")
	if at < 0:
		return
	game.run_ticks(at - 300 - game.state.clock.seconds)
	game.hud.toasts.clear()
	var log: Array[String] = []
	var on_transfer := func(pid: int, car_id: int, fl: int, boarded: bool, t: int) -> void:
		var p: Person = game.sim.people.get(pid)
		var c: LiftCar = game.sim.cars[car_id]
		log.append(JSON.stringify({"tick": t, "clock": "%02d:%02d:%02d" % [(t / 3600) % 24, (t / 60) % 60, t % 60],
			"person": pid, "car": car_id, "floor": fl, "event": "on" if boarded else "off",
			"direction": p.lift_direction() if p != null and p.current_leg() != null else 0,
			"aboard_after": c.passengers.size(), "waiting_here_after": c.waiting.get(fl, []).size()}))
	game.sim.transferred.connect(on_transfer)
	var car_room := game.state.get_room(at_car)
	_frame_world(car_room.bay + 1.5, 0.6, 2.0)
	_move(Vector2(5, 5))
	var clip_start_frame := Engine.get_frames_drawn()
	var clip_start_tick := game.state.clock.seconds
	game.set_speed(SimClock.Speed.NORMAL)
	while game.state.clock.seconds < at + 300:
		await _frames(1)
	game.set_speed(SimClock.Speed.PAUSED)
	var clip_end_frame := Engine.get_frames_drawn()
	var clip_end_tick := game.state.clock.seconds
	game.sim.transferred.disconnect(on_transfer)
	await _shot("p2-queue-after")
	_expect(game.sim.verify().is_empty(), "Simulation consistent at the end: %s" % [game.sim.verify()])
	var f := FileAccess.open(out_dir.path_join("p2-queue-transfers%s.jsonl" % _suffix()), FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(log) + "\n")
		f.close()
	_write_json("p2-queue%s.json" % _suffix(), {"build_clock": build_clock, "build_state_sha256": build_hash,
		"built_by_mouse": built, "planned": planned, "starting_balance": game.rules.starting_balance,
		"boarding_tick": at, "car": at_car, "clip_start_frame": clip_start_frame, "clip_end_frame": clip_end_frame,
		"clip_start_tick": clip_start_tick, "clip_end_tick": clip_end_tick, "transfers_logged": log.size(),
		"verify": Array(game.sim.verify())})


# --- P3.1 evidence ------------------------------------------------------------------------------

## P3.1 review evidence (run with --write-movie for clips): the p2-queue tower built by mouse, no
## staging, then real frames of people in their rooms: office arrivals, café lunch, flats in the
## evening and at night, and the whole tower by day and night with the "N inside" badges. Every
## capture carries a "provisional artwork" label. Counts for each capture go to p3-rooms.json.
func _p3_rooms() -> void:
	var tower := await _build_queue_tower()
	if not tower["ok"]:
		return
	var label := _provisional_label()
	var sim := game.sim
	var shots: Array = []
	var clips: Array = []
	var floor_ := 3
	# Office arrivals (close-up, clip), café lunch (close-up, clip), whole tower, flats, night.
	game.run_ticks(sim.day_start(2) + 8 * 3600 - game.state.clock.seconds)
	_frame_world(33.0, floor_ + 0.5, 1.7)
	shots.append(await _p3_shot("p3-office-0800", floor_, [29, 42]))
	clips.append(await _p3_clip("office arrivals 08:00-08:20", 20 * 60))
	shots.append(await _p3_shot("p3-office-0820", floor_, [29, 42]))
	game.run_ticks(sim.day_start(2) + 12 * 3600 + 10 * 60 - game.state.clock.seconds)
	_frame_world(15.5, floor_ + 0.5, 2.2)
	shots.append(await _p3_shot("p3-cafe-1210", floor_, [12]))
	clips.append(await _p3_clip("cafe lunch 12:10-12:25", 15 * 60))
	shots.append(await _p3_shot("p3-cafe-1225", floor_, [12]))
	_frame_world(30.0, 4.6, 0.25)
	shots.append(await _p3_shot("p3-tower-day-far", -99, []))
	_frame_world(30.0, 4.6, 0.6)
	shots.append(await _p3_shot("p3-tower-day-mid", -99, []))
	game.run_ticks(sim.day_start(2) + 18 * 3600 + 30 * 60 - game.state.clock.seconds)
	_frame_world(9.0, floor_ + 0.5, 1.6)
	shots.append(await _p3_shot("p3-flat-1830", floor_, [0]))
	clips.append(await _p3_clip("flats and cafe 18:30-18:45", 15 * 60))
	game.run_ticks(sim.day_start(2) + 23 * 3600 - game.state.clock.seconds)
	_frame_world(9.0, floor_ + 0.5, 1.6)
	shots.append(await _p3_shot("p3-flat-night-2300", floor_, [0]))
	_frame_world(30.0, 4.6, 0.25)
	shots.append(await _p3_shot("p3-tower-night-far", -99, []))
	label.queue_free()
	_expect(sim.verify().is_empty(), "Simulation consistent at the end: %s" % [sim.verify()])
	_write_json("p3-rooms%s.json" % _suffix(), {"build_state_sha256": tower["build_hash"],
		"built_by_mouse": tower["built"], "planned": tower["planned"], "shots": shots, "clips": clips,
		"note": "Provisional artwork. The game has no day/night lighting yet (P3 proposal G7, a later slice): day and night captures differ only in who is where.",
		"verify": Array(sim.verify())})


func _provisional_label(caption: String = "P3.1 review capture") -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = 100
	var l := Label.new()
	l.text = "PROVISIONAL ARTWORK · %s · Created By Shane BlackbuRn" % caption
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	l.add_theme_constant_override("outline_size", 6)
	l.position = Vector2(16, 56)
	layer.add_child(l)
	add_child(layer)
	_place_label(layer)
	return layer


## Keeps the capture label inside the tower area's top-left corner (wrapped to its width),
## clear of the docked UI, after any resize, UI-scale or fullscreen change.
func _place_label(layer: CanvasLayer) -> void:
	if not game.hud.is_visible_in_tree() or layer.get_child_count() == 0:
		return
	var l := layer.get_child(0) as Label
	var area := game.hud.world_rect()
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(area.size.x - 24.0, 0)
	l.size = Vector2(area.size.x - 24.0, 0)
	l.reset_size()
	l.add_theme_font_size_override("font_size", 15)
	l.position = area.position + Vector2(12.0, 8.0)


## A still, with who is inside the named rooms (by bay on `floor_`) and what the layer drew.
func _p3_shot(file_name: String, floor_: int, bays: Array) -> Dictionary:
	game.hud.toasts.clear()
	_move(Vector2(5, 5))
	await _shot(file_name)
	var sim := game.sim
	var layer := game.view.sim_layer
	var rooms: Array = []
	for b: int in bays:
		var r := game.state.room_at(b, floor_)
		if r != null:
			rooms.append({"room": r.id, "type": r.type_id, "bay": b, "floor": floor_,
				"inside_now": sim.inside_count(r.id), "inspector": RoomStatus.describe(sim, r)})
	var t := game.state.clock.seconds
	return {"file": "%s%s.png" % [file_name, _suffix()], "tick": t,
		"clock": "day %d %02d:%02d" % [t / 86400 + 1, (t / 3600) % 24, (t / 60) % 60],
		"screen_scale": layer.screen_scale(), "drawn_in_rooms": layer.drawn_in_rooms,
		"inside_badge_total": layer.inside_badge_total, "drawn_people": layer.drawn_people, "rooms": rooms}


## Plays the game at 1x (one tick a frame when recording at 30 fps) for `ticks`.
func _p3_clip(what: String, ticks: int) -> Dictionary:
	game.hud.toasts.clear()
	_move(Vector2(5, 5))
	var start_frame := Engine.get_frames_drawn()
	var start_tick := game.state.clock.seconds
	game.set_speed(SimClock.Speed.NORMAL)
	while game.state.clock.seconds < start_tick + ticks:
		await _frames(1)
	game.set_speed(SimClock.Speed.PAUSED)
	return {"what": what, "start_frame": start_frame, "end_frame": Engine.get_frames_drawn(),
		"start_tick": start_tick, "end_tick": game.state.clock.seconds}


# --- U1: docked strip and inspector column, pan gestures (real input through Input) --------

## Mouse event in window pixels from a canvas position, through the engine's input pipeline.
func _u1_mouse(pos: Vector2, prev: Vector2, button: MouseButton, pressed: Variant, mask: int) -> void:
	var xf := get_viewport().get_final_transform()
	var e: InputEventMouse
	if pressed == null:
		var m := InputEventMouseMotion.new()
		m.relative = xf.basis_xform(pos - prev)
		m.button_mask = mask
		e = m
	else:
		var b := InputEventMouseButton.new()
		b.button_index = button
		b.pressed = pressed
		b.button_mask = mask
		b.factor = 1.0
		e = b
	e.position = xf * pos
	e.global_position = e.position
	# Warping the X pointer emits its own motion event; mid-drag that would move the view twice.
	if mask == 0:
		get_viewport().warp_mouse(pos)
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _u1_key(code: Key, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = pressed
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## A left drag of `delta` (canvas pixels) over `frames` frames; returns how far the grabbed
## world point ended from the pointer (world pixels).
func _u1_drag(from: Vector2, delta: Vector2, frames: int = 18) -> float:
	var grabbed := game.camera.screen_to_world(from)
	_u1_mouse(from, from, MOUSE_BUTTON_LEFT, null, 0)
	_u1_mouse(from, from, MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
	await _frames(1)
	var at := from
	for i in frames:
		var next := from + delta * float(i + 1) / float(frames)
		_u1_mouse(next, at, MOUSE_BUTTON_LEFT, null, MOUSE_BUTTON_MASK_LEFT)
		at = next
		await _frames(1)
	_u1_mouse(at, at, MOUSE_BUTTON_LEFT, false, 0)
	await _frames(2)
	return game.camera.screen_to_world(at).distance_to(grabbed)


## True when the clamped area (plot plus camera margin) fits inside the tower area along the
## axis of `d`, so the camera keeps it centred on that axis.
func _u1_plot_fits(d: Vector2) -> bool:
	var area := game.camera.bounds.grow_individual(CameraController.MARGIN.x, CameraController.MARGIN.y, CameraController.MARGIN.x, 300.0)
	var view := game.hud.world_rect().size / game.camera.zoom.x
	return area.size.x <= view.x if absf(d.x) > absf(d.y) else area.size.y <= view.y


func _u1_rects() -> Dictionary:
	var out := {}
	for pair: Array in [["window_px", Rect2(Vector2.ZERO, Vector2(get_window().size))],
			["viewport", get_viewport().get_visible_rect()], ["tower_area", game.hud.world_rect()],
			["top_bar", game.hud.top_bar.get_global_rect()], ["inspector_column", game.hud.right_column.get_global_rect()],
			["construction_strip", game.hud.bottom_strip.get_global_rect()]]:
		var r: Rect2 = pair[1]
		out[pair[0]] = [snappedf(r.position.x, 0.1), snappedf(r.position.y, 0.1), snappedf(r.size.x, 0.1), snappedf(r.size.y, 0.1)]
	out["compact_tools"] = game.hud.compact_tools
	return out


func _u1_check_area(label: String) -> void:
	var area := game.hud.world_rect()
	for c: Control in [game.hud.top_bar, game.hud.right_column, game.hud.bottom_strip]:
		var i := c.get_global_rect().intersection(area)
		_expect(i.size.x < 0.5 or i.size.y < 0.5, "[%s] %s covers the tower area" % [label, c.name])
	_expect(game.camera.view_rect.is_equal_approx(area), "[%s] camera uses the tower area" % label)
	_layout_check(label)


func _u1_ui() -> void:
	var tower := await _build_queue_tower()
	if not tower["ok"]:
		return
	var label := _provisional_label("U1 review capture · software renderer (llvmpipe), not a GPU measurement")
	var sim := game.sim
	var steps: Array = []
	var shots: Array = []
	game.set_tool(Hud.TOOL_SELECT)
	# Same clock and framing as the P3.1 "tower day mid" capture, for a like-for-like comparison.
	game.run_ticks(sim.day_start(2) + 12 * 3600 + 25 * 60 - game.state.clock.seconds)
	var clock_before := game.state.clock.seconds
	var state_before := SaveCodec.encode(game.state, 1, game.sim).sha256_text()
	_frame_world(30.0, 4.6, 0.6)
	game.hud.toasts.clear()
	_move(Vector2(5, 5))
	await _shot("u1-tower-day-mid")
	shots.append("u1-tower-day-mid")
	_u1_check_area("u1-windowed")
	steps.append({"step": "windowed layout", "rects": _u1_rects()})
	var gestures_start_frame := Engine.get_frames_drawn()
	# Select: left drag in all four directions at three zooms; the grabbed point follows the pointer.
	for z: float in [0.45, 1.0, 2.0]:
		game.camera.set_zoom_level(z)
		game.camera.zoom = Vector2.ONE * z
		# From the middle of the plot, with drags short enough (in world terms) never to reach the
		# clamp: this measures the gesture, not the plot edge (the edges are checked below).
		game.camera.centre_on(Vector2(game.rules.plot_width * WorldGrid.BAY_W * 0.5, -6.0 * WorldGrid.FLOOR_H))
		await _frames(2)
		var k := minf(1.0, z)
		for d: Vector2 in [Vector2(160, 0) * k, Vector2(-160, 0) * k, Vector2(0, 110) * k, Vector2(0, -110) * k]:
			var start := game.hud.world_rect().get_center()
			# When the whole plot (with its margin) fits the tower area on this axis, the camera
			# centres it and there is nothing to pan to: the drag must then leave the view alone.
			var fits := _u1_plot_fits(d)
			var cam_before := game.camera.position
			var err: float = await _u1_drag(start, d)
			if fits:
				_expect(game.camera.position.is_equal_approx(cam_before), "Select drag %s at zoom %.2f: plot fits, view stays centred" % [d, z])
			else:
				_expect(err < 1.0, "Select drag %s at zoom %.2f: grabbed point %.2f px from the pointer" % [d, z, err])
			_expect(game.selected_room_id == -1, "Select drag %s at zoom %.2f did not inspect" % [d, z])
			steps.append({"step": "select left drag", "zoom": z, "delta": [d.x, d.y], "plot_fits_axis_locked": fits,
					"grab_error_world_px": snappedf(err, 0.01)})
		await _shot("u1-after-drags-zoom-%.2f" % z)
		shots.append("u1-after-drags-zoom-%.2f" % z)
	# A still click inspects (office on floor 3).
	_frame_world(33.0, 3.5, 1.2)
	await _frames(2)
	var office_at := _cell_screen(33, 3)
	_u1_mouse(office_at, office_at, MOUSE_BUTTON_LEFT, null, 0)
	_u1_mouse(office_at, office_at, MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
	_u1_mouse(office_at + Vector2(2, 1), office_at, MOUSE_BUTTON_LEFT, null, MOUSE_BUTTON_MASK_LEFT)
	_u1_mouse(office_at + Vector2(2, 1), office_at, MOUSE_BUTTON_LEFT, false, 0)
	await _frames(3)
	var picked := game.state.get_room(game.selected_room_id)
	_expect(picked != null, "A still click (2 px jitter) inspects the office")
	steps.append({"step": "still click inspects", "room": picked.type_id if picked != null else ""})
	_move(office_at + Vector2(0, 60))
	await _shot("u1-inspector-docked")
	shots.append("u1-inspector-docked")
	# Build and demolish tools: Space + left drag pans and changes nothing; Space does not pause.
	for tool: String in ["lobby", "office", "lift", Hud.TOOL_DEMOLISH]:
		game.set_tool(tool)
		await _frames(2)
		var speed := game.speed
		var h := SaveCodec.encode(game.state, 1, game.sim).sha256_text()
		_u1_key(KEY_SPACE, true)
		await _frames(1)
		var err: float = await _u1_drag(_cell_screen(33, 3), Vector2(-120, -70))
		_u1_key(KEY_SPACE, false)
		await _frames(2)
		var same := SaveCodec.encode(game.state, 1, game.sim).sha256_text() == h
		_expect(same, "Space+drag with %s changed nothing" % tool)
		_expect(err < 1.0, "Space+drag with %s panned (%.2f px)" % [tool, err])
		_expect(game.speed == speed, "Space used to pan with %s did not toggle pause" % tool)
		steps.append({"step": "space + left drag", "tool": tool, "state_unchanged": same, "grab_error_world_px": snappedf(err, 0.01), "speed_unchanged": game.speed == speed})
		_frame_world(33.0, 3.5, 1.2)
	game.set_tool(Hud.TOOL_SELECT)
	# Wheel zoom anchored at the cursor, next to the inspector column and above the strip.
	var area := game.hud.world_rect()
	game.camera.centre_on(Vector2(30 * WorldGrid.BAY_W, -6.0 * WorldGrid.FLOOR_H))
	await _frames(2)
	for cursor: Vector2 in [Vector2(area.end.x - 40, area.get_center().y), Vector2(area.get_center().x, area.end.y - 40)]:
		for up: bool in [true, false]:
			var anchor := game.camera.screen_to_world(cursor)
			_u1_mouse(cursor, cursor, MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN, true, 0)
			_u1_mouse(cursor, cursor, MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN, false, 0)
			await _frames(40)
			var drift := game.camera.screen_to_world(cursor).distance_to(anchor)
			_expect(drift < 1.0, "Wheel %s at %s stays anchored (%.2f px)" % ["in" if up else "out", cursor, drift])
			steps.append({"step": "wheel zoom at cursor", "in": up, "cursor": [cursor.x, cursor.y], "drift_world_px": snappedf(drift, 0.01)})
	# Wheel over docked UI does not zoom the world.
	var z0 := game.camera.target_zoom()
	for p: Vector2 in [game.hud.right_column.get_global_rect().get_center(), game.hud.bottom_strip.get_global_rect().get_center()]:
		_u1_mouse(p, p, MOUSE_BUTTON_WHEEL_UP, true, 0)
		_u1_mouse(p, p, MOUSE_BUTTON_WHEEL_UP, false, 0)
	await _frames(2)
	_expect(is_equal_approx(game.camera.target_zoom(), z0), "Wheel over docked UI leaves the zoom alone")
	# Drag to the deepest basement and to the right edge: both stop inside the tower area.
	var plot := WorldGrid.plot_rect(game.rules.plot_width, game.rules.floor_count, game.rules.basement_floors)
	game.camera.set_zoom_level(1.0)
	game.camera.zoom = Vector2.ONE
	game.camera.centre_on(Vector2(30 * WorldGrid.BAY_W, -2.0 * WorldGrid.FLOOR_H))
	for i in 6:
		await _u1_drag(game.hud.world_rect().get_center(), Vector2(0, -150), 8)
	var bottom_y := game.camera.world_to_screen(Vector2(0, plot.end.y)).y
	_expect(bottom_y <= game.hud.world_rect().end.y + 0.5, "Deepest basement edge (y %.1f) above the strip (%.1f)" % [bottom_y, game.hud.world_rect().end.y])
	steps.append({"step": "drag to deepest basement", "basement_edge_screen_y": snappedf(bottom_y, 0.1), "tower_area_bottom": snappedf(game.hud.world_rect().end.y, 0.1)})
	_move(Vector2(5, 5))
	await _shot("u1-deepest-basement")
	shots.append("u1-deepest-basement")
	for i in 8:
		await _u1_drag(game.hud.world_rect().get_center(), Vector2(-200, 0), 8)
	var right_x := game.camera.world_to_screen(Vector2(plot.end.x, 0)).x
	_expect(right_x <= game.hud.world_rect().end.x + 0.5, "Right plot edge (x %.1f) left of the inspector (%.1f)" % [right_x, game.hud.world_rect().end.x])
	steps.append({"step": "drag to right edge", "plot_right_screen_x": snappedf(right_x, 0.1), "tower_area_right": snappedf(game.hud.world_rect().end.x, 0.1)})
	await _shot("u1-right-edge")
	shots.append("u1-right-edge")
	# UI scales and fullscreen.
	_frame_world(30.0, 4.6, 0.6)
	for sc: float in SettingsStore.UI_SCALES:
		game.settings.ui_scale = sc
		game._apply_settings()
		await _frames(8)
		_place_label(label)
		await _frames(2)
		_u1_check_area("u1-scale-%.1f" % sc)
		steps.append({"step": "ui scale", "scale": sc, "rects": _u1_rects()})
		await _shot("u1-scale-%.1f" % sc)
		shots.append("u1-scale-%.1f" % sc)
	game.settings.ui_scale = 1.0
	game._apply_settings()
	await _frames(8)
	game._apply_settings()
	await _frames(8)
	game.toggle_fullscreen()
	await _frames(25)
	_place_label(label)
	_u1_check_area("u1-fullscreen")
	steps.append({"step": "fullscreen", "window_mode": DisplayServer.window_get_mode(), "rects": _u1_rects()})
	await _u1_drag(game.hud.world_rect().get_center(), Vector2(-140, 60))
	await _shot("u1-fullscreen")
	shots.append("u1-fullscreen")
	game.toggle_fullscreen()
	await _frames(25)
	_u1_check_area("u1-windowed-again")
	# Gestures never ran the clock or changed the tower (only the selection and the view moved).
	_expect(game.state.clock.seconds == clock_before, "No game time passed during the gestures")
	var state_after := SaveCodec.encode(game.state, 1, game.sim).sha256_text()
	_expect(state_after == state_before, "Tower and simulation unchanged by the gestures")
	label.queue_free()
	_expect(sim.verify().is_empty(), "Simulation consistent at the end: %s" % [sim.verify()])
	_write_json("u1-ui%s.json" % _suffix(), {"build_state_sha256": tower["build_hash"], "built_by_mouse": tower["built"],
		"state_before_gestures": state_before, "state_after_gestures": state_after, "steps": steps,
		"gestures_frames": [gestures_start_frame, Engine.get_frames_drawn()],
		"shots": shots.map(func(n: String) -> String: return "%s%s.png" % [n, _suffix()]),
		"note": "Real input through Input.parse_input_event. Software renderer under Xvfb: not a GPU or physical-display measurement."})


## James's U1 review case through real input: wheel up, then immediately pan while the zoom is
## still easing, with each pan kind. Measures, after the zoom settles, how far the point grabbed
## at the press ended from the pointer (0 = the pan was kept), and how far the view is from where
## it would be if the pan had been erased. Writes u1-zoom-pan.json.
func _u1_zoom_pan() -> void:
	game.rules.starting_balance = 7_000_000
	if await _new_game_paused() < 0:
		return
	var label := _provisional_label("U1 review: pan during wheel zoom · software renderer, not a GPU measurement")
	for b: int in [24, 30, 36, 42, 48]:
		game.build_at("lobby", b, 0)
	game.build_at("cafe", 30, -1)
	var results: Array = []
	for kind: String in ["select drag", "space drag (office tool)", "middle drag", "right drag (lobby tool)"]:
		game.set_tool(Hud.TOOL_SELECT if kind == "select drag" or kind == "middle drag" else ("office" if kind.begins_with("space") else "lobby"))
		game.camera.set_zoom_level(1.0)
		game.camera.zoom = Vector2.ONE
		game.camera.centre_on(Vector2(39 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 1.5))
		await _frames(20)
		var c := game.hud.world_rect().get_center()
		var before := SaveCodec.encode(game.state, 1, game.sim).sha256_text()
		_u1_mouse(c, c, MOUSE_BUTTON_LEFT, null, 0)
		await _frames(2)
		_u1_mouse(c, c, MOUSE_BUTTON_WHEEL_UP, true, 0)
		_u1_mouse(c, c, MOUSE_BUTTON_WHEEL_UP, false, 0)
		await _frames(2)
		var zoom_at_press := game.camera.zoom.x
		var grabbed := game.camera.screen_to_world(c)
		var button := MOUSE_BUTTON_LEFT
		var mask := MOUSE_BUTTON_MASK_LEFT
		if kind == "middle drag":
			button = MOUSE_BUTTON_MIDDLE
			mask = MOUSE_BUTTON_MASK_MIDDLE
		elif kind.begins_with("right"):
			button = MOUSE_BUTTON_RIGHT
			mask = MOUSE_BUTTON_MASK_RIGHT
		if kind.begins_with("space"):
			_u1_key(KEY_SPACE, true)
		var d := Vector2(100, 80)
		_u1_mouse(c, c, button, true, mask)
		var at := c
		for i in 12:
			var next := c + d * float(i + 1) / 12.0
			_u1_mouse(next, at, button, null, mask)
			at = next
			await _frames(1)
		_u1_mouse(at, at, button, false, 0)
		if kind.begins_with("space"):
			_u1_key(KEY_SPACE, false)
		await _frames(60)
		var grab_err := game.camera.screen_to_world(at).distance_to(grabbed)
		# Where the view would be if the pan had been erased: the wheel anchor kept at c.
		var erased_err := game.camera.screen_to_world(c).distance_to(grabbed)
		var unchanged := SaveCodec.encode(game.state, 1, game.sim).sha256_text() == before
		_expect(grab_err < 1.0, "%s during zoom: grabbed point %.2f px from the pointer after the zoom settled" % [kind, grab_err])
		_expect(absf(game.camera.zoom.x - 1.15) < 0.001, "%s: zoom settled at 1.15 (%.4f)" % [kind, game.camera.zoom.x])
		_expect(unchanged, "%s: nothing built or changed" % kind)
		results.append({"gesture": kind, "zoom_at_press": snappedf(zoom_at_press, 0.0001), "zoom_final": snappedf(game.camera.zoom.x, 0.0001),
				"grabbed_point_error_world_px": snappedf(grab_err, 0.01), "distance_from_erased_view_world_px": snappedf(erased_err, 0.01),
				"state_unchanged": unchanged})
		await _shot("u1-zoom-pan-%s" % kind.get_slice(" ", 0))
	label.queue_free()
	_write_json("u1-zoom-pan%s.json" % _suffix(), {"results": results,
		"note": "grabbed_point_error 0 = the pan was kept; distance_from_erased_view 0 = the whole pan was undone. Real input via Input.parse_input_event."})


# --- U2: lift-shaft end handles through real input ----------------------------------------------

## Holds a handle drag of the lift's `end` towards the middle of `floor_index` (real pointer
## events, a few frames per floor). Returns the pointer position; the button is still down.
func _u2_hold_drag(lift_id: int, end: int, floor_index: int) -> Vector2:
	var from := game.shaft_handles.handle_screen_rect(end).get_center()
	var to := Vector2(from.x, game.camera.world_to_screen(Vector2(0, -(floor_index + 0.5) * WorldGrid.FLOOR_H)).y)
	_u1_mouse(from, from, MOUSE_BUTTON_LEFT, null, 0)
	await _frames(6)
	_expect(game.shaft_handles.room_id == lift_id, "handles shown for lift %d before the press" % lift_id)
	_u1_mouse(from, from, MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
	await _frames(2)
	var at := from
	var steps := 24
	for i in steps:
		var next := from.lerp(to, float(i + 1) / float(steps))
		_u1_mouse(next, at, MOUSE_BUTTON_LEFT, null, MOUSE_BUTTON_MASK_LEFT)
		at = next
		await _frames(1)
	await _frames(8)
	return at


func _u2_release(at: Vector2) -> void:
	_u1_mouse(at, at, MOUSE_BUTTON_LEFT, false, 0)
	await _frames(10)


func _u2_plan_dict(plan: ShaftResizePlan) -> Dictionary:
	if plan == null:
		return {}
	return {"requested_floor": plan.requested_floor, "span": [plan.bottom, plan.top()], "changed": plan.changed,
		"money_delta": plan.money_delta, "blocked_floor": plan.blocked_floor if plan.partial() else null,
		"reason": plan.reason, "blocker_id": plan.blocker_id, "added": plan.added_floors(), "removed": plan.removed_floors()}


func _u2_car(lift_id: int) -> Dictionary:
	var car: LiftCar = game.sim.cars.get(lift_id)
	if car == null:
		return {}
	return {"instance": car.get_instance_id(), "passengers": car.passengers.duplicate(), "crossing": car.crossing,
		"step": car.step, "door": car.door, "floor": snappedf(car.floor_position(), 0.0001), "span": [car.bottom, car.top]}


## U2 evidence: the demo people tower (lift at bays 28-30, floors G-6). Drags the lift's handles
## through real input: a free extension, a blocked one (office over the shaft), a partial one (not
## enough money), into the basement, a shortening, and one while people ride and a transfer is in
## progress. Each step records the preview while the button is held, then the result; undo is
## checked to restore the exact state. Writes u2-handles.json and stills.
func _u2_handles() -> void:
	game.rules.starting_balance = 7_000_000
	if await _new_game_paused() < 0:
		return
	var label := _provisional_label("U2 review: lift-shaft end handles · software renderer, not a GPU measurement")
	_expect(DemoTowers.people_tower(game.build_at) == "", "demo tower builds")
	game.close_all_modals()
	game.history.clear()
	var lift := game.state.room_at(28, 0)
	var area := game.hud.world_rect()
	var z := clampf(area.size.y / (WorldGrid.FLOOR_H * 13.0), 0.3, 1.0)
	game.camera.set_zoom_level(z)
	game.camera.zoom = Vector2.ONE * z
	game.camera.centre_on(Vector2(29.5 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 4.0))
	game.set_tool(Hud.TOOL_SELECT)
	await _frames(10)
	_place_label(label)
	var steps: Array = []
	var hash_of := func() -> String: return SaveCodec.encode(game.state, 1, game.sim).sha256_text()
	# Hover shows the handles; click the shaft to select it.
	var mid := game.camera.world_to_screen(Vector2(29.5 * WorldGrid.BAY_W, -3.5 * WorldGrid.FLOOR_H))
	_u1_mouse(mid, mid, MOUSE_BUTTON_LEFT, null, 0)
	await _frames(6)
	_expect(game.shaft_handles.room_id == lift.id, "hovering the lift shows its handles")
	await _shot("u2-hover-handles")
	_u1_mouse(mid, mid, MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
	_u1_mouse(mid, mid, MOUSE_BUTTON_LEFT, false, 0)
	await _frames(6)
	_expect(game.selected_room_id == lift.id, "clicking the lift selects it")
	await _shot("u2-selected")
	# James 8026574033: a click on either grip's outer grab margin, no motion, changes nothing.
	var clicks: Array = []
	game.camera.centre_on(Vector2(29.5 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 3.5))
	await _frames(6)
	for end: int in [ShaftResizePlan.End.TOP, ShaftResizePlan.End.BOTTOM]:
		var gr := game.shaft_handles.handle_screen_rect(end)
		var gp := Vector2(roundf(gr.get_center().x), ceilf(gr.position.y - 4.0) if end == ShaftResizePlan.End.TOP else floorf(gr.end.y + 4.0 - 0.01))
		_u1_mouse(gp, gp, MOUSE_BUTTON_LEFT, null, 0)
		await _frames(4)
		var grabs := game.shaft_handles.end_at(gp) == end
		var h0: String = hash_of.call()
		_u1_mouse(gp, gp, MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
		await _frames(3)
		_u1_mouse(gp, gp, MOUSE_BUTTON_LEFT, false, 0)
		await _frames(4)
		var same: bool = hash_of.call() == h0 and not game.history.can_undo()
		_expect(grabs, "margin click end %d: the point grabs the grip" % end)
		_expect(same, "margin click end %d: no resize, no charge, no undo step" % end)
		clicks.append({"end": "top" if end == ShaftResizePlan.End.TOP else "bottom", "point": [gp.x, gp.y],
			"grip_rect": [gr.position.x, gr.position.y, gr.size.x, gr.size.y], "grabs_grip": grabs, "state_unchanged_no_undo": same})
	var cases: Array = [
		["extend-up", ShaftResizePlan.End.TOP, 8, func() -> void: pass],
		["blocked", ShaftResizePlan.End.TOP, 9, func() -> void:
			game.build_at("office", 24, 7)
			game.history.clear()],
		["partial", ShaftResizePlan.End.TOP, 10, func() -> void:
			game.state.balance = 2 * 12000 + 500],
		["extend-down", ShaftResizePlan.End.BOTTOM, -2, func() -> void: pass],
		["shorten-top", ShaftResizePlan.End.TOP, 3, func() -> void: pass],
	]
	for c: Array in cases:
		var name: String = c[0]
		# Each case starts from the plain demo tower, with the camera framing the shaft.
		while game.history.can_undo():
			game.undo()
		var blocker := game.state.room_at(24, 7)
		if blocker != null:
			game.demolish_room(blocker.id)
			game.history.clear()
		game.state.balance = maxi(game.state.balance, 7_000_000)
		(c[3] as Callable).call()
		game.hud.toasts.clear() # undo/redo between cases is QA-only; start each still clean
		var focus := -1.0 if name == "extend-down" else 6.0
		game.camera.centre_on(Vector2(29.5 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * focus))
		game.selected_room_id = lift.id
		game.set_tool(Hud.TOOL_SELECT)
		await _frames(8)
		var before: String = hash_of.call()
		var balance := game.state.balance
		var at: Vector2 = await _u2_hold_drag(lift.id, c[1], c[2])
		var plan := game.shaft_handles.plan
		var tip := game.hud.cursor_tip_text()
		var held_hash: String = hash_of.call()
		await _shot("u2-%s-preview" % name)
		await _u2_release(at)
		var room := game.state.get_room(lift.id)
		var step := {"case": name, "preview": _u2_plan_dict(plan), "tip": tip, "unchanged_while_held": held_hash == before,
			"result_span": [room.floor_index, room.top_floor()], "money_change": game.state.balance - balance,
			"toast": game.hud.toasts.latest_text(), "inspector_reasons": game.hud.lift_reason_text()}
		_expect(plan != null, "%s: a preview while the button is held" % name)
		_expect(held_hash == before, "%s: nothing changes while the handle is held" % name)
		if plan != null:
			_expect([room.floor_index, room.top_floor()] == [plan.bottom, plan.top()], "%s: release applies the previewed span" % name)
			_expect(game.state.balance - balance == (plan.money_delta if plan.changed else 0), "%s: money changes by the previewed amount" % name)
		await _shot("u2-%s-result" % name)
		if plan != null and plan.changed:
			game.undo()
			await _frames(2)
			step["undo_restores_exactly"] = hash_of.call() == before
			_expect(step["undo_restores_exactly"], "%s: one undo restores the exact state" % name)
			game.redo()
			await _frames(2)
		steps.append(step)
	# Live: people riding, a transfer in progress, the clock running at 1×.
	while game.history.can_undo():
		game.undo()
	var b2 := game.state.room_at(24, 7)
	if b2 != null:
		game.demolish_room(b2.id)
	game.history.clear()
	game.state.balance = 7_000_000
	game.sim.stage_full_occupancy()
	var car: LiftCar = game.sim.cars[lift.id]
	var found := false
	for i in 4 * 3600:
		if car.step > 0 and car.crossing > 0 and car.passengers.size() >= 1:
			found = true
			break
		game.run_ticks(1)
	_expect(found, "live: a transfer in progress with riders aboard")
	game.camera.centre_on(Vector2(29.5 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 5.0))
	game.selected_room_id = lift.id
	game.hud.toasts.clear()
	await _frames(6)
	var car_before := _u2_car(lift.id)
	var live_at: Vector2 = await _u2_hold_drag(lift.id, ShaftResizePlan.End.TOP, 8)
	await _shot("u2-live-preview")
	# Release exactly at the transfer tick recorded above (the game is paused while dragging).
	var car_mid := _u2_car(lift.id)
	await _u2_release(live_at)
	game.sim.ensure_synced()
	var car_after := _u2_car(lift.id)
	var consistent: Variant = TowerSim.from_snapshot(game.state, game.sim.snapshot())
	var kept: bool = car_after.get("instance") == car_before.get("instance") and car_after.get("passengers") == car_mid.get("passengers") \
			and car_after.get("crossing") == car_mid.get("crossing") and car_after.get("step") == car_mid.get("step")
	_expect(game.state.get_room(lift.id).top_floor() == 8, "live: extended to floor 8")
	_expect(kept, "live: same car, riders, crossing and transfer step kept")
	_expect(consistent is TowerSim, "live: simulation passes save validation after the resize")
	game.set_speed(SimClock.Speed.NORMAL)
	await _frames(150)
	game.set_speed(SimClock.Speed.PAUSED)
	await _shot("u2-live-after")
	_write_json("u2-handles%s.json" % _suffix(), {"zoom": snappedf(z, 0.001), "tower_area": [area.position.x, area.position.y, area.size.x, area.size.y],
		"margin_clicks": clicks, "steps": steps, "live": {"car_before_drag": car_before, "car_at_release": car_mid, "car_after": car_after, "kept": kept,
		"consistent": consistent is TowerSim},
		"note": "Real input via Input.parse_input_event; preview read while the button was held. Software renderer (llvmpipe/Xvfb)."})
	label.queue_free()


# --- L: connected lobbies (owner requirement 8026795012, L1–L3 approved 8028307342) ---------------
# Real input through the engine: lobby sections merge as they are built (with the build hint), a
# bridge joins two lobbies, demolition previews and refuses the whole lobby while anything stands
# on it (blockers outlined and named), succeeds as one step once they are gone, and one undo
# restores every section. Joins are probed in the rendered frame for leftover end walls.
# The new preview hooks are called dynamically so the same scenario also runs on the pre-L build
# for before/after evidence.

func _l_canvas_to_window(p: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * p


## Rendered colour at a world point (frame captured after drawing).
func _l_pixel(img: Image, world: Vector2) -> Color:
	var w := _l_canvas_to_window(game.camera.world_to_screen(world))
	return img.get_pixel(clampi(int(w.x), 0, img.get_width() - 1), clampi(int(w.y), 0, img.get_height() - 1))


func _l_hover(world: Vector2) -> Vector2:
	var p := game.camera.world_to_screen(world)
	_u1_mouse(p, p, MOUSE_BUTTON_LEFT, null, 0)
	return p


func _l_click(world: Vector2) -> void:
	var p := _l_hover(world)
	await _frames(2)
	_u1_mouse(p, p, MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
	_u1_mouse(p, p, MOUSE_BUTTON_LEFT, false, 0)
	await _frames(4)


func _l_cell(bay: float, floor_index: int) -> Vector2:
	return Vector2(bay * WorldGrid.BAY_W, -(floor_index + 0.5) * WorldGrid.FLOOR_H)


func _l_preview() -> Dictionary:
	var pv := game.view.preview
	var out := {}
	if pv.has_method("target_rect"):
		var r: Rect2 = pv.call("target_rect")
		out["target_bays"] = [roundi(r.position.x / WorldGrid.BAY_W), roundi(r.end.x / WorldGrid.BAY_W) - 1]
		out["valid"] = pv.call("target_valid")
		var blockers: Array = []
		for b: Rect2 in pv.call("blocker_rects"):
			blockers.append([roundi(b.position.x / WorldGrid.BAY_W), roundi(b.end.x / WorldGrid.BAY_W) - 1, -roundi(b.end.y / WorldGrid.FLOOR_H)])
		out["blockers"] = blockers
	out["tip"] = game.hud.cursor_tip_text()
	return out


func _l_lobbies() -> void:
	game.rules.starting_balance = 7_000_000
	if await _new_game_paused() < 0:
		return
	var label := _provisional_label("Slice L: connected lobbies · software renderer, not a GPU measurement")
	_expect(DemoTowers.people_tower(game.build_at) == "", "demo tower builds")
	game.close_all_modals()
	game.history.clear()
	var area := game.hud.world_rect()
	var z := clampf(area.size.x / (WorldGrid.BAY_W * 56.0), 0.3, 1.0)
	game.camera.set_zoom_level(z)
	game.camera.zoom = Vector2.ONE * z
	game.camera.centre_on(Vector2(37.0 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.2))
	await _frames(10)
	_place_label(label)
	var steps: Array = []
	var hash_of := func() -> String: return SaveCodec.encode(game.state, 1, game.sim).sha256_text()
	var hold := 75 if tag == "movie" else 24 # slower in the recorded clip so each step can be read
	# 1. Merge: a section at 57, a separate one at 45, then a bridge at 51.
	game.set_tool("lobby")
	for bay: int in [57, 45]:
		_l_hover(_l_cell(bay + 3.0, 0))
		await _frames(hold)
		game.hud.toasts.clear()
		await _l_click(_l_cell(bay + 3.0, 0))
		_expect(game.state.room_at(bay, 0) != null, "lobby section built at bay %d" % bay)
	await _shot("l-1-two-separate-lobbies")
	steps.append({"step": "two separate lobbies", "groups": [_l_group_bays(45), _l_group_bays(57)]})
	_l_hover(_l_cell(54.0, 0))
	await _frames(hold)
	var bridge_tip := game.hud.cursor_tip_text()
	await _shot("l-2-bridge-preview")
	steps.append({"step": "bridge preview", "tip": bridge_tip})
	_expect(bridge_tip.contains("Joins the lobbies at bays 45–50 and 57–62 into one (bays 45–62)"), "the bridge preview says it joins both lobbies: %s" % bridge_tip)
	var balance := game.state.balance
	await _l_click(_l_cell(54.0, 0))
	_expect(balance - game.state.balance == game.rules.get_type("lobby").cost, "the bridge costs one section")
	game.set_tool(Hud.TOOL_SELECT)
	_l_hover(_l_cell(30.0, 4))
	await _frames(hold)
	await _shot("l-3-merged-lobby")
	var merged := _l_group_bays(45)
	steps.append({"step": "merged", "group": merged, "bridge_cost": balance - game.state.balance})
	_expect(merged == [45, 62], "one lobby at bays 45–62: %s" % [merged])
	# Join probe: the rendered stone wall continues across each join (no dark end walls).
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var probes: Array = []
	var y := -WorldGrid.FLOOR_H + 41.0
	for jb: int in [51, 57]:
		var x := jb * WorldGrid.BAY_W
		for dx: float in [-1.0, 0.0]:
			var c := _l_pixel(img, Vector2(x + dx, y))
			probes.append({"bay_edge": jb, "dx": dx, "rgb": [snappedf(c.r, 0.001), snappedf(c.g, 0.001), snappedf(c.b, 0.001)], "luminance": snappedf(c.get_luminance(), 0.001)})
			_expect(c.get_luminance() > 0.45, "no dark end wall at the join at bay %d (luminance %.3f)" % [jb, c.get_luminance()])
	var wall := _l_pixel(img, Vector2(48 * WorldGrid.BAY_W, y))
	steps.append({"step": "join probe", "probes": probes, "reference_mid_section_luminance": snappedf(wall.get_luminance(), 0.001),
		"frame_colour_luminance": snappedf(RoomArt.FRAME.get_luminance(), 0.001)})
	# 2. Refused: the demo lobby at bays 16–27 under the offices, from both sections.
	game.set_tool(Hud.TOOL_DEMOLISH)
	for bay: float in [17.5, 25.5]:
		game.hud.toasts.clear()
		_l_hover(_l_cell(bay, 0))
		await _frames(hold)
		var pv := _l_preview()
		await _shot("l-4-refused-preview-bay%d" % int(bay))
		var h0: String = hash_of.call()
		var n0 := game.history.undo_count()
		game.hud.toasts.clear()
		await _l_click(_l_cell(bay, 0))
		var toast := game.hud.toasts.latest_text()
		await _shot("l-5-refused-click-bay%d" % int(bay))
		var same: bool = hash_of.call() == h0 and game.history.undo_count() == n0
		_expect(same, "refused demolition from bay %.1f changes nothing" % bay)
		_expect(toast.begins_with("Cannot demolish this lobby"), "player told why from bay %.1f: %s" % [bay, toast])
		_expect(pv.get("target_bays", []) == [16, 27] and not pv.get("valid", true), "whole lobby previewed as refused from bay %.1f: %s" % [bay, pv])
		steps.append({"step": "refused (demo lobby)", "from_bay": bay, "preview": pv, "toast": toast, "state_unchanged_no_undo": same})
	# 3. A blocker over only the right part of the merged lobby refuses it from the far left end.
	game.set_tool("office")
	await _l_click(_l_cell(57.0, 1))
	var office := game.state.room_at(53, 1)
	_expect(office != null, "office built over bays 53–60")
	game.set_tool(Hud.TOOL_DEMOLISH)
	game.hud.toasts.clear()
	_l_hover(_l_cell(46.0, 0))
	await _frames(hold)
	var far := _l_preview()
	await _shot("l-6-refused-from-far-section")
	var h1: String = hash_of.call()
	var undo_n := game.history.undo_count()
	await _l_click(_l_cell(46.0, 0))
	_expect(hash_of.call() == h1 and game.history.undo_count() == undo_n, "refused from the far section: nothing changes")
	_expect(far.get("blockers", []) == [[53, 60, 1]], "the office is outlined from the far section: %s" % [far])
	steps.append({"step": "refused from a section the office is not over", "preview": far, "toast": game.hud.toasts.latest_text()})
	# 4. Remove the blocker, then the whole lobby goes in one step; one undo brings it all back.
	await _l_click(_l_cell(57.0, 1))
	_expect(game.state.room_at(53, 1) == null, "office removed")
	game.hud.toasts.clear()
	_l_hover(_l_cell(46.0, 0))
	await _frames(hold)
	var ok_pv := _l_preview()
	await _shot("l-7-whole-lobby-preview")
	var before_json := JSON.stringify(SaveCodec.state_to_dict(game.state))
	balance = game.state.balance
	var undo_before := game.history.undo_count()
	await _l_click(_l_cell(46.0, 0))
	var removed := game.state.room_at(45, 0) == null and game.state.room_at(51, 0) == null and game.state.room_at(57, 0) == null
	var refund := game.state.balance - balance
	game.set_tool(Hud.TOOL_SELECT)
	_l_hover(_l_cell(30.0, 4))
	await _frames(hold)
	await _shot("l-8-whole-lobby-removed")
	_expect(removed, "every section removed")
	_expect(refund == 3 * game.rules.refund_for("lobby", 1), "exact summed refund (%d)" % refund)
	_expect(game.history.undo_count() == undo_before + 1, "one history entry")
	_key(KEY_Z, true)
	await _frames(hold)
	await _shot("l-9-undo-restores-all")
	var restored := JSON.stringify(SaveCodec.state_to_dict(game.state)) == before_json
	_expect(restored, "one undo restores every section, ids and money")
	steps.append({"step": "removed and undone", "preview": ok_pv, "removed_all": removed, "refund": refund, "one_entry": game.history.undo_count() == undo_before, "undo_exact": restored})
	_write_json("l-lobbies%s.json" % _suffix(), {"zoom": snappedf(z, 0.001), "tower_area": [area.position.x, area.position.y, area.size.x, area.size.y], "steps": steps})


func _l_group_bays(bay: int) -> Array:
	var r := game.state.room_at(bay, 0)
	if r == null:
		return []
	if not game.state.has_method("lobby_group"):
		return [r.bay, r.end_bay() - 1]
	var g: Array = game.state.call("lobby_group", r.id)
	var first: RoomInstance = g[0]
	var last: RoomInstance = g[g.size() - 1]
	return [first.bay, last.end_bay() - 1]



# --- U3: lift shafts inside lobbies (design §12/§12.15, U3-A to U3-E, clearance 8043626329) ---------

## Real input on the demo tower: a shaft built inside lobby A (bays 22-27, over its centre), two
## free lobbies at 45-50 / 52-57 bridged by a shaft over 50-52, the U3-E refusal, the inspector
## links both ways, the L3 refusal with the shaft outlined, people walking in front of the shaft to
## the moved entrance, and removing the shaft (lobby drawn as before) plus undo. Writes
## u3-shafts.json. Created By Shane BlackbuRn
func _u3_shafts() -> void:
	game.rules.starting_balance = 7_000_000
	if await _new_game_paused() < 0:
		return
	var label := _provisional_label("Slice U3: lifts inside lobbies · software renderer, not a GPU measurement")
	# U4: these U3 shafts stand closer than 3 bays to their neighbours, a layout only older
	# versions allowed (grandfathered). A 0-bay gap stands in for it so this U3 evidence still runs.
	game.rules.lift_min_gap_bays = 0
	_expect(DemoTowers.people_tower(game.build_at) == "", "demo tower builds")
	game.close_all_modals()
	game.history.clear()
	var area := game.hud.world_rect()
	var z := clampf(area.size.x / (WorldGrid.BAY_W * 50.0), 0.3, 1.0)
	game.camera.set_zoom_level(z)
	game.camera.zoom = Vector2.ONE * z
	game.camera.centre_on(Vector2(38.0 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 1.6))
	await _frames(10)
	_place_label(label)
	var steps: Array = []
	var hash_of := func() -> String: return SaveCodec.encode(game.state, 1, game.sim).sha256_text()
	var hold := 75 if tag == "movie" else 24
	# 1. A shaft inside lobby A, over its centre: preview, then a click (B1-G, the shortest shaft).
	game.set_tool("lift")
	_l_hover(_l_cell(25.5, -1))
	await _frames(hold)
	var pv1 := _l_preview()
	await _shot("u3-1-preview-inside-lobby")
	_expect(pv1.get("valid", false), "a shaft inside the lobby is previewed as allowed: %s" % [pv1])
	_expect(String(pv1.get("tip", "")).contains("Inside Lobby, bays 16–27. The lobby is unchanged."), "§12.4 tip: inside the lobby, unchanged: %s" % [pv1])
	await _l_click(_l_cell(25.5, -1))
	var inner := game.state.shaft_at(25, 0)
	_expect(inner != null and inner.bay == 24, "shaft built at bays 24-26 inside the lobby")
	var lobby_a := game.state.base_at(22, 0)
	_expect(lobby_a != null and lobby_a.type_id == "lobby", "the lobby keeps its cells")
	var point := game.state.entrance_point(lobby_a)
	steps.append({"step": "shaft inside lobby", "preview": pv1, "shaft": [inner.bay, inner.floor_index, inner.height] if inner != null else [],
		"entrance_span": [game.state.entrance_span(lobby_a).x, game.state.entrance_span(lobby_a).y], "entrance_x": point,
		"old_centre_x": TransportNetwork.bay_center_x(22, 6)})
	_expect(point == 230, "the covered section's entrance moved to bays 22-23 (x 230): %d" % point)
	game.set_tool(Hud.TOOL_SELECT)
	_l_hover(_l_cell(34.0, 4))
	await _frames(hold)
	await _shot("u3-2-shaft-in-lobby")
	# 2. Two free lobbies and a shaft bridging them across the empty bay 51.
	game.set_tool("lobby")
	for bay: int in [45, 52]:
		await _l_click(_l_cell(bay + 3.0, 0))
	game.set_tool("lift")
	await _l_click(_l_cell(51.5, 0))
	var bridge := game.state.shaft_at(51, 0)
	_expect(bridge != null and bridge.bay == 50, "bridging shaft at bays 50-52")
	# 2b. §12.4: a refused placement names and outlines everything in the way, in the same amber
	# as L. Since U4 a shaft may pass the office, so only the main lift shaft is in the way.
	_l_hover(_l_cell(27.5, 1))
	await _frames(hold)
	var pv2b := _l_preview()
	await _shot("u3-3b-refused-placement-blockers")
	_expect(not pv2b.get("valid", true), "a shaft over the main lift is refused: %s" % [pv2b])
	_expect(not (pv2b.get("blockers", []) as Array).has([20, 27, 1]) and (pv2b.get("blockers", []) as Array).has([28, 30, 0]),
			"the main shaft is outlined and the office is not (U4): %s" % [pv2b])
	_expect(String(pv2b.get("tip", "")).contains("Lift Shaft"), "and named: %s" % [pv2b])
	steps.append({"step": "refused placement blockers", "preview": pv2b})
	# 2c. §12.5: Select hover on the bridging shaft says which lobbies it stands in.
	game.set_tool(Hud.TOOL_SELECT)
	_l_hover(_l_cell(51.5, 0))
	await _frames(hold)
	var tip2c := game.hud.cursor_tip_text()
	await _shot("u3-3c-select-hover-inside-lobbies")
	_expect(tip2c.contains("Lift Shaft, floors G–1 (inside Lobby, bays 45–50 and Lobby, bays 52–57)"), "select hover tip (on the shaft or its grip): %s" % tip2c)
	steps.append({"step": "select hover", "tip": tip2c})
	game.set_tool("lift")
	# 3. U3-E: a shaft that would wall lobby 45-50 off is refused, and the tip says why.
	_l_hover(_l_cell(47.5, 0))
	await _frames(hold)
	var pv3 := _l_preview()
	await _shot("u3-3-entrance-refusal")
	var h3: String = hash_of.call()
	var n3 := game.history.undo_count()
	await _l_click(_l_cell(47.5, 0))
	_expect(hash_of.call() == h3 and game.history.undo_count() == n3, "the refused shaft changes nothing")
	_expect(String(pv3.get("tip", "")).contains("leave 2 free bays"), "the tip explains the entrance rule: %s" % [pv3])
	steps.append({"step": "U3-E refusal", "preview": pv3, "toast": game.hud.toasts.latest_text(), "unchanged": hash_of.call() == h3})
	# 4. Inspector links: shaft -> both lobbies -> back to the shaft.
	game.set_tool(Hud.TOOL_SELECT)
	await _l_click(_l_cell(51.5, 1))
	await _frames(hold)
	var shaft_links: Array = []
	for b: Button in game.hud.inspector_link_buttons():
		shaft_links.append(b.text)
	await _shot("u3-4-shaft-inspector-links")
	_expect(shaft_links == ["Select Lobby, bays 45–50 (1 section)", "Select Lobby, bays 52–57 (1 section)"], "shaft links both lobbies: %s" % [shaft_links])
	# A real press held for 12 frames (0.4 s of game time at 30 fps, across the 0.25 s live
	# inspector refresh), released at the same point (James 8045486728).
	var links := game.hud.inspector_link_buttons()
	if links.size() == 2:
		await _held_press(links[1], 12)
		await _frames(hold)
	var lobby_links: Array = []
	for b: Button in game.hud.inspector_link_buttons():
		lobby_links.append(b.text)
	await _shot("u3-5-lobby-inspector-link")
	_expect(game.selected_room_id == game.state.base_at(52, 0).id, "the link selected the right-hand lobby")
	_expect(lobby_links == ["Select Lift Shaft, floors G–1, bays 50–52"], "the lobby links back: %s" % [lobby_links])
	var back_links := game.hud.inspector_link_buttons()
	if back_links.size() == 1:
		await _held_press(back_links[0], 12)
		await _frames(4)
	_expect(game.selected_room_id == bridge.id, "the held click on the lobby's link selects the shaft again")
	steps.append({"step": "inspector links", "shaft": shaft_links, "lobby": lobby_links, "held_press_frames": 12,
		"back_to_shaft": game.selected_room_id == bridge.id})
	# 5. L3: the lobby cannot be demolished while the shaft stands in it; the shaft is outlined.
	game.set_tool(Hud.TOOL_DEMOLISH)
	_l_hover(_l_cell(46.5, 0))
	await _frames(hold)
	var pv5 := _l_preview()
	await _shot("u3-6-l3-refusal")
	var h5: String = hash_of.call()
	await _l_click(_l_cell(46.5, 0))
	_expect(hash_of.call() == h5, "the refused lobby demolition changes nothing")
	_expect(not pv5.get("valid", true) and (pv5.get("blockers", []) as Array).has([50, 52, 0]), "refused, shaft outlined: %s" % [pv5])
	steps.append({"step": "L3 refusal", "preview": pv5, "toast": game.hud.toasts.latest_text()})
	# 6. Make the bridging shaft a working one: extend it to G-3 with the inspector's buttons (U2
	# on a shaft inside lobbies), add a lobby section at 58 and offices on floors 1-3 over bays
	# 53-60. Their staff walk through the shaft span on the lobby floor and queue at its stop.
	game.set_tool(Hud.TOOL_SELECT)
	await _l_click(_l_cell(51.5, 1))
	for i in 2:
		_press_button(game.hud.lift_buttons["extend_up"])
		await _frames(4)
	_expect(bridge.id == game.state.shaft_at(51, 3).id if game.state.shaft_at(51, 3) != null else false, "the bridging shaft now reaches floor 3")
	_expect(game.build_at("lobby", 58, 0).is_ok(), "lobby section at 58")
	for f in range(1, 4):
		_expect(game.build_at("office", 53, f).is_ok(), "office on floor %d over bays 53-60" % f)
	game.close_all_modals()
	game.camera.set_zoom_level(1.0)
	game.camera.zoom = Vector2.ONE
	game.camera.centre_on(Vector2(53.0 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 1.2))
	game.sim.stage_full_occupancy()
	var span := Vector2i(500, 530) # the bridging shaft's lobby storey, in sim x
	var near_shaft := func() -> int:
		var n := 0
		for p: Person in game.sim.people.values():
			if p.floor == 0 and p.x >= span.x and p.x <= span.y and p.state in [Person.State.WALKING, Person.State.WAITING]:
				n += 1
		return n
	var found_at := -1
	for t in 4 * 3600: # forward to the first moment someone is on the shaft's lobby storey
		game.run_ticks(1)
		if near_shaft.call() > 0:
			found_at = game.state.clock.seconds
			break
	_expect(found_at >= 0, "people walk across or queue at the shaft inside the lobbies")
	var in_front := 0
	var covered_points := 0
	game.set_speed(SimClock.Speed.NORMAL)
	for i in (240 if tag == "movie" else 90):
		await _frames(1)
		in_front += near_shaft.call()
		for lp: Vector2i in game.sim.network.lobby_points:
			if game.state.shaft_at(lp.y / TransportNetwork.X_UNITS_PER_BAY, lp.x) != null:
				covered_points += 1
		if i == 6:
			await _shot("u3-7-people-at-the-shaft")
	game.set_speed(SimClock.Speed.PAUSED)
	_expect(covered_points == 0, "no entrance point ever lies under a shaft")
	game.camera.centre_on(Vector2(26.0 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 0.9))
	await _frames(hold)
	await _shot("u3-7b-moved-entrance-cue")
	steps.append({"step": "people", "first_seen_at_clock": found_at, "near_shaft_frame_samples": in_front, "covered_entrance_samples": covered_points,
		"lobby_points": Array(game.sim.network.lobby_points).map(func(v: Vector2i) -> Array: return [v.x, v.y]),
		"layout_lobby_a_covered_section": _u3_layout(lobby_a.id), "layout_lobby_a_first_section": _u3_layout(game.state.base_at(16, 0).id),
		"layout_bridge_lobbies": [_u3_layout(game.state.base_at(45, 0).id), _u3_layout(game.state.base_at(52, 0).id), _u3_layout(game.state.base_at(58, 0).id)]})
	# 7. Remove the inner shaft from its shared cell: the lobby goes back to today's drawing; undo.
	game.camera.set_zoom_level(z)
	game.camera.zoom = Vector2.ONE * z
	game.camera.centre_on(Vector2(38.0 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 1.6))
	game.set_tool(Hud.TOOL_DEMOLISH)
	_l_hover(_l_cell(25.5, 0))
	await _frames(hold)
	var pv7 := _l_preview()
	await _l_click(_l_cell(25.5, 0))
	var gone := game.state.shaft_at(25, 0) == null and game.state.get_room(lobby_a.id) != null
	game.set_tool(Hud.TOOL_SELECT)
	_l_hover(_l_cell(34.0, 4))
	await _frames(hold)
	await _shot("u3-8-shaft-removed")
	_expect(gone, "the shaft is removed and the lobby stays")
	_expect(game.view.lobby_layout(lobby_a.id) == null, "lobby A is drawn as before")
	_expect(game.state.entrance_point(lobby_a) == TransportNetwork.bay_center_x(22, 6), "its entrance is the centre again")
	_key(KEY_Z, true)
	await _frames(hold)
	await _shot("u3-9-undo-restores-shaft")
	_expect(game.state.shaft_at(25, 0) != null, "undo restores the shaft")
	steps.append({"step": "remove and undo", "preview": pv7, "removed_lobby_kept": gone, "undo_restored": game.state.shaft_at(25, 0) != null,
		"save_format_now": SaveCodec.version_for(game.state)})
	_write_json("u3-shafts%s.json" % _suffix(), {"zoom": snappedf(z, 0.001), "tower_area": [area.position.x, area.position.y, area.size.x, area.size.y], "steps": steps})


func _u3_layout(room_id: int) -> Dictionary:
	var l := game.view.lobby_layout(room_id)
	if l == null:
		return {"classic": true}
	return {"cover_px": l.cover.map(func(v: Vector2) -> Array: return [v.x, v.y]), "entry_x_px": l.entry_x, "door": l.door}


# --- P3.2: room state follows occupancy, day and night ------------------------------------------

## The P3.1 tower built by mouse from an empty plot (no staging), plus stairs at bay 60 (G-1,
## the safety layer). Returns _build_queue_tower's result with the stairs counted.
func _p32_tower() -> Dictionary:
	var tower := await _build_queue_tower()
	if not tower["ok"]:
		return tower
	tower["planned"] = int(tower["planned"]) + 1
	if await _mouse_build_framed("stairs", 60, 0, 0.6):
		tower["built"] = int(tower["built"]) + 1
	else:
		_failures.append("Mouse build failed: stairs at bay 60")
	_key(KEY_ESCAPE)
	game.close_all_modals()
	game.hud.toasts.clear()
	tower["build_hash"] = SaveCodec.encode(game.state, 1, game.sim).sha256_text()
	return tower


func _p32_to(day: int, seconds_of_day: int) -> void:
	game.run_ticks(maxi(game.sim.day_start(day) + seconds_of_day - game.state.clock.seconds, 0))
	game.view.refresh_lighting()


## Checks every room's drawn lighting against RoomLighting and that every lit or animated private
## room has a present person who explains it; returns the counts for the shot's record.
func _p32_audit() -> Dictionary:
	var sim := game.sim
	var c := {"lit_private": 0, "dark_private": 0, "public": 0, "monitors_on": 0, "tvs_on": 0, "asleep": 0,
			"cafes_lit": 0, "cafes_lit_empty_open_hours": 0, "mismatches": 0, "unexplained": 0}
	for r: RoomInstance in game.state.rooms():
		var want := RoomLighting.room_state(sim, game.state, r)
		var v := game.view.visual(r.id)
		if v == null or not want.equals(v.light):
			c["mismatches"] += 1
		if want.public:
			c["public"] += 1
			continue
		var inside := sim.inside_count(r.id)
		if r.type_id == "apartment":
			c["asleep"] += RoomLighting.asleep_count(sim, r.id)
		if want.lit:
			c["lit_private"] += 1
			if r.type_id == "cafe":
				c["cafes_lit"] += 1
				if inside == 0:
					c["cafes_lit_empty_open_hours"] += 1 # interim visitor window
			elif inside - (RoomLighting.asleep_count(sim, r.id) if r.type_id == "apartment" else 0) <= 0:
				c["unexplained"] += 1
		else:
			c["dark_private"] += 1
		for i in 8:
			if (want.screens & (1 << i)) != 0:
				if r.type_id == "office":
					c["monitors_on"] += 1
				else:
					c["tvs_on"] += 1
	_expect(c["mismatches"] == 0, "Drawn lighting matches the simulation (%d mismatches)" % c["mismatches"])
	_expect(c["unexplained"] == 0, "No lit room without a present, awake person (%d)" % c["unexplained"])
	c["daylight"] = snappedf(RoomLighting.daylight(game.state.clock.seconds), 0.001)
	return c


func _p32_shot(file_name: String) -> Dictionary:
	var rec := await _p3_shot(file_name, -99, [])
	rec.erase("rooms")
	rec["lighting"] = _p32_audit()
	rec["sky_top"] = game.backdrop.sky_colors()[0].to_html(false)
	return rec


func _p32_lights() -> void:
	var tower := await _p32_tower()
	if not tower["ok"]:
		return
	var label := _provisional_label("P3.2 lighting review capture · cafés on interim hours until P3.4")
	var shots: Array = []
	var whole := func() -> void: _frame_world(31.0, 4.6, minf(0.42, minf(0.9 * game.hud.world_rect().size.y / (12.5 * WorldGrid.FLOOR_H), 0.95 * game.hud.world_rect().size.x / (64.0 * WorldGrid.BAY_W))))
	# The whole tower through a day (day 2, everyone moved in on their own).
	for t: Array in [["p32-tower-0300-night", 3 * 3600], ["p32-tower-0630-dawn", 6 * 3600 + 1800],
			["p32-tower-0900-morning", 9 * 3600], ["p32-tower-1200-day", 12 * 3600], ["p32-tower-1730-leaving", 17 * 3600 + 1800],
			["p32-tower-1858-dusk", 18 * 3600 + 58 * 60], ["p32-tower-1958-dusk", 19 * 3600 + 58 * 60],
			["p32-tower-2230-bedtimes", 22 * 3600 + 1800]]:
		_p32_to(2, t[1])
		whole.call()
		await _frames(4)
		shots.append(await _p32_shot(t[0]))
	# Close-ups: flats at bedtime (some lit, some asleep in the dark), offices emptying, stairs safety glow.
	_p32_to(2, 23 * 3600 + 20 * 60)
	_frame_world(9.0, 3.5, 1.3)
	await _frames(4)
	shots.append(await _p32_shot("p32-close-flats-2320"))
	_p32_to(3, 2 * 3600)
	_frame_world(61.0, 0.5, 2.2)
	await _frames(4)
	shots.append(await _p32_shot("p32-close-stairs-0200-safety"))
	_frame_world(9.0, 3.5, 1.3)
	await _frames(4)
	shots.append(await _p32_shot("p32-close-flats-0200-asleep"))
	_p32_to(3, 17 * 3600 + 50 * 60)
	_frame_world(36.0, 3.5, 1.1)
	await _frames(4)
	shots.append(await _p32_shot("p32-close-offices-1750"))
	_p32_to(3, 20 * 3600 + 20 * 60)
	_frame_world(15.5, 3.5, 1.6)
	await _frames(4)
	shots.append(await _p32_shot("p32-close-cafe-2020-closed"))
	# Paused: nothing changes.
	game.set_speed(SimClock.Speed.PAUSED)
	var before := _p32_audit()
	var sky := game.backdrop.sky_colors()
	await _frames(30)
	_expect(JSON.stringify(_p32_audit()) == JSON.stringify(before) and game.backdrop.sky_colors() == sky, "Paused: lighting and sky hold still")
	label.queue_free()
	_expect(game.sim.verify().is_empty(), "Simulation consistent at the end: %s" % [game.sim.verify()])
	_write_json("p32-lights%s.json" % _suffix(), {"build_state_sha256": tower["build_hash"],
		"built_by_mouse": tower["built"], "planned": tower["planned"], "shots": shots,
		"note": "Provisional artwork. Café lighting follows the interim visitor window (10:00-20:00) until P3.4.",
		"verify": Array(game.sim.verify())})


## For a short clip (run with --write-movie --fixed-fps 30): the whole tower paused at dusk, then
## 1x, 3x and 10x through the evening, then a 1x close-up of flats at bedtime.
func _p32_movie() -> void:
	var tower := await _p32_tower()
	if not tower["ok"]:
		return
	var label := _provisional_label("P3.2 lighting clip · paused, 1×, 3×, 10× · cafés on interim hours")
	var segs: Array = []
	_p32_to(2, 17 * 3600 + 40 * 60)
	_frame_world(31.0, 4.6, minf(0.42, minf(0.9 * game.hud.world_rect().size.y / (12.5 * WorldGrid.FLOOR_H), 0.95 * game.hud.world_rect().size.x / (64.0 * WorldGrid.BAY_W))))
	for seg: Array in [[SimClock.Speed.PAUSED, 60, "paused 17:40"], [SimClock.Speed.NORMAL, 150, "1x"],
			[SimClock.Speed.FAST, 150, "3x"], [SimClock.Speed.FASTEST, 1050, "10x through dusk"]]:
		var f0 := Engine.get_frames_drawn()
		var t0 := game.state.clock.seconds
		game.set_speed(seg[0])
		await _frames(seg[1])
		segs.append({"what": seg[2], "start_frame": f0, "end_frame": Engine.get_frames_drawn(), "start_tick": t0, "end_tick": game.state.clock.seconds})
	game.set_speed(SimClock.Speed.PAUSED)
	_p32_to(2, 22 * 3600 + 40 * 60)
	_frame_world(9.0, 3.5, 1.3)
	var f1 := Engine.get_frames_drawn()
	var t1 := game.state.clock.seconds
	game.set_speed(SimClock.Speed.FAST)
	await _frames(int((seconds if seconds > 0.0 else 20.0) * 30))
	game.set_speed(SimClock.Speed.PAUSED)
	segs.append({"what": "3x close-up: flats at bedtime", "start_frame": f1, "end_frame": Engine.get_frames_drawn(), "start_tick": t1, "end_tick": game.state.clock.seconds})
	_p32_audit()
	label.queue_free()
	_expect(game.sim.verify().is_empty(), "Simulation consistent after the capture")
	_write_json("p32-movie%s.json" % _suffix(), {"build_state_sha256": tower["build_hash"], "segments": segs})


# --- U4b WIP stills (docs/RETROFIT-PROPOSAL.md §7) ----------------------------------------------

## U4b work-in-progress stills from the real game: lifts passing through offices, flats and cafés
## (re-laid rooms, passage plates), a grandfathered close pair, the documented compact layout, a
## rush with capped "+N" queues, night lighting that never dims a shaft, the lift preview (legal
## and refused, with column markers) and the inspector links. Checks are recorded in
## u4-wip.json. Created By Shane BlackbuRn
func _u4_wip() -> void:
	if not await _u4_tower():
		return
	var label := _provisional_label("U4b WIP: lifts through rooms · software renderer, not a GPU measurement")
	var checks := {}
	var relaid := 0
	var compact := 0
	for r: RoomInstance in game.state.rooms():
		var v := game.view.visual(r.id)
		if v != null and v.room_layout != null:
			relaid += 1
			if v.room_layout.compact:
				compact += 1
	checks["relaid_rooms"] = relaid
	checks["compact_rooms"] = compact
	_expect(relaid == 6 * 4 + 2, "every crossed room is re-laid: %d" % relaid)
	_expect(compact == 2, "the office and café between the touching lifts use the compact layout: %d" % compact)
	checks["close_pairs"] = game.state.close_pairs()
	var area := game.hud.world_rect()
	var frame := func(bay: float, floor_y: float, zoom: float) -> void:
		game.hud.toasts.clear()
		_move(Vector2(get_viewport().get_visible_rect().size.x - 60.0, get_viewport().get_visible_rect().size.y * 0.5)) # off the tower
		game.camera.set_zoom_level(zoom)
		game.camera.zoom = Vector2.ONE * zoom
		game.camera.centre_on(Vector2(bay * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * floor_y))
	var shots: Array = []
	# Day 2, mid-morning and noon: everyone at work or out.
	game.run_ticks(game.sim.day_start(2) + 10 * 3600 - game.state.clock.seconds)
	game.view.refresh_lighting()
	frame.call(30.0, 3.6, clampf(area.size.x / (WorldGrid.BAY_W * 64.0), 0.3, 1.0))
	await _frames(8)
	_place_label(label)
	await _shot("u4-wip-1-overview-1000")
	shots.append("u4-wip-1-overview-1000")
	frame.call(13.0, 2.5, 1.5)
	await _frames(6)
	await _shot("u4-wip-2-offices-and-close-pair-1000")
	shots.append("u4-wip-2-offices-and-close-pair-1000")
	frame.call(36.0, 4.5, 1.3)
	await _frames(6)
	await _shot("u4-wip-3-flat-and-narrow-cafe-1000")
	shots.append("u4-wip-3-flat-and-narrow-cafe-1000")
	frame.call(56.0, 1.6, 1.6)
	await _frames(6)
	await _shot("u4-wip-4-compact-layouts-1000")
	shots.append("u4-wip-4-compact-layouts-1000")
	# A rush: queues capped between the close lifts, "+N" counts. Search the morning of day 3,
	# then frame the busiest capped queue.
	game.run_ticks(game.sim.day_start(3) + 7 * 3600 - game.state.clock.seconds)
	var best := 0
	var best_key := Vector3i(-1, 0, 0)
	for i in 3 * 3600:
		game.run_ticks(1)
		var over := game.view.sim_layer.queue_overflow()
		for k: Vector3i in over:
			if int(over[k]) > best:
				best = int(over[k])
				best_key = k
		if best >= 1:
			break # shoot while the "+N" is on screen
	checks["queue_overflow_seen"] = best
	checks["queue_overflow_clock"] = game.state.clock.seconds
	checks["queue_overflow_at"] = [best_key.x, best_key.y, best_key.z, Floors.label(best_key.y)]
	game.view.refresh_lighting()
	var lr := game.state.get_room(best_key.x)
	frame.call((lr.bay + 1.5) if lr != null else 15.0, best_key.y + 0.6, 1.4)
	await _frames(6)
	await _shot("u4-wip-5-rush-capped-queues")
	shots.append("u4-wip-5-rush-capped-queues")
	_expect(best > 0, "the rush shows a capped queue with a +N count (%d)" % best)
	# Night: dark offices, lit shafts in front of them.
	game.run_ticks(game.sim.day_start(4) + 2 * 3600 - game.state.clock.seconds)
	game.view.refresh_lighting()
	var shaft_dimmed := 0
	for d: Rect2 in game.view.lighting.dark_rects():
		for r: RoomInstance in game.state.rooms():
			if game.rules.get_type(r.type_id).is_lift():
				var sr := WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height)
				if minf(d.end.x, sr.end.x) - maxf(d.position.x, sr.position.x) > 0.01 and d.intersects(sr):
					shaft_dimmed += 1
	checks["dark_rects_over_shafts_at_0200"] = shaft_dimmed
	_expect(shaft_dimmed == 0, "no shaft is dimmed with the dark rooms at 02:00 (%d)" % shaft_dimmed)
	frame.call(30.0, 3.6, clampf(area.size.x / (WorldGrid.BAY_W * 64.0), 0.3, 1.0))
	await _frames(8)
	await _shot("u4-wip-6-night-0200")
	shots.append("u4-wip-6-night-0200")
	# Back to day for the preview and inspector.
	game.run_ticks(game.sim.day_start(4) + 11 * 3600 - game.state.clock.seconds)
	game.view.refresh_lighting()
	frame.call(34.0, 3.5, 0.9)
	await _frames(6)
	game.hud.toasts.clear()
	game.set_tool("lift")
	var top := await _u4_lift_drag(_l_cell(36.5, 0), _l_cell(36.5, 4))
	var pv_ok := _l_preview()
	pv_ok["passes"] = game.view.preview.passes_rects().size()
	await _shot("u4-wip-7-preview-passes-through")
	shots.append("u4-wip-7-preview-passes-through")
	_expect(pv_ok.get("valid", false) and String(pv_ok["tip"]).contains("Passes through"), "legal drag names the rooms: %s" % [pv_ok])
	_key(KEY_ESCAPE)
	_hw_mouse(top, false)
	await _frames(4)
	game.hud.toasts.clear()
	game.set_tool("lift")
	var top2 := await _u4_lift_drag(_l_cell(31.5, 0), _l_cell(31.5, 4))
	var pv_bad := _l_preview()
	pv_bad["columns"] = game.view.preview.column_rects().size()
	await _shot("u4-wip-8-preview-too-close-columns")
	shots.append("u4-wip-8-preview-too-close-columns")
	_expect(not pv_bad.get("valid", true) and String(pv_bad["tip"]).contains("Too close to") and String(pv_bad["tip"]).contains("Nearest columns"),
			"refused drag names the blocker and the nearest columns: %s" % [pv_bad])
	var h := SaveCodec.encode(game.state, 1, game.sim).sha256_text()
	_key(KEY_ESCAPE)
	_hw_mouse(top2, false)
	await _frames(4)
	_expect(SaveCodec.encode(game.state, 1, game.sim).sha256_text() == h, "the refused drag built nothing")
	# Inspectors.
	game.set_tool(Hud.TOOL_SELECT)
	game.selected_room_id = game.state.base_at(6, 3).id
	game._show_selected_info()
	frame.call(13.0, 3.5, 1.2)
	await _frames(6)
	var room_text := game.hud.info_text()
	await _shot("u4-wip-9-office-inspector")
	shots.append("u4-wip-9-office-inspector")
	game.selected_room_id = game.state.shaft_at(14, 1).id
	game._show_selected_info()
	await _frames(6)
	var shaft_text := game.hud.info_text()
	var links: Array = []
	for b: Button in game.hud.inspector_link_buttons():
		links.append(b.text)
	await _shot("u4-wip-10-shaft-inspector-close-neighbour")
	shots.append("u4-wip-10-shaft-inspector-close-neighbour")
	_expect(room_text.contains("A lift passes through (bays 9–11)"), "office inspector: %s" % room_text)
	_expect(shaft_text.contains("Closer than the 3-bay spacing"), "shaft inspector notes the close neighbour: %s" % shaft_text)
	_write_json("u4-wip%s.json" % _suffix(), {"checks": checks, "preview_ok": pv_ok, "preview_refused": pv_bad,
		"office_inspector": room_text, "shaft_inspector": shaft_text, "shaft_links": links, "shots": shots,
		"build_state_sha256": SaveCodec.encode(game.state, 1, game.sim).sha256_text()})


## Presses the lift tool at `from_world` and drags, a step a frame like a player, to `to_world`
## without releasing; returns the pointer's screen position.
func _u4_lift_drag(from_world: Vector2, to_world: Vector2) -> Vector2:
	var from := game.camera.world_to_screen(from_world)
	_hw_mouse(from)
	await _frames(2)
	_hw_mouse(from, true)
	await _frames(2)
	var to := game.camera.world_to_screen(to_world)
	var at := from
	for i in 16:
		at = from.lerp(to, float(i + 1) / 16.0)
		_hw_mouse(at)
		await _frames(1)
	await _frames(6)
	return at


## The U4 evidence tower (u4-wip and u4-movie): lifts through offices, flats and narrow cafés, a
## grandfathered pair 2 bays apart and a touching pair over an office and a café (older layouts,
## built with a 0-bay gap, then grandfathered as an old save's would be). Returns false on failure.
func _u4_tower() -> bool:
	game.rules.starting_balance = 20_000_000
	if await _new_game_paused() < 0:
		return false
	var ok := func(r: ActionResult, what: String) -> void: _expect(r.is_ok(), "%s: %s" % [what, r.message])
	for b in range(0, 60, 6):
		ok.call(game.build_at("lobby", b, 0), "lobby %d" % b)
	for f in range(1, 7):
		for spec: Array in [["cafe", 0], ["office", 6], ["office", 14], ["apartment", 22], ["office", 34], ["cafe", 42]]:
			ok.call(game.build_at(spec[0], spec[1], f), "%s %d/%d" % [spec[0], spec[1], f])
	for spec: Array in [["office", 52, 1], ["cafe", 54, 2]]:
		ok.call(game.build_at(spec[0], spec[1], spec[2]), "%s %d/%d" % spec)
	ok.call(game.build_at("lift", 9, 0, 7), "lift A through the offices at 6-13")
	ok.call(game.build_at("lift", 26, 0, 7), "lift B through the flats")
	ok.call(game.build_at("lift", 43, 0, 7), "lift C through the cafés (1 + 2 bays left)")
	# Older layouts: a lift 2 bays from A, and two touching lifts through an office (gap 0 then).
	game.rules.lift_min_gap_bays = 0
	ok.call(game.build_at("lift", 14, 0, 7), "lift D, 2 bays from A (legacy)")
	ok.call(game.build_at("lift", 52, 0, 3), "lift E (legacy)")
	ok.call(game.build_at("lift", 55, 0, 3), "lift F touching E (legacy)")
	game.rules.lift_min_gap_bays = 3
	game.state.grandfather_close_pairs()
	_expect(game.state.verify_integrity().is_empty(), "the tower is consistent: %s" % [game.state.verify_integrity()])
	game.close_all_modals()
	game.history.clear()
	return true


## U4c day and night rush footage: run under --write-movie <file.avi> --fixed-fps 30. The game
## runs at its real speeds (one frame = 1/30 s), so the clip shows the simulation as a player
## sees it. Segments are recorded in u4-movie.json. Created By Shane BlackbuRn
func _u4_movie() -> void:
	if not await _u4_tower():
		return
	var label := _provisional_label("U4c rush footage: lifts through rooms · software renderer · synthetic tower")
	await _frames(240) # construction effects finish before the first segment (trimmed from the clip)
	var first_frame := -1
	var area := game.hud.world_rect()
	var wide := clampf(area.size.x / (WorldGrid.BAY_W * 64.0), 0.3, 1.0)
	# [title, day, time of day, speed, seconds, zoom, bay, floor]; bay -1: carry on from that time
	# until a capped queue ("+N") first appears, then frame its lift (the real timeline, unstaged).
	var segments: Array = [
		["morning rush, capped queue", 3, 7 * 3600 + 30 * 60, SimClock.Speed.NORMAL, 14.0, 1.4, -1.0, 1.0],
		["offices at work around a core", 3, 9 * 3600 + 30 * 60, SimClock.Speed.NORMAL, 8.0, 1.6, 11.0, 2.5],
		["flats and narrow cafés", 3, 12 * 3600 + 20 * 60, SimClock.Speed.NORMAL, 8.0, 1.3, 36.0, 4.5],
		["evening rush down (no queue reaches its cap in this tower)", 3, 17 * 3600 + 5 * 60, SimClock.Speed.NORMAL, 14.0, 1.3, 13.0, 2.0],
		["dusk, whole tower", 3, 19 * 3600 + 20 * 60, SimClock.Speed.FAST, 8.0, wide, 30.0, 3.6],
		["night, whole tower", 3, 23 * 3600 + 40 * 60, SimClock.Speed.FAST, 6.0, wide, 30.0, 3.6],
		["02:00 flats and shafts", 4, 2 * 3600, SimClock.Speed.NORMAL, 6.0, 1.3, 27.0, 3.5],
	]
	var log: Array = []
	for seg: Array in segments:
		game.set_speed(SimClock.Speed.PAUSED)
		var target := game.sim.day_start(int(seg[1])) + int(seg[2])
		if target > game.state.clock.seconds:
			game.run_ticks(target - game.state.clock.seconds)
		var bay := float(seg[6])
		var fl := float(seg[7])
		if bay < 0.0:
			for i in 3 * 3600:
				var over := game.view.sim_layer.queue_overflow()
				if not over.is_empty():
					var key: Vector3i = over.keys()[0]
					var lr := game.state.get_room(key.x)
					bay = lr.bay + 1.5 + key.z * 4.0
					fl = key.y + 0.9
					break
				game.run_ticks(1)
			if bay < 0.0:
				_failures.append("%s: no capped queue appeared within 3 hours" % seg[0])
				bay = 15.0
		game.view.refresh_lighting()
		game.hud.toasts.clear()
		_move(Vector2(get_viewport().get_visible_rect().size.x - 60.0, get_viewport().get_visible_rect().size.y * 0.5))
		game.camera.set_zoom_level(float(seg[5]))
		game.camera.zoom = Vector2.ONE * float(seg[5])
		game.camera.centre_on(Vector2(bay * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * fl))
		_place_label(label)
		(label.get_child(0) as Label).text = "PROVISIONAL ARTWORK · U4c rush footage · %s · software renderer · synthetic tower · Created By Shane BlackbuRn" % seg[0]
		var t0 := game.state.clock.seconds
		await get_tree().process_frame
		if first_frame < 0:
			first_frame = Engine.get_frames_drawn()
		game.set_speed(seg[3])
		var over_max := 0
		for i in int(float(seg[4]) * 30.0):
			await get_tree().process_frame
			var n := 0
			for k: Vector3i in game.view.sim_layer.queue_overflow():
				n += int(game.view.sim_layer.queue_overflow()[k])
			over_max = maxi(over_max, n)
		game.set_speed(SimClock.Speed.PAUSED)
		log.append({"segment": seg[0], "from": t0, "to": game.state.clock.seconds, "speed": SimClock.SPEED_LABELS[seg[3]],
			"seconds": seg[4], "zoom": snappedf(float(seg[5]), 0.01), "max_overflow_shown": over_max})
	_write_json("u4-movie%s.json" % _suffix(), {"segments": log, "first_segment_frame": first_frame,
		"final_state_sha256": SaveCodec.encode(game.state, 1, game.sim).sha256_text()})

# --- About & Credits (Issue #4) ---------------------------------------------------------------

## Genuine screenshots of the About & Credits screen, opened with real clicks: from the main
## menu, scrolled to the end when the window is small, the third-party notices, and from the
## pause menu over a running tower. Run once per window size. Created By Shane BlackbuRn
func _credits() -> void:
	var checks := {}
	var b := game.find_child("AboutButton", true, false) as Button
	_expect(b != null and b.text == "About & Credits", "the main menu offers About & Credits")
	if b == null:
		return
	_move(b.get_global_rect().get_center())
	await _frames(4)
	await _shot("credits-1-main-menu")
	_click(b.get_global_rect().get_center())
	await _frames(8)
	var d := game.modal_host.find_child("AboutDialog", true, false) as ModalDialog
	_expect(d != null, "About & Credits opens")
	if d == null:
		return
	await _shot("credits-2-about-and-credits")
	_layout_check("about-credits")
	var body := d.find_child("CreditsBody", true, false) as ScrollContainer
	var scrolls := body != null and body.get_v_scroll_bar().max_value > body.size.y + 1.0
	checks["scrolls"] = scrolls
	if scrolls:
		body.ensure_control_visible(d.find_child("CreditLine", true, false) as Control)
		await _frames(4)
		await _shot("credits-3-scrolled-to-the-end")
	var texts := PackedStringArray()
	for l: Node in d.find_children("*", "Label", true, false):
		texts.append((l as Label).text)
	checks["texts"] = texts
	_click((d.find_child("ThirdpartynoticesButton", true, false) as Button).get_global_rect().get_center())
	await _frames(8)
	_expect(game.modal_host.find_child("NoticesDialog", true, false) != null, "the notices open")
	await _shot("credits-4-third-party-notices")
	_key(KEY_ESCAPE)
	await _frames(4)
	_key(KEY_ESCAPE)
	await _frames(4)
	_expect(game.modal_host.find_child("AboutDialog", true, false) == null, "Esc closes both")
	# From the pause menu over a running tower.
	if await _new_game_paused() < 0:
		return
	game.build_at("lobby", 10, 0)
	game.build_at("office", 10, 1)
	game.run_ticks(9 * 3600)
	var h := SaveCodec.encode(game.state, 1, game.sim).sha256_text()
	game.open_pause_menu()
	await _frames(4)
	var pb := game.modal_host.find_child("PauseMenu", true, false).find_child("AboutButton", true, false) as Button
	_click(pb.get_global_rect().get_center())
	await _frames(8)
	await _shot("credits-5-from-the-pause-menu")
	game.close_all_modals()
	await _frames(4)
	_expect(SaveCodec.encode(game.state, 1, game.sim).sha256_text() == h, "opening the credits changed nothing in the game")
	_write_json("credits%s.json" % _suffix(), {"checks": checks,
		"note": "Real clicks and keys. Software renderer under Xvfb."})


# --- U4d: moving a stair flight ------------------------------------------------------------------

## U4d evidence from the exported game, driven by the real pointer: a shaft wanted at bays 36-38
## (G-4) is blocked by two staggered flights; flight A (bays 36-37, floors 1-2) is the way up to
## the floor 2 offices on the left. Stills: the blocked shaft, the flight inspector, a red preview
## through offices, a red preview that would cut offices off, the refusal while people are on the
## flight, the green preview, the move, the second flight's move, the shaft built, and people
## using the moved flight. Created By Shane BlackbuRn
func _u4d_move() -> void:
	game.rules.starting_balance = 20_000_000
	if await _new_game_paused() < 0:
		return
	var ok := func(r: ActionResult, what: String) -> void: _expect(r.is_ok(), "%s: %s" % [what, r.message])
	for b in range(0, 54, 6):
		ok.call(game.build_at("lobby", b, 0), "lobby %d" % b)
	for f in [1, 2]:
		for b in [4, 12, 20, 28, 38, 46]:
			ok.call(game.build_at("office", b, f), "office %d/%d" % [b, f])
	for f in [3, 4]:
		ok.call(game.build_at("office", 40, f), "office 40/%d" % f)
	ok.call(game.build_at("lift", 9, 0, 2), "lift G-1 at 9")
	ok.call(game.build_at("lift", 43, 0, 5), "lift G-4 at 43")
	var fa := game.build_at("stairs", 36, 1)
	var fb := game.build_at("stairs", 38, 3)
	ok.call(fa, "flight A")
	ok.call(fb, "flight B")
	if not fa.is_ok() or not fb.is_ok():
		return
	var a := fa.room
	var b2 := fb.room
	game.history.clear()
	game.sim.stage_full_occupancy()
	game.run_ticks(game.sim.day_start(1) + 7 * 3600 + 40 * 60 - game.state.clock.seconds)
	game.view.refresh_lighting()
	var label := _provisional_label("U4d WIP: move a stair flight · software renderer · synthetic tower")
	var checks := {}
	var shots: Array = []
	var frame := func() -> void:
		game.hud.toasts.clear()
		game.camera.set_zoom_level(0.62)
		game.camera.zoom = Vector2.ONE * 0.62
		game.camera.centre_on(Vector2(27.0 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.6))
	var shoot := func(name: String) -> void:
		_place_label(label)
		await _shot(name)
		shots.append(name)
	frame.call()
	await _frames(8)
	# 1. The shaft wanted at bays 36-38 is blocked by both flights.
	game.set_tool("lift")
	var top := await _u4_lift_drag(_l_cell(37.5, 0), _l_cell(37.5, 4))
	var blocked := _l_preview()
	checks["shaft_blocked"] = blocked
	_expect(not blocked.get("valid", true) and String(blocked["tip"]).contains("Stairs"), "the shaft is refused naming the stairs: %s" % [blocked])
	await shoot.call("u4d-1-shaft-blocked-by-two-flights")
	_key(KEY_ESCAPE)
	_hw_mouse(top, false)
	await _frames(3)
	game.set_tool(Hud.TOOL_SELECT)
	# 2. The flight inspector, by clicking the flight.
	game.hud.toasts.clear()
	_click(game.camera.world_to_screen(_l_cell(36.6, 1)))
	await _frames(4)
	_expect(game.selected_room_id == a.id, "clicking the flight selects it")
	var btn := game.find_child("InfoMoveFlightButton", true, false) as Button
	_expect(btn != null and btn.visible and btn.text.contains("$4,000"), "the inspector offers the move")
	checks["inspector"] = game.hud.info_text()
	await shoot.call("u4d-2-flight-inspector")
	# 3. Press the button for real; red through offices.
	if btn != null:
		_click(btn.get_global_rect().get_center())
	await _frames(3)
	game.hud.toasts.clear()
	_expect(game.is_moving_flight(), "move mode")
	_hw_mouse(game.camera.world_to_screen(_l_cell(21.0, 1)))
	await _frames(4)
	checks["preview_offices"] = {"valid": game.view.preview.target_valid(), "tip": game.hud.cursor_tip_text()}
	_expect(not game.view.preview.target_valid(), "through offices: red")
	await shoot.call("u4d-3-preview-red-offices-in-the-way")
	# 4. Red: would cut the floor 2 offices off.
	_hw_mouse(game.camera.world_to_screen(_l_cell(1.0, 1)))
	await _frames(4)
	checks["preview_cut_off"] = {"valid": game.view.preview.target_valid(), "tip": game.hud.cursor_tip_text()}
	_expect(game.hud.cursor_tip_text().contains("cut off"), "names rooms it would cut off: %s" % game.hud.cursor_tip_text())
	await shoot.call("u4d-4-preview-red-would-cut-off")
	# 5. People on the flight: wait (paused between checks) until someone is on it.
	var waited := 0
	while game.sim.people_on_flight(a.id) == 0 and waited < 3 * 3600:
		game.run_ticks(1)
		waited += 1
	var busy := game.sim.people_on_flight(a.id)
	checks["busy_count"] = busy
	checks["busy_clock"] = game.state.clock.seconds
	_hw_mouse(game.camera.world_to_screen(_l_cell(3.0, 1)))
	await _frames(4)
	checks["preview_busy"] = {"valid": game.view.preview.target_valid(), "tip": game.hud.cursor_tip_text()}
	if busy > 0:
		_expect(game.hud.cursor_tip_text().contains("try again when the flight is clear"), "says the flight is in use: %s" % game.hud.cursor_tip_text())
		await shoot.call("u4d-5-preview-red-flight-in-use")
		var bal := game.state.balance
		_click(game.camera.world_to_screen(_l_cell(3.0, 1)))
		await _frames(3)
		_expect(game.state.get_room(a.id).bay == 36 and game.state.balance == bal, "a click while in use moves nothing and charges nothing")
		game.hud.toasts.clear()
	else:
		_failures.append("nobody used flight A within 3 hours of the morning")
	while game.sim.people_on_flight(a.id) > 0 and waited < 4 * 3600:
		game.run_ticks(1)
		waited += 1
	# 6. Green with the fee, then the click.
	_hw_mouse(game.camera.world_to_screen(_l_cell(3.0, 1)))
	await _frames(4)
	checks["preview_ok"] = {"valid": game.view.preview.target_valid(), "tip": game.hud.cursor_tip_text()}
	_expect(game.view.preview.target_valid() and game.hud.cursor_tip_text().contains("Balance after"), "green with the fee")
	await shoot.call("u4d-6-preview-green-fee")
	var balance := game.state.balance
	_click(game.camera.world_to_screen(_l_cell(3.0, 1)))
	await _frames(4)
	checks["moved_a"] = game.state.get_room(a.id).bay
	checks["fee_a"] = balance - game.state.balance
	_expect(game.state.get_room(a.id).bay == 2 and balance - game.state.balance == 4000, "flight A moved for $4,000")
	_move(Vector2(get_viewport().get_visible_rect().size.x - 60.0, get_viewport().get_visible_rect().size.y * 0.5))
	await _frames(4)
	await shoot.call("u4d-7-flight-moved")
	# 7. Flight B to bays 48-49, the same way.
	game.hud.toasts.clear()
	_click(game.camera.world_to_screen(_l_cell(38.6, 3)))
	await _frames(3)
	btn = game.find_child("InfoMoveFlightButton", true, false) as Button
	if btn != null:
		_click(btn.get_global_rect().get_center())
	await _frames(3)
	game.hud.toasts.clear()
	while game.sim.people_on_flight(b2.id) > 0 and waited < 5 * 3600:
		game.run_ticks(1)
		waited += 1
	_hw_mouse(game.camera.world_to_screen(_l_cell(49.0, 3)))
	await _frames(4)
	checks["preview_b"] = {"valid": game.view.preview.target_valid(), "tip": game.hud.cursor_tip_text()}
	_click(game.camera.world_to_screen(_l_cell(49.0, 3)))
	await _frames(4)
	_expect(game.state.get_room(b2.id).bay == 48, "flight B moved: %s" % [checks["preview_b"]])
	# 8. The shaft is built where it was blocked.
	game.hud.toasts.clear()
	game.set_tool("lift")
	top = await _u4_lift_drag(_l_cell(37.5, 0), _l_cell(37.5, 4))
	checks["shaft_preview_after"] = _l_preview()
	_hw_mouse(top, false)
	await _frames(4)
	var shaft := game.state.shaft_at(37, 2)
	_expect(shaft != null and shaft.bay == 36 and shaft.height == 5, "the shaft at bays 36-38, G-4 is built")
	game.set_tool(Hud.TOOL_SELECT)
	_move(Vector2(get_viewport().get_visible_rect().size.x - 60.0, get_viewport().get_visible_rect().size.y * 0.5))
	await _frames(4)
	await shoot.call("u4d-8-shaft-built-in-the-freed-column")
	# 9. People use the moved flight; every tick verifies; nobody is lost.
	var people := game.sim.people.size()
	var abandoned := game.sim.book.abandoned
	var problems: Array = []
	var used := 0
	for i in 1800:
		game.run_ticks(1)
		if game.sim.people_on_flight(a.id) > 0:
			used += 1
		var pr := game.sim.verify()
		if not pr.is_empty() and problems.is_empty():
			problems = Array(pr)
	checks["after_move"] = {"verify_problems": problems, "people_before": people, "people_after": game.sim.people.size(),
		"abandoned_delta": game.sim.book.abandoned - abandoned, "ticks_with_someone_on_moved_flight": used}
	_expect(problems.is_empty(), "verify clean after the moves: %s" % [problems])
	_expect(game.sim.people.size() == people, "nobody lost")
	frame.call()
	game.camera.set_zoom_level(1.2)
	game.camera.zoom = Vector2.ONE * 1.2
	game.camera.centre_on(Vector2(14.0 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 1.6))
	await _frames(6)
	await shoot.call("u4d-9-people-use-the-moved-flight")
	# Ten seconds at 1x for the clip (under --write-movie: real game speed, one frame = 1/30 s).
	game.set_speed(SimClock.Speed.NORMAL)
	await _frames(300)
	game.set_speed(SimClock.Speed.PAUSED)
	var pr2 := game.sim.verify()
	_expect(pr2.is_empty(), "verify clean after the clip: %s" % [pr2])
	checks["undo_count"] = game.history.undo_count()
	_write_json("u4d-move%s.json" % _suffix(), {"checks": checks, "shots": shots,
		"state_sha256": SaveCodec.encode(game.state, 1, game.sim).sha256_text()})


# --- U4c: zoom comparison (James 8055239643) ------------------------------------------------------

## The same busy tower (64 bays, G–29/B3, 564 people, 6 lifts, 4 of them through occupied rooms),
## from the same saved moment (day 2, 08:00, the morning rush), drawn at wide, mid and close zoom.
## Each view runs the same number of frames with the same simulation ticks per frame (the chosen
## speed at the frame cap), so the simulation work is identical and only the drawing differs; the
## three runs must end byte-identical. Per view: frame time, simulation time per frame, render CPU
## and GPU time, draw calls and canvas items per frame, per-core CPU load (/proc/stat) and any
## temperature and fan sensors Linux exposes (read only, local). Short views with idle rests
## between them; nothing leaves the machine. Writes zoom-compare.json. Created By Shane BlackbuRn
func _zoom_compare() -> void:
	await _start_new_game()
	if not people_style.is_empty():
		_expect(SettingsStore.PEOPLE_STYLES.has(people_style), "known people style '%s'" % people_style)
		game.settings.people_style = people_style
		game._apply_settings()
		var want_sprites := people_style == SettingsStore.PEOPLE_MAKEHUMAN
		_expect((game.view.sim_layer.sprites != null) == want_sprites,
				"people style '%s' is in effect (MakeHuman atlases installed: %s)" % [people_style, game.view.sim_layer.sprites != null])
		if (game.view.sim_layer.sprites != null) != want_sprites:
			return
	var fps := bench_max_fps if bench_max_fps > 0 else 60
	var speed_ticks := {1: 30, 3: 90, 10: 300}.get(zoom_speed, 30) as int
	var frames := maxi(int(seconds * fps), 1)
	var s := _zoom_tower()
	if s == null:
		return
	var sim := TowerSim.new(s)
	sim.stage_full_occupancy()
	sim.run(sim.day_start(2) + (8 * 3600 if qa_at < 0 else qa_at) - sim.now())
	var text := SaveCodec.encode(s, 1, sim)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bench_vsync else DisplayServer.VSYNC_DISABLED)
	var vp_rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	var area := game.hud.world_rect()
	var views := [
		["wide", clampf(minf(area.size.x / (64.0 * WorldGrid.BAY_W), area.size.y / (34.0 * WorldGrid.FLOOR_H)), CameraController.MIN_ZOOM, 1.0), Vector2(32.0, 13.0)],
		["mid", 1.0, Vector2(24.0, 4.0) if qa_at < 0 else Vector2(24.0, 14.5)],
		["close", 2.5, Vector2(25.5, 0.6) if qa_at < 0 else Vector2(25.5, 14.5)],
	]
	var results: Array = []
	var hashes: PackedStringArray = []
	for v: Array in views:
		var res := SaveCodec.decode(text, game.rules)
		_expect(res.ok, "the saved moment loads: %s" % res.error)
		if not res.ok:
			return
		game._begin_play(res.state, res.sim)
		game.close_all_modals()
		game.set_speed(SimClock.Speed.PAUSED)
		game.camera.set_zoom_level(v[1])
		game.camera.zoom = Vector2.ONE * float(v[1])
		game.camera.centre_on(Vector2(v[2].x * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * v[2].y))
		Engine.max_fps = fps
		# Idle rest (paused, still drawing): lets the previous view's heat settle; not measured.
		var rest_until := Time.get_ticks_msec() + int(zoom_rest * 1000.0)
		while Time.get_ticks_msec() < rest_until:
			await get_tree().process_frame
		await _frames(10)
		var cpu0 := _proc_stat()
		var sensors0 := _sensors()
		var frame_ms := PackedFloat32Array()
		var sim_ms := PackedFloat32Array()
		var r_cpu := PackedFloat32Array()
		var r_gpu := PackedFloat32Array()
		var calls := PackedFloat32Array()
		var items := PackedFloat32Array()
		var done := 0
		var last := Time.get_ticks_usec()
		for k in frames:
			var due := int(floor(float(k + 1) * speed_ticks / fps)) - done
			var t0 := Time.get_ticks_usec()
			game.run_ticks(due)
			done += due
			sim_ms.append((Time.get_ticks_usec() - t0) / 1000.0)
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			frame_ms.append((now - last) / 1000.0)
			last = now
			r_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu())
			r_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp_rid))
			calls.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			items.append(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
		var cpu1 := _proc_stat()
		var sensors1 := _sensors()
		var h := SaveCodec.encode(game.state, 1, game.sim).sha256_text()
		hashes.append(h)
		await _shot("zoom-compare-%s" % v[0])
		var rec := {"view": v[0], "zoom": snappedf(float(v[1]), 0.001), "frames": frames, "ticks": done,
			"frame_ms": _stats(frame_ms), "sim_ms_per_frame": _stats(sim_ms), "render_cpu_ms": _stats(r_cpu),
			"render_gpu_ms": _stats(r_gpu), "draw_calls": _stats(calls), "canvas_items": _stats(items),
			"cpu_busy_per_core": _cpu_busy(cpu0, cpu1), "sensors_start": sensors0, "sensors_end": sensors1,
			"people_drawn_last_frame": game.view.sim_layer.drawn_people, "end_state_sha256": h,
			"people_style": game.settings.people_style, "sprites_drawn_last_frame": game.view.sim_layer.drawn_sprites,
			"sprite_tiers_last_frame": game.view.sim_layer.sprite_tiers.duplicate(),
			"max_sprite_magnification_last_frame": snappedf(game.view.sim_layer.max_sprite_magnification, 0.001),
			"population": game.sim.people.size()}
		results.append(rec)
		var f: Dictionary = rec["frame_ms"]
		print("ZOOM %s zoom=%.2f frames=%d ticks=%d frame_ms avg=%.2f p95=%.2f | sim_ms avg=%.2f | render_cpu avg=%.2f gpu avg=%.2f | draw_calls avg=%.0f items avg=%.0f | cpu busy %s" % [
			v[0], v[1], frames, done, f["avg"], f["p95"], (rec["sim_ms_per_frame"] as Dictionary)["avg"],
			(rec["render_cpu_ms"] as Dictionary)["avg"], (rec["render_gpu_ms"] as Dictionary)["avg"],
			(rec["draw_calls"] as Dictionary)["avg"], (rec["canvas_items"] as Dictionary)["avg"], rec["cpu_busy_per_core"]])
	_expect(hashes.size() == 3 and hashes[0] == hashes[1] and hashes[1] == hashes[2],
			"the simulation ends identical at every zoom: %s" % [hashes])
	_write_json("zoom-compare%s.json" % _suffix(), {"environment": _display_environment(), "speed": zoom_speed,
		"office_floors": office_floors, "people_style": game.settings.people_style,
		"ticks_per_second": speed_ticks, "max_fps": fps, "vsync_requested": "on" if bench_vsync else "off",
		"seconds_per_view": seconds, "rest_seconds": zoom_rest, "start": "day 2 08:00", "start_state_sha256": text.sha256_text(),
		"views": results, "identical_simulation": hashes.size() == 3 and hashes[0] == hashes[1] and hashes[1] == hashes[2]})


## The zoom-comparison tower (restore_room: every geometry rule still applies).
func _zoom_tower() -> TowerState:
	var r := game.rules
	var s := TowerState.new(r)
	var n := 1
	var add := func(t: String, bay: int, f: int, h: int, id: int) -> bool:
		return s.restore_room(RoomInstance.new(id, t, bay, f, r.get_type(t).width_bays, h)).is_ok()
	var ok := true
	for spec: Array in [[0, 33], [57, 33]]:
		ok = add.call("lift", spec[0], -3, spec[1], n) and ok
		n += 1
	for b in range(3, 52, 6):
		ok = add.call("lobby", b, 0, 1, n) and ok
		n += 1
	for f in range(1, 30):
		var t := "office" if f <= office_floors else "apartment"
		var w := r.get_type(t).width_bays
		for b in range(3, 3 + (48 / w) * w, w):
			ok = add.call(t, b, f, 1, n) and ok
			n += 1
	for f in range(-1, -4, -1):
		for b in range(3, 52, 6):
			ok = add.call("cafe", b, f, 1, n) and ok
			n += 1
	for b in [12, 24, 36, 48]:
		ok = add.call("lift", b, -3, 33, n) and ok
		n += 1
	s.restore_counters(r.starting_balance, 0, 0, n)
	_expect(ok and s.verify_integrity().is_empty(), "zoom tower builds: %s" % [s.verify_integrity()])
	return s if ok else null


## Per-core cumulative jiffies from /proc/stat: name -> [busy, total]. Empty off Linux.
func _proc_stat() -> Dictionary:
	var out := {}
	var f := FileAccess.open("/proc/stat", FileAccess.READ)
	if f == null:
		return out
	while not f.eof_reached():
		var line := f.get_line()
		if not line.begins_with("cpu"):
			continue
		var parts := line.split(" ", false)
		var total := 0
		for i in range(1, parts.size()):
			total += parts[i].to_int()
		var idle := parts[4].to_int() + (parts[5].to_int() if parts.size() > 5 else 0)
		out[parts[0]] = [total - idle, total]
	return out


func _cpu_busy(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := {}
	for k: String in b:
		if a.has(k):
			var dt := int(b[k][1]) - int(a[k][1])
			out[k] = snappedf(100.0 * (int(b[k][0]) - int(a[k][0])) / dt, 0.1) if dt > 0 else 0.0
	return out


## Temperatures (°C) and fan speeds (rpm) that Linux exposes, read only: thermal zones and hwmon.
func _sensors() -> Dictionary:
	var out := {}
	for i in 16:
		var base := "/sys/class/thermal/thermal_zone%d" % i
		var t: Variant = _read_int(base + "/temp")
		if t == null:
			continue
		out["zone%d_%s_C" % [i, _read_line(base + "/type")]] = snappedf(int(t) / 1000.0, 0.1)
	for i in 16:
		var base := "/sys/class/hwmon/hwmon%d" % i
		var name := _read_line(base + "/name")
		if name == "":
			continue
		for j in range(1, 9):
			var t: Variant = _read_int("%s/temp%d_input" % [base, j])
			if t != null:
				out["%s_temp%d_C" % [name, j]] = snappedf(int(t) / 1000.0, 0.1)
			var fan: Variant = _read_int("%s/fan%d_input" % [base, j])
			if fan != null:
				out["%s_fan%d_rpm" % [name, j]] = int(fan)
	return out


func _read_line(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return "" if f == null else f.get_line().strip_edges()


func _read_int(path: String) -> Variant:
	var line := _read_line(path)
	return line.to_int() if line.is_valid_int() else null


# --- numbered lift shafts (docs/SHAFT-FLOOR-NUMBERS.md) ------------------------------------------

## The people tower (14 storeys with --qa-capital >= 5000000, else 6) with its lift extended to B2,
## so the numbers run B2, B1, G, 1... Stills (or, with `movie`, footage of the moving car) by day
## and night at close, normal and far zoom. Drawing only: the simulation is checked consistent.
func _shaft_numbers(movie: bool) -> void:
	var lift := await _people_setup()
	if lift == null:
		return
	var r := game.resize_lift(lift.id, -2, lift.height + 2)
	_expect(r != null and r.is_ok(), "Lift extended down to B2: %s" % (r.message if r != null else "no result"))
	lift = game.state.get_room(lift.id)
	game.hud.toasts.clear()
	var car: LiftCar = game.sim.cars.get(lift.id)
	_expect(car != null, "The extended lift has its car")
	if car == null:
		return
	var top := lift.top_floor()
	var area := game.hud.world_rect()
	var whole := minf(1.0, area.size.y / ((top + 4) * WorldGrid.FLOOR_H))
	_move(Vector2(5, 5))
	if movie:
		var per := seconds if seconds > 0.0 else 10.0
		var segs: Array = []
		# [what, time of day, zoom, follow the car?, speed]
		for seg: Array in [["morning, close-up following the car", 8 * 3600 + 5 * 60, 2.0, true, SimClock.Speed.NORMAL],
				["morning, normal zoom", 8 * 3600 + 20 * 60, 0.9, false, SimClock.Speed.NORMAL],
				["evening, whole shaft at 3x", 17 * 3600 + 10 * 60, whole, false, SimClock.Speed.FAST],
				["night, close-up following the car", 22 * 3600 + 40 * 60, 2.0, true, SimClock.Speed.NORMAL]]:
			game.set_speed(SimClock.Speed.PAUSED)
			var target := game.sim.day_start(game.sim.day() + (1 if game.state.clock.seconds % SimClock.SECONDS_PER_DAY > int(seg[1]) else 0)) + int(seg[1])
			game.run_ticks(maxi(target - game.state.clock.seconds, 0))
			var f0 := Engine.get_frames_drawn()
			var t0 := game.state.clock.seconds
			game.set_speed(int(seg[4]))
			for i in int(per * 30):
				var fl: float = game.view.sim_layer.car_view(car).x if seg[3] else (top - 2) * 0.5
				_frame_world(29.5, fl + 0.5, float(seg[2]))
				await _frames(1)
			segs.append({"what": seg[0], "start_frame": f0, "end_frame": Engine.get_frames_drawn(), "start_tick": t0, "end_tick": game.state.clock.seconds})
		game.set_speed(SimClock.Speed.PAUSED)
		_write_json("shaft-numbers-movie%s.json" % _suffix(), {"segments": segs})
	else:
		# [file, time of day, zoom, floor to centre (-99: the car's)]
		for shot: Array in [["15a-shaft-day-normal", 9 * 3600 + 40 * 60, 0.9, 3.0],
				["15b-shaft-day-close", 9 * 3600 + 41 * 60, 2.3, -99.0],
				["15c-shaft-basements-close", 9 * 3600 + 42 * 60, 1.6, -0.6],
				["15d-shaft-day-far", 9 * 3600 + 43 * 60, whole, (top - 2) * 0.5],
				["15e-shaft-night-normal", 22 * 3600 + 30 * 60, 0.9, 3.0],
				["15f-shaft-night-close", 22 * 3600 + 31 * 60, 2.3, -99.0],
				["15g-shaft-night-far", 22 * 3600 + 32 * 60, whole, (top - 2) * 0.5]]:
			var target := game.sim.day_start(game.sim.day()) + int(shot[1])
			if target < game.state.clock.seconds:
				target += SimClock.SECONDS_PER_DAY
			game.run_ticks(target - game.state.clock.seconds)
			var fl: float = game.view.sim_layer.car_view(car).x + 0.5 if shot[3] == -99.0 else float(shot[3])
			_frame_world(29.5, fl, float(shot[2]))
			await _frames(20)
			await _shot(shot[0])
	_expect(game.sim.verify().is_empty(), "Simulation consistent: %s" % [game.sim.verify()])


# --- RL1 room life (docs/ROOM-LIFE-INVESTIGATION.md §3) -----------------------------------------

## What the painter drew in the last frame: people in rooms, lying asleep and typing (0 for the
## last two in builds before RL1, which draw neither).
func _rl1_counts() -> Dictionary:
	var layer := game.view.sim_layer
	var lying: Variant = layer.get("drawn_lying")
	var typing: Variant = layer.get("drawn_typing")
	return {"drawn_in_rooms": layer.drawn_in_rooms, "drawn_lying": 0 if lying == null else lying,
		"drawn_typing": 0 if typing == null else typing, "drawn_people": layer.drawn_people}


func _rl1_shot(file_name: String) -> Dictionary:
	var rec := await _p32_shot(file_name)
	rec["rl1"] = _rl1_counts()
	return rec


## RL1 review captures (day 2 to day 3 of the p2-queue tower, everyone moved in on their own):
## flats in the evening, at bedtime, asleep, waking, at breakfast and by day; offices at work; at
## close, normal and far zoom. The movie mode films 10x through the evening and the morning, a 1x
## close-up of bedtime and a 3x close-up of an office.
func _rl1(movie: bool) -> void:
	var tower := await _p32_tower()
	if not tower["ok"]:
		return
	var label := _provisional_label("RL1 room life review capture · presentation only · cafés on interim hours until P3.4")
	var whole := func() -> void: _frame_world(31.0, 5.0, minf(0.42, minf(0.9 * game.hud.world_rect().size.y / (12.5 * WorldGrid.FLOOR_H), 0.95 * game.hud.world_rect().size.x / (64.0 * WorldGrid.BAY_W))))
	if movie:
		var segs: Array = []
		# [what, day, time of day, frame (bay, floor, zoom), speed, frames at 30 fps]
		for seg: Array in [
				["10x: flats from evening to after midnight", 2, 21 * 3600 + 20 * 60, Vector3(7.0, 4.0, 1.15), SimClock.Speed.FASTEST, 1200],
				["1x: one flat at bedtime", 2, 22 * 3600 + 30 * 60, Vector3(6.0, 4.5, 2.4), SimClock.Speed.NORMAL, 600],
				["10x: flats waking and leaving", 3, 5 * 3600 + 40 * 60, Vector3(7.0, 4.0, 1.15), SimClock.Speed.FASTEST, 720],
				["3x: an office at work", 3, 10 * 3600, Vector3(25.0, 4.5, 2.2), SimClock.Speed.FAST, 600]]:
			game.set_speed(SimClock.Speed.PAUSED)
			_p32_to(seg[1], seg[2])
			var fr: Vector3 = seg[3]
			_frame_world(fr.x, fr.y, fr.z)
			_move(Vector2(5, 5))
			await _frames(3)
			var f0 := Engine.get_frames_drawn()
			var t0 := game.state.clock.seconds
			game.set_speed(seg[4])
			await _frames(seg[5])
			game.set_speed(SimClock.Speed.PAUSED)
			segs.append({"what": seg[0], "start_frame": f0, "end_frame": Engine.get_frames_drawn(), "start_tick": t0, "end_tick": game.state.clock.seconds})
		_p32_audit()
		label.queue_free()
		_expect(game.sim.verify().is_empty(), "Simulation consistent after the capture")
		_write_json("rl1-movie%s.json" % _suffix(), {"build_state_sha256": tower["build_hash"], "segments": segs})
		return
	var shots: Array = []
	# [file, day, time of day, frame (bay, floor, zoom) or null for the whole tower]
	for t: Array in [
			["rl1-01-flats-2130-evening", 2, 21 * 3600 + 1800, Vector3(7.0, 4.0, 1.15)],
			["rl1-02-flat-close-2130-evening", 2, 21 * 3600 + 1800, Vector3(6.0, 4.5, 2.4)],
			["rl1-03-flats-2250-bedtime", 2, 22 * 3600 + 50 * 60, Vector3(7.0, 4.0, 1.15)],
			["rl1-04-flat-close-2250-bedtime", 2, 22 * 3600 + 50 * 60, Vector3(6.0, 4.5, 2.4)],
			["rl1-05-flats-0100-asleep", 3, 3600, Vector3(7.0, 4.0, 1.15)],
			["rl1-06-flat-close-0100-asleep", 3, 3600, Vector3(6.0, 4.5, 2.4)],
			["rl1-07-tower-0100-far", 3, 3600, null],
			["rl1-08-flat-close-0620-waking", 3, 6 * 3600 + 20 * 60, Vector3(6.0, 4.5, 2.4)],
			["rl1-09-flats-0730-breakfast", 3, 7 * 3600 + 1800, Vector3(7.0, 4.0, 1.15)],
			["rl1-10-offices-1000-work", 3, 10 * 3600, Vector3(36.0, 4.0, 1.1)],
			["rl1-11-office-close-1000-typing", 3, 10 * 3600, Vector3(25.0, 4.5, 2.4)],
			["rl1-12-flat-close-1330-home-by-day", 3, 13 * 3600 + 1800, Vector3(6.0, 4.5, 2.4)],
			["rl1-13-offices-1500-work", 3, 15 * 3600, Vector3(36.0, 4.0, 1.1)],
			["rl1-14-tower-2130-far", 3, 21 * 3600 + 1800, null]]:
		_p32_to(t[1], t[2])
		if t[3] == null:
			whole.call()
		else:
			var fr: Vector3 = t[3]
			_frame_world(fr.x, fr.y, fr.z)
		await _frames(4)
		shots.append(await _rl1_shot(t[0]))
	# Paused: nothing moves.
	game.set_speed(SimClock.Speed.PAUSED)
	_frame_world(6.0, 4.5, 2.4)
	await _frames(4)
	var before := JSON.stringify(game.view.sim_layer.people_layout())
	await _frames(30)
	_expect(JSON.stringify(game.view.sim_layer.people_layout()) == before, "Paused: everyone in the rooms holds still")
	label.queue_free()
	_expect(game.sim.verify().is_empty(), "Simulation consistent at the end: %s" % [game.sim.verify()])
	_write_json("rl1-life%s.json" % _suffix(), {"build_state_sha256": tower["build_hash"],
		"built_by_mouse": tower["built"], "planned": tower["planned"], "shots": shots,
		"note": "Provisional artwork. Presentation only: activity is a pure function of person, place and time (no save or simulation change). Café lighting follows the interim visitor window until P3.4.",
		"verify": Array(game.sim.verify())})


## Follow Person (approved 8211901247): following Shano. Stills in the people tower (riding a
## lift, the chip and the panel's Stop following) and the two-building street tower (on the
## pavement; after his day, "has left the building"). The movie follows him through the street
## tower's lunch time at 3x. Classic people.
func _follow_person(movie: bool) -> void:
	var shots: Array = []
	if movie:
		await _start_new_game()
		game._begin_play(_street_tower())
		game.set_speed(SimClock.Speed.PAUSED)
		game.settings.people_style = SettingsStore.PEOPLE_CLASSIC
		game._apply_settings()
		game.sim.stage_full_occupancy()
		game.close_all_modals()
		game.hud.toasts.clear()
		game.run_ticks(game.sim.day_start(1) + 11 * 3600 - game.sim.now())
		var f := game.sim.founder()
		_expect(f != null, "Shano is in at 11:00")
		if f == null:
			return
		_frame_world(10.0, 1.0, 1.4)
		game.select_person(f.id)
		_expect(game.start_following(f.id) == "", "following Shano")
		await _frames(60)
		var f0 := Engine.get_frames_drawn()
		var t0 := game.state.clock.seconds
		var g := game
		var seen := {}
		var count := func(_t: int) -> void:
			var p := g.sim.founder()
			if p != null:
				seen["street" if g.sim.on_street(p) and not g.sim.network.is_walkable(p.floor, p.x) else Person.State.keys()[p.state]] = true
		game.sim.ticked.connect(count)
		var far := 0
		var drawn := 0
		game.set_speed(SimClock.Speed.FAST)
		for i in 75 * 30:
			await get_tree().process_frame
			var feet: Variant = game.view.sim_layer.people_layout().get(f.id, null)
			if feet != null and game.sim.founder() != null:
				drawn += 1
				var aim: Vector2 = (feet as Vector2) + Vector2(0, -game.view.sim_layer.look(game.sim.founder()).height * 0.5)
				if game.camera.view_world_rect().get_center().distance_to(aim) > 40.0:
					far += 1
		game.set_speed(SimClock.Speed.PAUSED)
		game.sim.ticked.disconnect(count)
		_write_json("follow-person-movie%s.json" % _suffix(), {"start_frame": f0, "end_frame": Engine.get_frames_drawn(),
			"start_tick": t0, "end_tick": game.state.clock.seconds, "speed": "3x", "people_style": "classic",
			"founder_seen": seen.keys(), "frames_founder_drawn": drawn, "frames_view_more_than_40px_off": far,
			"still_following": game.follow.is_following(), "verify": Array(game.sim.verify())})
		_expect(game.follow.is_following(), "still following at the end")
		return
	# 1) People tower: Shano riding a lift, followed.
	await _people_setup()
	game.settings.people_style = SettingsStore.PEOPLE_CLASSIC
	game._apply_settings()
	var riding := _tick_until(func() -> bool:
		var p := game.sim.founder()
		return p != null and p.state == Person.State.RIDING, 2 * SimClock.SECONDS_PER_DAY)
	_expect(riding, "Shano rides a lift within two days")
	if riding:
		var f := game.sim.founder()
		_frame_world(20.0, 2.0, 1.3)
		game.select_person(f.id)
		_expect(game.start_following(f.id) == "", "following Shano")
		await _frames(90) # paused: the view glides to him and stays
		var feet: Variant = game.view.sim_layer.people_layout().get(f.id, null)
		var off := game.camera.view_world_rect().get_center().distance_to((feet as Vector2) + Vector2(0, -game.view.sim_layer.look(f).height * 0.5)) if feet != null else -1.0
		_expect(off >= 0.0 and off < 1.0, "the view is on him in the lift (%.1f px)" % off)
		if out_dir != "":
			await _shot("follow-person-1-lift")
		shots.append({"file": "follow-person-1-lift", "tick": game.sim.now(), "chip": _chip(), "off_px": off,
			"panel_button": (game.find_child("PersonFollowButton", true, false) as Button).text})
	# 2) Street tower: on the pavement between the buildings, then gone home (a fresh tower in
	# the same game session).
	game._begin_play(_street_tower())
	game.set_speed(SimClock.Speed.PAUSED)
	game.settings.people_style = SettingsStore.PEOPLE_CLASSIC
	game._apply_settings()
	game.sim.stage_full_occupancy()
	game.close_all_modals()
	game.hud.toasts.clear()
	var out := _tick_until(func() -> bool:
		var p := game.sim.founder()
		return p != null and game.sim.on_street(p) and p.x >= MID_GAP.x and p.x <= MID_GAP.y, 2 * SimClock.SECONDS_PER_DAY)
	_expect(out, "Shano crosses between the buildings")
	if out:
		var f := game.sim.founder()
		var fid := f.id
		game.camera.set_zoom_level(1.6)
		game.camera.zoom = Vector2(1.6, 1.6)
		game.select_person(fid)
		_expect(game.start_following(fid) == "", "following Shano")
		await _frames(90)
		if out_dir != "":
			await _shot("follow-person-2-pavement")
		shots.append({"file": "follow-person-2-pavement", "tick": game.sim.now(), "chip": _chip()})
		var home := _tick_until(func() -> bool: return game.sim.founder() == null, SimClock.SECONDS_PER_DAY)
		_expect(home, "Shano goes home")
		await _frames(30)
		if out_dir != "":
			await _shot("follow-person-3-left-building")
		shots.append({"file": "follow-person-3-left-building", "tick": game.sim.now(), "chip": _chip(),
			"still_following": game.follow.person_id == fid})
		_expect(_chip().contains("has left the building"), "the chip says he has left: %s" % _chip())
	_write_json("follow-person%s.json" % _suffix(), {"shots": shots, "verify": Array(game.sim.verify())})
	_expect(game.sim.verify().is_empty(), "Simulation consistent: %s" % [game.sim.verify()])


func _chip() -> String:
	var chip := game.find_child("FollowChip", true, false) as Control
	return (game.find_child("FollowChipLabel", true, false) as Label).text if chip != null and chip.visible else ""


## IS3 (docs/INTERIOR-STAIRS-PROPOSAL.md §5): lobbies 0-41, offices at bays 4-35 on floors 1-3, a
## lift G-1 at bays 30-32 (floors 2 and 3 are reached only by the interior flights). Stills (Classic people): the stair preview through two offices with the
## retrofit fee and what each keeps; a refusal beside the shaft naming what each office would keep;
## the flight built and in use at 10:00, offices re-laid around it; the same at 02:00 (dark rooms,
## flight never dimmed). JSON: tips, prices, save format, consistency. Movie: 08:00 onwards at 3x
## with how many people were filmed on the interior flights.
func _interior_stairs_tower() -> TowerState:
	var rules := GameRules.load_default()
	rules.starting_balance = 5_000_000
	var state := TowerState.new(rules)
	state.restore_counters(rules.starting_balance, 0, 0, 1)
	for b in range(0, 42, 6):
		_expect(state.build("lobby", b, 0).is_ok(), "lobby %d" % b)
	for f in [1, 2, 3]:
		for b in range(4, 36, 8):
			_expect(state.build("office", b, f).is_ok(), "office %d/%d" % [b, f])
	_expect(state.build("lift", 30, 0, 2).is_ok(), "lift G-1: floors 2 and 3 are reached by the interior flights")
	return state


func _interior_stairs(movie: bool) -> void:
	await _start_new_game()
	game._begin_play(_interior_stairs_tower())
	game.set_speed(SimClock.Speed.PAUSED)
	game.settings.people_style = SettingsStore.PEOPLE_CLASSIC
	game._apply_settings()
	game.close_all_modals()
	game.hud.toasts.clear()
	_frame_world(20.0, 2.0, 1.1)
	await _frames(5)
	var out := {}
	if not movie:
		game.set_tool("stairs")
		_move(game.camera.world_to_screen(Vector2(13.0 * WorldGrid.BAY_W, -1.5 * WorldGrid.FLOOR_H)))
		await _frames(3)
		out["preview_valid"] = game.view.preview.target_valid()
		out["preview_tip"] = game.hud.cursor_tip_text()
		_expect(out["preview_valid"], "the preview through two offices is green")
		await _shot("interior-stairs-1-preview")
		_move(game.camera.world_to_screen(Vector2(34.0 * WorldGrid.BAY_W, -1.5 * WorldGrid.FLOOR_H)))
		await _frames(3)
		out["refused_valid"] = game.view.preview.target_valid()
		out["refused_tip"] = game.hud.cursor_tip_text()
		_expect(not out["refused_valid"], "beside the shaft it is refused")
		await _shot("interior-stairs-2-refused")
		game.set_tool(Hud.TOOL_SELECT)
	var balance := game.state.balance
	var a := game.build_at("stairs", 12, 1)
	var b := game.build_at("stairs", 22, 2)
	_expect(a.is_ok() and b.is_ok(), "both interior flights built: %s / %s" % [a.message, b.message])
	out["charged"] = balance - game.state.balance
	out["format"] = SaveCodec.version_for(game.state, game.sim)
	game.hud.toasts.clear()
	game.view.preview.hide_preview()
	game.hud.hide_cursor_tip()
	await _frames(150) # let the build effect (scaffold) finish before any still
	game.sim.stage_full_occupancy()
	var ids := [game.state.stairs_at(12, 1).id, game.state.stairs_at(22, 2).id]
	var climbers := {}
	var g := game
	var count := func(_t: int) -> void:
		for p: Person in g.sim.people.values():
			if p.state == Person.State.ON_STAIRS and p.current_leg() != null and p.current_leg().link_id in ids:
				climbers[p.id] = true
	game.sim.ticked.connect(count)
	if movie:
		game.run_ticks(game.sim.day_start(1) + 8 * 3600 - game.sim.now())
		await _frames(30)
		var f0 := Engine.get_frames_drawn()
		game.set_speed(SimClock.Speed.FAST)
		for i in 60 * 30:
			await get_tree().process_frame
		game.set_speed(SimClock.Speed.PAUSED)
		out["start_frame"] = f0
		out["end_frame"] = Engine.get_frames_drawn()
		out["speed"] = "3x"
	else:
		game.run_ticks(game.sim.day_start(1) + 10 * 3600 - game.sim.now())
		game.view.refresh_lighting()
		await _shot("interior-stairs-3-built-1000")
		game.run_ticks(game.sim.day_start(2) + 2 * 3600 - game.sim.now())
		game.view.refresh_lighting()
		await _shot("interior-stairs-4-night-0200")
		var office := game.state.base_at(14, 1)
		var lay := game.view.visual(office.id).room_layout
		out["office_relaid"] = lay != null and not lay.compact
	game.sim.ticked.disconnect(count)
	out["people_on_interior_flights"] = climbers.size()
	out["people_style"] = "classic"
	out["verify"] = Array(game.sim.verify())
	out["integrity"] = Array(game.state.verify_integrity())
	_expect(climbers.size() > 0, "people used the interior flights")
	_expect(out["verify"].is_empty() and out["integrity"].is_empty(), "consistent")
	_write_json("interior-stairs%s%s.json" % ["-movie" if movie else "", _suffix()], out)
