## Application controller: owns the simulation state, history and persistence, connects them
## to the view and the HUD, and routes player input. Rendering and UI never mutate the
## simulation directly; every change goes through this controller and TowerState's rules.
class_name GameController
extends Node

enum Mode { MENU, PLAYING, FATAL }

## Optional overrides (used by automated tests to isolate files from real player data).
static var save_dir_override: String = ""
static var settings_path_override: String = ""
## B1: folder of the private sprite-people atlases (tests point this at a fixture or a missing folder).
static var people_atlas_dir_override: String = ""
## FS1 tests: where to look for Shano's own sprite set instead of the usual places.
static var founder_atlas_dir_override: String = ""
var _founder_sprites: SpritePeople = null
var _founder_dir_loaded: String = "-"
var _people_sprites: SpritePeople = null
var _people_dir_loaded: String = ""

var rules: GameRules
var settings := SettingsStore.new()
## Tests and QA: the folder to import earlier towers from (PKG2), instead of the standalone profile.
static var import_source_override := ""
## Tests and QA (PKG3c): how the game is installed, the runner for pkexec and dpkg-query, and what
## Restart Now does. Unset in the real game.
static var update_install_override: InstallInfo = null
static var update_runner_override: Callable = Callable()
static var restart_override: Callable = Callable()
var store: SaveStore
var state: TowerState
var history := ConstructionHistory.new()
var mode: Mode = Mode.MENU
## The people and lift simulation of the tower being played (null in the main menu).
var sim: TowerSim
## B3.1: today's lift waits, observed from `sim` (never saved; started afresh with each simulation).
var transport_stats: TransportStats
## Game speed, and the speed to return to when unpausing.
var speed: SimClock.Speed = SimClock.Speed.NORMAL
var _resume_speed: SimClock.Speed = SimClock.Speed.NORMAL
## Fraction of a tick carried between frames (display pacing only; never saved).
var _carry: float = 0.0
## Frames in which the per-frame tick cap made the game run slower than requested.
var slowed_frames: int = 0
var _info_refresh: float = 0.0

var world: Node2D
var view: TowerView
var camera: CameraController
var backdrop: Backdrop
var ui_layer: CanvasLayer
var hud: Hud
var modal_host: Control
var hover_tip: HoverTip

var current_tool: String = Hud.TOOL_SELECT
## The room shown in the inspector. Selecting a room deselects any person (F2/N2).
var selected_room_id: int = -1:
	set(v):
		selected_room_id = v
		if v != -1:
			_set_person(0)
## F2/N2: the person shown in the inspector (0 = none). Never both a room and a person.
var selected_person_id: int = 0
## The selected person's name when last shown, for the panel once they have left the tower.
var _selected_person_name: String = ""
## sim.identity_revision when the game was last saved or loaded: a rename is an unsaved change.
var saved_identity_revision: int = 0
## The save slot the open tower was last saved to or loaded from (0 = never): shown in the top bar
## and marked in the Save and Load dialogs (owner report 8146982663).
var current_slot: int = 0
var saved_revision: int = 0
## Game clock at the last save or load (time passing is progress that a save would keep).
var saved_clock: int = 0
var _right_down: bool = false
var _right_press_pos: Vector2 = Vector2.ZERO
var _right_dragged: bool = false
## U1 left-button panning: in the Select tool a press that moves past PAN_THRESHOLD pans and a
## still press inspects (on release); with Space held, a left drag pans in any tool.
const PAN_THRESHOLD := 6.0
var _left_down: bool = false
var _left_press_pos: Vector2 = Vector2.ZERO
var _left_panning: bool = false
var _space_down: bool = false
## Space was used as a pan modifier while held, so its release does not toggle pause.
var _space_used: bool = false
var _cursor_shape: int = Input.CURSOR_ARROW
## U2: the lift whose end handle is being dragged (-1: none) and which end.
var _handle_room: int = -1
var _handle_end: int = ShaftResizePlan.End.TOP
## Last pointer position seen by the handle drag (re-planned each frame as the camera moves).
var _handle_pointer: Vector2 = Vector2.ZERO
## Where the handle was pressed (screen), and whether the pointer has since moved deliberately
## (beyond PAN_THRESHOLD). Until it has, the plan is "no change" (James 8026574033).
var _handle_press: Vector2 = Vector2.ZERO
var _handle_intent: bool = false
## World-y distance from the press point to the nearest point of the grabbed end floor: a press
## on the grab margin outside that floor is treated as a press on its edge, so it never adds or
## removes a floor by itself.
var _handle_offset: float = 0.0

## Lift-shaft end handles and their resize preview (drawn by the tower view).
var shaft_handles: ShaftHandles:
	get:
		return view.shaft_handles
## Lift shaft drag: the floor where the left button went down, or NO_DRAG.
const NO_DRAG := -(1 << 30)
var _lift_anchor_floor: int = NO_DRAG
var _lift_anchor_bay: int = 0
var _main_menu: Dialogs.MainMenu = null
## U4d: the stair flight being moved (-1 = none). While set, the pointer previews its new place.
var moving_flight_id: int = -1
var _flight_check_key: Array = []
var _flight_check: ActionResult = null


func _ready() -> void:
	InputSetup.ensure_actions()
	get_tree().set_auto_accept_quit(false)
	# `-- --system-report`: print the system report (for hardware testing scripts) and quit.
	if OS.get_cmdline_user_args().has("--system-report"):
		print(SystemReport.build())
		get_tree().quit.call_deferred()
		return
	# `-- --save-info=FILE [--save-info=FILE ...]`: describe save files (read only) and quit. Used
	# by the package's save scripts, which run it with a throwaway data folder.
	var infos: PackedStringArray = []
	var checks: PackedStringArray = []
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--save-info="):
			infos.append(a.trim_prefix("--save-info="))
		elif a.begins_with("--check-save="):
			checks.append(a.trim_prefix("--check-save="))
	# `-- --check-save=FILE`: the updater's one-line verdict from the real loader (read only;
	# SAFE-UPDATES-DESIGN §6.3). Exit status 0 when every file is openable, 1 otherwise.
	if not checks.is_empty():
		var check_rules := GameRules.load_default()
		var all_ok := true
		for f: String in checks:
			var line := SaveSummary.check_line(f, check_rules)
			all_ok = all_ok and line.begins_with("RBSB-CHECK-SAVE ok ")
			print(line)
		get_tree().quit.call_deferred(0 if all_ok else 1)
		return
	if not infos.is_empty():
		var info_rules := GameRules.load_default()
		for f: String in infos:
			print(SaveSummary.describe(f, info_rules))
		get_tree().quit.call_deferred()
		return
	var qa := QaDriver.requested_scenario()
	if qa != "":
		# Each QA process gets its own folders so parallel runs never share files.
		var run_dir := "user://qa_runs/%d" % OS.get_process_id()
		save_dir_override = run_dir.path_join("saves")
		settings_path_override = run_dir.path_join("settings.cfg")
		_clear_dir(save_dir_override)
		DirAccess.make_dir_recursive_absolute(run_dir)
	if settings_path_override != "":
		settings.path = settings_path_override
	settings.default_people_style = default_people_style(OS.has_feature("editor"), _sprite_people() != null)
	settings.default_interior_style = default_interior_style(OS.has_feature("editor"), is_dev_build())
	settings.load_settings()
	# The project starts windowed, so a fullscreen window at this point can only come from the
	# engine's --fullscreen/-f option (Godot consumes engine options, so they are not visible in
	# OS.get_cmdline_args()). That request wins for this session; it is not written to the
	# settings file unless the player later changes a setting.
	if started_fullscreen(DisplayServer.window_get_mode()):
		settings.fullscreen = true
	rules = GameRules.load_default()
	_build_scene()
	if not rules.is_valid():
		_fatal("The game rules could not be loaded:\n" + "\n".join(rules.errors))
		return
	store = SaveStore.new(rules, save_dir_override if save_dir_override != "" else SaveStore.DEFAULT_DIR)
	hud.setup(rules)
	_connect_hud()
	_apply_settings()
	show_main_menu()
	if qa != "":
		var driver := QaDriver.new()
		driver.name = "QaDriver"
		driver.game = self
		add_child(driver)


static func _clear_dir(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f: String in d.get_files():
		d.remove(f)


func _build_scene() -> void:
	get_window().min_size = Vector2i(1024, 720)
	_fit_window_to_screen()
	backdrop = Backdrop.new()
	add_child(backdrop)
	world = Node2D.new()
	world.name = "World"
	add_child(world)
	view = TowerView.new()
	view.name = "TowerView"
	world.add_child(view)
	camera = CameraController.new()
	camera.name = "Camera"
	world.add_child(camera)
	camera.make_current()
	view.camera = camera
	camera.panned.connect(func() -> void: stop_following())
	backdrop.camera = camera
	backdrop.time_source = func() -> int: return state.clock.seconds if state != null else 12 * 3600
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)
	var root := Control.new()
	root.name = "UiRoot"
	root.theme = UiTheme.build()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_layer.add_child(root)
	hud = Hud.new()
	hud.name = "Hud"
	root.add_child(hud)
	# The camera frames the tower in the HUD's view area (the whole window when the HUD is hidden).
	camera.view_source = func() -> Rect2:
		return hud.world_rect() if hud.is_visible_in_tree() else Rect2()
	modal_host = Control.new()
	modal_host.name = "Modals"
	modal_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(modal_host)
	hover_tip = HoverTip.new()
	root.add_child(hover_tip) # last child: drawn above the HUD and dialogs


## Shrinks the default window if it is larger than the screen's usable area (small laptops),
## keeping at least the supported minimum size, and centres it.
func _fit_window_to_screen() -> void:
	if DisplayServer.get_name() == "headless" or QaDriver.requested_scenario() != "":
		return
	var w := get_window()
	if w.mode != Window.MODE_WINDOWED:
		return
	var usable := DisplayServer.screen_get_usable_rect(w.current_screen)
	if usable.size.x <= 0 or usable.size.y <= 0:
		return
	var target := Vector2i(mini(w.size.x, int(usable.size.x * 0.92)), mini(w.size.y, int(usable.size.y * 0.92)))
	target = target.max(w.min_size)
	if target != w.size:
		w.size = target
		w.position = usable.position + (usable.size - target) / 2


func _connect_hud() -> void:
	hud.tool_selected.connect(set_tool)
	hud.undo_pressed.connect(undo)
	hud.redo_pressed.connect(redo)
	hud.save_pressed.connect(open_save_dialog)
	hud.menu_pressed.connect(open_pause_menu)
	hud.finances_pressed.connect(open_finances)
	hud.find_pressed.connect(open_find_dialog)
	hud.follow_toggled.connect(func(pid: int) -> void:
		if follow.person_id == pid:
			stop_following()
		else:
			var why := start_following(pid)
			if why != "":
				hud.toast(why, ToastStack.Kind.WARNING))
	hud.follow_stop_pressed.connect(func() -> void: stop_following())
	hud.person_rename_requested.connect(func(pid: int, text: String) -> void: rename_person(pid, text))
	hud.select_room_pressed.connect(func(room_id: int) -> void:
		if state != null and state.get_room(room_id) != null:
			selected_room_id = room_id
			_show_selected_info())
	hud.demolish_selected_pressed.connect(func() -> void:
		if selected_room_id != -1:
			demolish_room(selected_room_id))
	hud.lift_resize_pressed.connect(func(room_id: int, new_bottom: int, new_height: int) -> void:
		resize_lift(room_id, new_bottom, new_height))
	hud.move_flight_pressed.connect(begin_flight_move)
	hud.floor_service_pressed.connect(func(room_id: int, floor: int, serve: bool) -> void:
		set_floor_service(room_id, floor, serve))
	hud.speed_selected.connect(func(s: int) -> void: set_speed(s as SimClock.Speed))


# --- game lifecycle ---------------------------------------------------------------------------

func show_main_menu() -> void:
	mode = Mode.MENU
	close_all_modals()
	hud.visible = false
	view.preview.hide_preview()
	view.ground.building_mode = false
	_bind_state(ShowcaseLayout.build(rules), false)
	camera.input_enabled = false
	camera.configure(WorldGrid.plot_rect(rules.plot_width, rules.floor_count, rules.basement_floors))
	camera.position = Vector2(rules.plot_width * WorldGrid.BAY_W * 0.5, -WorldGrid.FLOOR_H * 4.5)
	camera.set_zoom_level(0.9)
	_main_menu = Dialogs.MainMenu.new(_has_any_save(), import_source() != "")
	_main_menu.import_profile.connect(open_import_dialog)
	_main_menu.updates.connect(open_updates_dialog)
	_main_menu.new_game.connect(start_new_game)
	_main_menu.load_game.connect(open_load_dialog)
	_main_menu.settings.connect(open_settings)
	_main_menu.controls.connect(open_help)
	_main_menu.about.connect(open_about)
	_main_menu.quit.connect(request_quit)
	_main_menu.open_in(modal_host)


func start_new_game() -> void:
	_confirm_discard(func() -> void:
		var fresh := TowerState.new(rules)
		_begin_play(fresh)
		set_speed(SimClock.Speed.NORMAL)
		hud.toast("New game: %s starting capital. Build a Lobby on the ground floor first." % Money.format(rules.starting_balance), ToastStack.Kind.INFO))


## `p_sim`: the simulation restored from a save, or null to start the people afresh.
func _begin_play(p_state: TowerState, p_sim: TowerSim = null) -> void:
	close_all_modals()
	_main_menu = null
	history.clear()
	current_slot = 0 # a loaded tower gets its slot from load_from_slot, right after this
	hud.set_slot(current_slot)
	_bind_state(p_state, true, p_sim)
	saved_revision = state.revision
	saved_clock = state.clock.seconds
	saved_identity_revision = sim.identity_revision if sim != null else 0
	_carry = 0.0
	mode = Mode.PLAYING
	hud.visible = true
	camera.input_enabled = true
	camera.configure(WorldGrid.plot_rect(rules.plot_width, rules.floor_count, rules.basement_floors))
	selected_room_id = -1
	_set_person(0)
	set_tool(Hud.TOOL_SELECT)
	_refresh_hud()


func _bind_state(p_state: TowerState, playing: bool, p_sim: TowerSim = null) -> void:
	_handle_room = -1 # a handle drag never carries over to another tower
	stop_following() # following never carries over to another tower
	if state != null and state.changed.is_connected(_on_state_changed):
		state.changed.disconnect(_on_state_changed)
	state = p_state
	view.effects_enabled = playing
	view.bind(state)
	sim = (p_sim if p_sim != null else TowerSim.new(state)) if playing else null
	if transport_stats != null:
		transport_stats.detach()
	transport_stats = TransportStats.new(sim) if sim != null else null
	if sim != null:
		sim.day_closed.connect(_on_day_closed)
		sim.tenants_left.connect(_on_tenants_left)
	view.bind_sim(sim)
	# U4d: a flight moves (or a move is undone or redone) only while nobody is on it.
	history.flight_guard = sim.people_on_flight if sim != null else Callable()
	moving_flight_id = -1
	if playing:
		state.changed.connect(_on_state_changed)


## Midnight: a short summary of the day just closed (the full accounts are in Finances).
func _on_day_closed(report: Dictionary) -> void:
	var net := int(report["income_booked"]) - int(report["expenses_booked"])
	var text := "Day %d closed: income %s, costs %s, net %s." % [int(report["day"]),
			Money.format(int(report["income_booked"])), Money.format(int(report["expenses_booked"])), Money.format_signed(net)]
	if int(report["move_ins"]) > 0:
		text += " %d new tenant%s." % [int(report["move_ins"]), "" if int(report["move_ins"]) == 1 else "s"]
	hud.toast(text, ToastStack.Kind.SUCCESS if net >= 0 else ToastStack.Kind.WARNING)
	if int(report["unpaid"]) > 0:
		hud.toast("Not enough money to pay %s of the day's running costs." % Money.format(int(report["unpaid"])), ToastStack.Kind.ERROR)


func _on_tenants_left(room_id: int) -> void:
	var r := state.get_room(room_id)
	if r == null:
		return
	hud.toast("The tenants of the %s on %s moved out: nobody could reach it for a whole day." % [
			rules.get_type(r.type_id).display_name, Floors.describe(r.floor_index)],
			ToastStack.Kind.WARNING)


func _on_state_changed() -> void:
	if sim != null:
		sim.ensure_synced()
	if selected_room_id != -1 and state.get_room(selected_room_id) == null:
		selected_room_id = -1
		set_tool(current_tool)
	_refresh_hud()


## True when building, or time passing in a tower that has rooms, has changed the game since
## it was last saved or loaded. (Time passing over an empty plot is nothing worth saving.)
func is_unsaved() -> bool:
	if mode != Mode.PLAYING or state == null:
		return false
	return state.revision != saved_revision or (state.clock.seconds != saved_clock and state.room_count() > 0) \
			or (sim != null and sim.identity_revision != saved_identity_revision)


func _refresh_hud() -> void:
	if mode != Mode.PLAYING:
		return
	hud.update_money(state)
	hud.set_history(history.can_undo(), history.can_redo())
	hud.set_unsaved(is_unsaved())
	if selected_room_id != -1 or selected_person_id != 0:
		_show_selected_info()


func _show_selected_info() -> void:
	if selected_person_id != 0:
		_show_person_info()
		return
	var room := state.get_room(selected_room_id)
	if room != null:
		hud.show_room_info(state, room, RoomStatus.describe(sim, room))


# --- people (F2/N2) ---------------------------------------------------------------------------

func _set_person(pid: int) -> void:
	selected_person_id = pid
	if view != null and view.sim_layer != null:
		view.sim_layer.selected_person_id = pid


## Shows a person in the inspector (deselecting any room).
func select_person(pid: int) -> void:
	if sim == null or not sim.people.has(pid):
		return
	selected_room_id = -1
	_set_person(pid)
	_show_person_info()


func _show_person_info() -> void:
	var p: Person = sim.people.get(selected_person_id) if sim != null else null
	if p == null:
		# Visitors and Shano leave at the end of their day; their record goes with them.
		hud.show_info(_selected_person_name if _selected_person_name != "" else "Nobody selected",
				"%s has left the building." % (_selected_person_name if _selected_person_name != "" else "This person"), false)
		_set_person(0)
		return
	_selected_person_name = sim.person_name(p)
	hud.show_person_info(sim, state, p)


## Names (or with "" un-names) a worker or resident. Returns "" or why the name was refused;
## the simulation enforces the rules (Shano's name is permanent, "Shano" is reserved).
func rename_person(pid: int, text: String) -> String:
	if sim == null:
		return "There is no tower open."
	var err := sim.set_person_name(pid, text)
	if pid == selected_person_id and hud.shown_person_id == pid:
		hud.set_person_name_result(err, sim.names.get(pid, ""))
		_show_person_info()
	if err == "":
		hud.set_unsaved(is_unsaved())
	return err


## Centres the view on a person drawn in the tower, close enough to see them, selects them and
## highlights them for a few seconds. Returns false if they are not drawn anywhere right now.
func focus_person(pid: int) -> bool:
	if sim == null or not sim.people.has(pid):
		return false
	var feet: Variant = view.sim_layer.people_layout().get(pid, null)
	if feet == null:
		return false
	if follow.is_following() and follow.person_id != pid:
		stop_following() # the view goes to someone else
	if camera.target_zoom() < FOCUS_ZOOM:
		camera.set_zoom_level(FOCUS_ZOOM)
		camera.zoom = Vector2(FOCUS_ZOOM, FOCUS_ZOOM) # no easing: the found person is shown at once
	var p: Person = sim.people[pid]
	camera.centre_on((feet as Vector2) + Vector2(0, -view.sim_layer.look(p).height * 0.5))
	select_person(pid)
	view.sim_layer.highlight(pid)
	return true


# --- Follow Person (approved 8211901247; docs/FOLLOW-PERSON-PROPOSAL.md) ----------------------
# Presentation only: nothing here is read by the simulation or written to a save.

## Who the view follows, and how it eases to them.
var follow: CameraFollow = CameraFollow.new()
## Find's "Follow the person I choose" tick, remembered while the game runs.
var find_follows: bool = false
var _follow_name: String = ""
var _follow_sim: TowerSim = null


## Starts keeping the view on person `pid` (by id, so a rename changes nothing). The zoom is
## kept. Returns "" or why not.
func start_following(pid: int) -> String:
	if sim == null:
		return "There is no tower open."
	var p: Person = sim.people.get(pid)
	if p == null:
		return "That person is not in the tower."
	follow.start(pid)
	_follow_sim = sim
	_follow_name = sim.person_name(p)
	_update_follow(0.0)
	return ""


## Stops following, with a short `message` when it was not the player's own doing. The view
## stays where it is.
func stop_following(message: String = "") -> void:
	if not follow.is_following():
		return
	follow.stop()
	_follow_sim = null
	hud.set_following(0, "")
	if message != "":
		hud.toast(message, ToastStack.Kind.INFO)


## Each frame: eases the view to the followed person's drawn position, holds it while they are
## not drawn, and stops when they are no longer part of the tower.
func _update_follow(delta: float) -> void:
	if not follow.is_following():
		return
	if sim == null or sim != _follow_sim:
		stop_following()
		return
	var pid := follow.person_id
	var p: Person = sim.people.get(pid)
	if p == null and pid != sim.founder_id:
		# Their room was demolished, or a visitor went home: they are not coming back.
		stop_following("%s is no longer in the tower; following stopped." % _follow_name)
		return
	var target: Variant = null
	var text := ""
	if p == null or p.state == Person.State.AWAY:
		# Off site (Shano and workers after their day): hold where they were last shown.
		text = "%s has left the building" % _follow_name
	else:
		_follow_name = sim.person_name(p)
		var feet: Variant = view.sim_layer.people_layout().get(pid, null)
		if feet != null:
			target = (feet as Vector2) + Vector2(0, -view.sim_layer.look(p).height * 0.5)
			text = "Following %s" % _follow_name
		else:
			text = "Following %s (not shown at the moment)" % _follow_name
	hud.set_following(pid, text)
	if target == null:
		follow.step(null, Vector2.ZERO, delta)
		return
	var centre := camera.view_world_rect().get_center()
	var next := follow.step(target, centre, delta)
	if next.distance_squared_to(centre) > 0.0001:
		camera.centre_on(next)


## The zoom Find brings the view to at least (people drawn in detail).
const FOCUS_ZOOM := 1.0


## "Find Shano": "" when he is shown, else why he cannot be (never creates him).
func show_founder() -> String:
	if sim == null:
		return "There is no tower open."
	var f := sim.founder()
	if f == null:
		return sim.founder_absence_reason()
	if not focus_person(f.id):
		return "Shano is in the building but cannot be shown at this moment. Try again in a second."
	return ""


func open_find_dialog() -> void:
	if mode != Mode.PLAYING or has_modal() or sim == null:
		return
	view.preview.hide_preview()
	hud.hide_cursor_tip()
	var dialog := Dialogs.FindDialog.new(sim, state, _find_founder, func(pid: int) -> void:
		if find_follows:
			focus_person(pid) # at once if they are drawn; following then holds or eases from there
			var why := start_following(pid)
			if why != "":
				hud.toast(why, ToastStack.Kind.WARNING)
			else:
				select_person(pid)
		elif not focus_person(pid):
			hud.toast("%s cannot be shown right now." % (sim.person_name(sim.people[pid]) if sim.people.has(pid) else "That person"),
					ToastStack.Kind.WARNING))
	dialog.set_follow_choice(find_follows, func(on: bool) -> void: find_follows = on)
	dialog.open_in(modal_host)


## Find Shano: shows him, and follows him when Find's "Follow" tick is on.
func _find_founder() -> String:
	var why := show_founder()
	if why == "" and find_follows:
		why = start_following(sim.founder_id)
	return why


# --- time -------------------------------------------------------------------------------------

func set_speed(s: SimClock.Speed) -> void:
	speed = s
	if s != SimClock.Speed.PAUSED:
		_resume_speed = s
	hud.set_speed(s)


func toggle_pause() -> void:
	set_speed(_resume_speed if speed == SimClock.Speed.PAUSED else SimClock.Speed.PAUSED)


func change_speed(step: int) -> void:
	var order: Array[SimClock.Speed] = [SimClock.Speed.PAUSED, SimClock.Speed.NORMAL, SimClock.Speed.FAST, SimClock.Speed.FASTEST]
	set_speed(order[clampi(order.find(speed) + step, 0, order.size() - 1)])


## Advances the game by `real_delta` real seconds at the current speed. Time stands still while
## a dialog is open. Returns the number of simulation ticks run.
func advance_time(real_delta: float) -> int:
	if mode != Mode.PLAYING or sim == null or has_modal():
		return 0
	var step := SimClock.ticks_for(real_delta, speed, _carry)
	var ticks: int = step[0]
	_carry = step[1]
	if step[2]:
		slowed_frames += 1
	for i in ticks:
		sim.tick()
	view.sim_layer.alpha = _carry
	return ticks


## Runs exactly `ticks` simulation ticks now, whatever the speed (tests and QA scenarios).
func run_ticks(ticks: int) -> void:
	for i in ticks:
		sim.tick()


# --- tools and actions ------------------------------------------------------------------------

func set_tool(tool_id: String) -> void:
	if tool_id != Hud.TOOL_SELECT and tool_id != Hud.TOOL_DEMOLISH and not rules.has_type(tool_id):
		return
	current_tool = tool_id
	if tool_id != Hud.TOOL_SELECT:
		selected_room_id = -1
		_set_person(0)
	hud.set_active_tool(tool_id)
	if tool_id == Hud.TOOL_SELECT and selected_room_id != -1 and state.get_room(selected_room_id) != null:
		_show_selected_info()
	view.ground.building_mode = rules.has_type(tool_id)
	view.preview.hide_preview()
	_lift_anchor_floor = NO_DRAG
	_cancel_shaft_drag("")
	if moving_flight_id != -1:
		cancel_flight_move()
	if tool_id != Hud.TOOL_SELECT:
		view.shaft_handles.hide_handles()


## Builds a room or transport. `height` 0 means the type's default (rooms 1, stairs 2, lift 2).
func build_at(type_id: String, bay: int, floor_index: int, height: int = 0) -> ActionResult:
	var result := history.build(state, type_id, bay, floor_index, height)
	hud.toast(result.message, ToastStack.Kind.SUCCESS if result.is_ok() else ToastStack.Kind.ERROR)
	_refresh_hud() # after the history entry exists, so Undo/Redo show it
	return result


func demolish_room(room_id: int) -> ActionResult:
	var result := history.demolish(state, room_id)
	hud.toast(result.message, ToastStack.Kind.SUCCESS if result.is_ok() else ToastStack.Kind.ERROR)
	_refresh_hud() # after the history entry exists, so Undo/Redo show it
	return result


## Extends or shortens a lift shaft to span `new_bottom` over `new_height` storeys (undoable).
func resize_lift(room_id: int, new_bottom: int, new_height: int) -> ActionResult:
	var result := history.resize(state, room_id, new_bottom, new_height)
	hud.toast(result.message, ToastStack.Kind.SUCCESS if result.is_ok() else ToastStack.Kind.ERROR)
	_refresh_hud() # after the history entry exists, so Undo/Redo show it (and the inspector)
	return result


## B3.3: makes lift shaft `room_id` stop at (`serve`) or pass `floor`, as one undoable step. Free.
func set_floor_service(room_id: int, floor: int, serve: bool) -> ActionResult:
	var result := history.set_floor_service(state, room_id, floor, serve)
	hud.toast(result.message, ToastStack.Kind.SUCCESS if result.is_ok() else ToastStack.Kind.ERROR)
	_refresh_hud() # after the history entry exists, so Undo/Redo show it (and the inspector)
	return result


# --- U4d: moving a stair flight ------------------------------------------------------------------

## Starts moving the flight: the pointer previews its new place on the same floors until a click
## moves it, or Esc, a right click or another tool cancels (nothing is charged until then).
func begin_flight_move(room_id: int) -> void:
	var room := state.get_room(room_id) if state != null else null
	if room == null or not rules.get_type(room.type_id).is_stairs():
		return
	if current_tool != Hud.TOOL_SELECT:
		set_tool(Hud.TOOL_SELECT)
	moving_flight_id = room_id
	selected_room_id = room_id
	_flight_check_key = []
	view.shaft_handles.hide_handles()
	hud.toast("Move the flight: click a new place on floors %s–%s (%s). Esc cancels." % [
			Floors.label(room.floor_index), Floors.label(room.top_floor()), "from " + Money.format(rules.stair_move_fee)], ToastStack.Kind.INFO)


func cancel_flight_move(message: String = "Moving the flight cancelled. Nothing was charged.") -> void:
	if moving_flight_id == -1:
		return
	moving_flight_id = -1
	_flight_check_key = []
	view.preview.hide_preview()
	hud.hide_cursor_tip()
	if message != "":
		hud.toast(message, ToastStack.Kind.INFO)


func is_moving_flight() -> bool:
	return moving_flight_id != -1


## The left bay a 2-bay flight would start at under the pointer.
func flight_bay_at(world_pos: Vector2) -> int:
	var room := state.get_room(moving_flight_id)
	return WorldGrid.placement_bay(world_pos, room.width if room != null else 2)


## Moves the flight through the history (undoable). A refusal keeps the move open so another
## place can be tried; success ends it and keeps the flight selected.
func move_flight(room_id: int, new_bay: int) -> ActionResult:
	var result := history.move_stairs(state, room_id, new_bay)
	hud.toast(result.message, ToastStack.Kind.SUCCESS if result.is_ok() else ToastStack.Kind.ERROR)
	_refresh_hud() # after the history entry exists, so Undo/Redo show it
	if result.is_ok():
		moving_flight_id = -1
		_flight_check_key = []
		view.preview.hide_preview()
		selected_room_id = room_id
		_show_selected_info()
	return result


func _preview_flight_move(screen_pos: Vector2, world_pos: Vector2) -> void:
	var room := state.get_room(moving_flight_id)
	if room == null:
		cancel_flight_move("")
		return
	var bay := flight_bay_at(world_pos)
	var key := [moving_flight_id, bay, state.revision]
	if key != _flight_check_key:
		_flight_check_key = key
		_flight_check = state.check_move_stairs(moving_flight_id, bay) if bay != room.bay else null
	var busy := sim.people_on_flight(moving_flight_id) if sim != null else 0
	var t := rules.get_type(room.type_id)
	var target := RoomInstance.new(room.id, room.type_id, bay, room.floor_index, room.width, room.height)
	var fee := state.move_stairs_fee(target)
	var through := state.rooms_crossed_by(target, TowerState._only(room.id))
	var in_way: Array[Rect2] = []
	var ok := _flight_check != null and _flight_check.is_ok() and busy == 0
	var lines: PackedStringArray = []
	if _flight_check == null:
		lines.append("The flight stands here now. Move the pointer to a new place on floors %s–%s." % [
				Floors.label(room.floor_index), Floors.label(room.top_floor())])
	else:
		for r: RoomInstance in _flight_check.blockers:
			in_way.append(WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height))
		for r: RoomInstance in _flight_check.rooms:
			in_way.append(WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height))
		lines.append("Move %s to bays %d–%d (floors %s–%s)  %s" % [t.display_name, bay, bay + room.width - 1,
				Floors.label(room.floor_index), Floors.label(room.top_floor()), Money.format(-fee)])
		if not _flight_check.is_ok():
			lines.append(_flight_check.message)
		elif busy == 0:
			if not through.is_empty():
				lines.append(_stairs_through_lines(through))
			lines.append("Balance after: %s" % Money.format(state.balance - fee))
			lines.append("Everyone who can reach a room now still can; routes re-plan.")
		else:
			lines.append("This place is fine, but nothing moves while the flight is in use.")
	if busy > 0:
		lines.append("%d %s on or crossing the stairs: try again when the flight is clear." % [busy, "person is" if busy == 1 else "people are"])
	view.preview.show_build(room.type_id, bay, room.floor_index, room.width, ok, room.height, in_way)
	hud.show_cursor_tip(screen_pos, "\n".join(lines), ok)


## IS2: the rooms a flight passes through, each with what it keeps, and the retrofit fee.
func _stairs_through_lines(crossed: Array[RoomInstance]) -> String:
	var lines: PackedStringArray = ["Passes through (+%s retrofit each):" % Money.format(rules.stair_retrofit_fee)]
	for r: RoomInstance in crossed:
		lines.append("  %s, floor %s: %s" % [rules.get_type(r.type_id).display_name, Floors.label(r.floor_index), state.keeps_text(r)])
	return "\n".join(lines)


## The lift span chosen by dragging from `anchor_floor` to `current_floor`: Vector2i(bottom, height).
## A click without dragging gives the shortest shaft, rising from the clicked floor.
static func lift_span(anchor_floor: int, current_floor: int, min_height: int) -> Vector2i:
	if anchor_floor == current_floor:
		return Vector2i(anchor_floor, min_height)
	var bottom := mini(anchor_floor, current_floor)
	return Vector2i(bottom, absi(current_floor - anchor_floor) + 1)


## Where the current build tool would place at a world position: Vector3i(bay, bottom floor, height).
## The world rectangle covering every room of a group (a connected lobby is one row of sections).
static func _group_rect(group: Array[RoomInstance]) -> Rect2:
	var rect := Rect2()
	for i in group.size():
		var r := group[i]
		var rr := WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height)
		rect = rr if i == 0 else rect.merge(rr)
	return rect


## The build-preview line for a lobby section that would join an existing connected lobby.
func _lobby_join_hint(type_id: String, bay: int, floor_index: int, width: int) -> String:
	if type_id != TowerState.LOBBY_TYPE:
		return ""
	var left := state.base_at(bay - 1, floor_index) # through any shaft standing on the edge bay (U3)
	var right := state.base_at(bay + width, floor_index)
	var lg: Array[RoomInstance] = []
	var rg: Array[RoomInstance] = []
	if left != null and left.type_id == TowerState.LOBBY_TYPE and left.end_bay() == bay:
		lg = state.lobby_group(left.id)
	if right != null and right.type_id == TowerState.LOBBY_TYPE and right.bay == bay + width:
		rg = state.lobby_group(right.id)
	if lg.is_empty() and rg.is_empty():
		return ""
	var first := lg[0].bay if not lg.is_empty() else bay
	var last := rg[rg.size() - 1].end_bay() - 1 if not rg.is_empty() else bay + width - 1
	if not lg.is_empty() and not rg.is_empty():
		return "Joins the lobbies at bays %d–%d and %d–%d into one (bays %d–%d)" % [
				first, lg[lg.size() - 1].end_bay() - 1, rg[0].bay, last, first, last]
	var g := lg if not lg.is_empty() else rg
	return "Joins the lobby at bays %d–%d (now bays %d–%d)" % [g[0].bay, g[g.size() - 1].end_bay() - 1, first, last]


func _placement_at(t: RoomType, world_pos: Vector2) -> Vector3i:
	var cell := WorldGrid.cell_at(world_pos)
	if t.is_lift() and _lift_anchor_floor != NO_DRAG:
		var span := lift_span(_lift_anchor_floor, cell.y, t.min_height)
		return Vector3i(_lift_anchor_bay, span.x, span.y)
	return Vector3i(WorldGrid.placement_bay(world_pos, t.width_bays), cell.y, t.default_height())


func undo() -> void:
	if mode != Mode.PLAYING:
		return
	var r := history.undo(state)
	hud.toast(r.message, ToastStack.Kind.INFO if r.is_ok() else ToastStack.Kind.WARNING)
	_refresh_hud()


func redo() -> void:
	if mode != Mode.PLAYING:
		return
	var r := history.redo(state)
	hud.toast(r.message, ToastStack.Kind.INFO if r.is_ok() else ToastStack.Kind.WARNING)
	_refresh_hud()


## Opens the accounts (time stands still while it is open, like any dialog).
func open_finances() -> void:
	if mode != Mode.PLAYING or has_modal():
		return
	FinancesDialog.new(state, sim, transport_stats).open_in(modal_host)


# --- saving and loading -----------------------------------------------------------------------

func _has_any_save() -> bool:
	for slot in range(1, SaveStore.SLOT_COUNT + 1):
		if FileAccess.file_exists(store.slot_path(slot)) or FileAccess.file_exists(store.backup_path(slot)):
			return true
	return false


func _slot_infos() -> Array[SaveStore.SlotInfo]:
	var infos: Array[SaveStore.SlotInfo] = []
	for slot in range(1, SaveStore.SLOT_COUNT + 1):
		infos.append(store.info(slot))
	return infos


func open_save_dialog() -> void:
	if mode != Mode.PLAYING:
		return
	var d := Dialogs.SaveLoadDialog.new(true, _slot_infos(), store.absolute_dir(), current_slot)
	d.slot_chosen.connect(func(slot: int, _backup: bool) -> void:
		if FileAccess.file_exists(store.slot_path(slot)):
			var c := Dialogs.ConfirmDialog.new("Overwrite slot %d?" % slot,
					"The current save in slot %d will be replaced. It is kept as this slot's backup, which replaces any older backup." % slot,
					"Overwrite")
			c.confirmed.connect(func() -> void: save_to_slot(slot, d))
			c.open_in(modal_host)
		else:
			save_to_slot(slot, d))
	d.open_in(modal_host)


func save_to_slot(slot: int, dialog: ModalDialog = null) -> bool:
	var result := store.save_slot(slot, state, sim)
	if result.ok:
		saved_revision = state.revision
		saved_clock = state.clock.seconds
		saved_identity_revision = sim.identity_revision if sim != null else 0
		current_slot = slot
		hud.set_slot(current_slot)
		if dialog != null:
			dialog.close()
		hud.toast("Game saved to slot %d." % slot, ToastStack.Kind.SUCCESS)
		_refresh_hud()
		return true
	Dialogs.MessageDialog.new("Save failed", result.error).open_in(modal_host)
	return false


# --- PKG2: import from an earlier standalone beta ----------------------------------------------

## The earlier betas' profile, or "" when this build isn't using the beta channel's own data folder.
func import_source() -> String:
	if import_source_override != "":
		return import_source_override
	return ProfileImport.default_source(OS.get_user_data_dir())


func _import_dest() -> String:
	return ProjectSettings.globalize_path(store.base_dir).get_base_dir()


## Settings are offered only when this game's settings file is the one in its data folder.
func _import_settings_possible(imp: ProfileImport, source: String) -> bool:
	var dest := _import_dest()
	return ProjectSettings.globalize_path(settings.path) == dest.path_join("settings.cfg") and imp.settings_importable(source, dest)


func open_import_dialog(source: String = "") -> void:
	if mode != Mode.MENU:
		return
	if source == "":
		source = import_source()
	var imp := ProfileImport.new(rules)
	var d := Dialogs.ImportDialog.new(InstallInfo.shown(source, OS.get_environment("HOME")), imp.scan(source),
			imp.free_slots(_import_dest()), _import_settings_possible(imp, source))
	d.import_requested.connect(func(choices: Dictionary, backups: Dictionary, with_settings: bool) -> void:
		var r := imp.run(source, _import_dest(), choices, with_settings, null, backups)
		if r.settings_imported:
			settings.load_settings()
			_apply_settings()
		d.close()
		show_main_menu()
		var home := OS.get_environment("HOME")
		if r.ok:
			var lines: PackedStringArray = []
			for v: Vector2i in r.imported:
				lines.append("Slot %d of the earlier beta is now slot %d." % [v.x, v.y])
			for v: Vector2i in r.imported_backups:
				lines.append("The backup of slot %d of the earlier beta (the save before its last) is now slot %d." % [v.x, v.y])
			if r.settings_imported:
				lines.append("Its settings were imported too.")
			lines.append("\nA backup of this game's saves from just before the import is in %s." % InstallInfo.shown(r.snapshot, home))
			Dialogs.MessageDialog.new("Import complete", "\n".join(lines)).open_in(modal_host)
		else:
			Dialogs.MessageDialog.new("Import not done", r.error).open_in(modal_host))
	d.choose_folder.connect(func() -> void:
		var fd := FileDialog.new()
		fd.file_mode = FileDialog.FILE_MODE_OPEN_DIR
		fd.access = FileDialog.ACCESS_FILESYSTEM
		fd.use_native_dialog = false
		fd.title = "Choose the folder that holds the earlier beta's \"saves\" folder"
		fd.current_dir = source if DirAccess.dir_exists_absolute(source) else OS.get_environment("HOME")
		fd.dir_selected.connect(func(dir: String) -> void:
			fd.queue_free()
			d.close()
			open_import_dialog(dir))
		fd.canceled.connect(fd.queue_free)
		modal_host.add_child(fd)
		fd.popup_centered_ratio(0.7))
	d.open_in(modal_host)


# --- updates (PKG3c) ----------------------------------------------------------------------------

func _install_info() -> InstallInfo:
	return update_install_override if update_install_override != null else InstallInfo.current()


func _deb_updater() -> DebUpdate:
	return DebUpdate.new(UpdaterIO.new(), update_runner_override)


## Updates: installed version and Install from File (enabled only in the set-up beta package).
func open_updates_dialog() -> void:
	var info := _install_info()
	var installed := _deb_updater().installed_version() if info.mode == InstallInfo.MODE_PACKAGE else ""
	var why := ""
	if info.mode != InstallInfo.MODE_PACKAGE:
		why = "Only the installed beta package (rbsb-tower-beta) can install updates. This copy runs from a folder: extract a newer archive instead."
	elif installed == "":
		why = "The package system does not report rbsb-tower-beta as installed, so updates cannot be installed from here."
	else:
		var t := DebUpdate.load_trust(info.install_dir)
		if not t.ok:
			why = t.error
	var version := str(ProjectSettings.get_setting("application/config/version", "unknown"))
	var d := Dialogs.UpdatesDialog.new(installed if installed != "" else version, BuildInfo.label(),
			"beta package (/opt/rbsb-tower-beta)" if info.mode == InstallInfo.MODE_PACKAGE else "folder copy", why == "", why)
	d.install_from_file.connect(func() -> void:
		var fd := FileDialog.new()
		fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		fd.access = FileDialog.ACCESS_FILESYSTEM
		fd.use_native_dialog = false
		fd.filters = PackedStringArray(["*.deb ; RBSB-Tower update package"])
		fd.title = "Choose the update's .deb file (its .manifest.json and .sig must be beside it)"
		var downloads := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
		fd.current_dir = downloads if downloads != "" and DirAccess.dir_exists_absolute(downloads) else OS.get_environment("HOME")
		fd.file_selected.connect(func(path: String) -> void:
			fd.queue_free()
			d.close()
			choose_update_file(path))
		fd.canceled.connect(fd.queue_free)
		modal_host.add_child(fd)
		fd.popup_centered_ratio(0.7))
	d.open_in(modal_host)


## Checks the chosen package (changes nothing), then describes what installing it will do.
func choose_update_file(path: String) -> void:
	var info := _install_info()
	var up := _deb_updater()
	var trust := DebUpdate.load_trust(info.install_dir)
	var plan := up.check(path, trust.value, up.installed_version()) if trust.ok else trust
	if not plan.ok:
		Dialogs.MessageDialog.new("Update not installed", plan.error).open_in(modal_host)
		return
	var lines: PackedStringArray = []
	for i: SaveStore.SlotInfo in _slot_infos():
		if i.exists:
			lines.append("   Slot %d: %s" % [i.slot, ("Day %s, %d rooms" % [i.game_time, i.room_count]) if i.valid else "cannot be read now (%s)" % i.error])
	var c := Dialogs.UpdateConfirmDialog.new(plan.value.manifest, plan.value.installed, plan.value.manifest.key_id, lines)
	c.install_requested.connect(func() -> void:
		c.close()
		_run_update(up, plan.value))
	c.open_in(modal_host)


## The install runs on a thread (the password prompt can wait as long as the player likes) while
## the game is paused behind a progress dialog with no buttons.
func _run_update(up: DebUpdate, plan: Dictionary) -> void:
	if mode == Mode.PLAYING:
		set_speed(SimClock.Speed.PAUSED)
	var unsaved := is_unsaved()
	var data_root := _import_dest()
	var progress := Dialogs.UpdateProgressDialog.new()
	progress.open_in(modal_host)
	var worker := Thread.new()
	worker.start(func() -> UpdaterResult: return up.install(plan, unsaved, data_root))
	while worker.is_alive():
		await get_tree().process_frame
	var r: UpdaterResult = worker.wait_to_finish()
	progress.close()
	if not r.ok:
		var extra := ""
		if r.info.get("snapshot", "") != "":
			extra = "\n\nA backup of your saves from just before this attempt is in %s." % InstallInfo.shown(r.info.snapshot, OS.get_environment("HOME"))
		Dialogs.MessageDialog.new("Update not installed", r.error + extra).open_in(modal_host)
		return
	var done := Dialogs.UpdateDoneDialog.new(r.value.version, InstallInfo.shown(r.value.snapshot, OS.get_environment("HOME")))
	done.restart_now.connect(restart_game)
	done.quit_now.connect(func() -> void:
		settings.save_settings()
		get_tree().quit())
	done.open_in(modal_host)


## Starts the installed game again and quits this one (its files were replaced by the update).
func restart_game() -> void:
	if restart_override.is_valid():
		restart_override.call()
		return
	settings.save_settings()
	SafeExec.spawn(DebUpdate.LAUNCHER, PackedStringArray())
	get_tree().quit()


func open_load_dialog() -> void:
	_confirm_discard(func() -> void:
		var d := Dialogs.SaveLoadDialog.new(false, _slot_infos(), store.absolute_dir(), current_slot)
		d.slot_chosen.connect(func(slot: int, use_backup: bool) -> void: load_from_slot(slot, use_backup))
		d.open_in(modal_host))


func load_from_slot(slot: int, use_backup: bool = false) -> bool:
	var result := store.load_slot(slot, use_backup)
	if not result.ok:
		var message := result.error
		if not use_backup and store.load_slot(slot, true).ok:
			message += "\n\nA backup of the previous save in this slot is available: choose \"Load backup\"."
		Dialogs.MessageDialog.new("Could not load the save", message).open_in(modal_host)
		return false
	_begin_play(result.state, result.sim)
	current_slot = slot
	hud.set_slot(current_slot)
	set_speed(SimClock.Speed.PAUSED)
	hud.toast("Loaded %s of slot %d. Paused: press Space or a speed button to carry on." % ["the backup" if use_backup else "the save", slot], ToastStack.Kind.SUCCESS)
	return true


# --- menus ------------------------------------------------------------------------------------

func open_pause_menu() -> void:
	if mode != Mode.PLAYING or has_modal():
		return
	view.preview.hide_preview()
	hud.hide_cursor_tip()
	var m := Dialogs.PauseMenu.new()
	m.resume.connect(m.close)
	m.save_game.connect(func() -> void:
		m.close()
		open_save_dialog())
	m.load_game.connect(func() -> void:
		m.close()
		open_load_dialog())
	m.settings.connect(open_settings)
	m.updates.connect(open_updates_dialog)
	m.controls.connect(open_help)
	m.about.connect(open_about)
	m.main_menu.connect(func() -> void: _confirm_discard(show_main_menu))
	m.quit.connect(request_quit)
	m.open_in(modal_host)


func open_settings() -> void:
	var sheet := _sprite_people()
	var d := Dialogs.SettingsDialog.new(settings, sheet != null, sheet.style_note() if sheet != null else SpritePeople.PLACEHOLDER_NOTE)
	d.changed.connect(func() -> void:
		_apply_settings()
		settings.save_settings())
	d.open_in(modal_host)


func open_help() -> void:
	Dialogs.HelpDialog.new().open_in(modal_host)


func open_about() -> void:
	var sheet := _sprite_people()
	Dialogs.AboutDialog.new(sheet.attribution() if sheet != null else "").open_in(modal_host)


func has_modal() -> bool:
	for c: Node in modal_host.get_children():
		if not c.is_queued_for_deletion():
			return true
	return false


func top_modal() -> ModalDialog:
	for i in range(modal_host.get_child_count() - 1, -1, -1):
		var c := modal_host.get_child(i)
		if not c.is_queued_for_deletion():
			return c as ModalDialog
	return null


func close_all_modals() -> void:
	for c: Node in modal_host.get_children():
		modal_host.remove_child(c)
		c.queue_free()


## Runs `action` immediately, or after the player confirms discarding unsaved changes.
func _confirm_discard(action: Callable) -> void:
	if not is_unsaved():
		action.call()
		return
	var c := Dialogs.ConfirmDialog.new("Discard unsaved changes?",
			"Your tower has changes that have not been saved. They will be lost.", "Discard changes", "Keep playing", true)
	c.confirmed.connect(action)
	c.open_in(modal_host)


func request_quit() -> void:
	_confirm_discard(func() -> void:
		settings.save_settings()
		get_tree().quit())


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		# The release may never arrive: a handle drag never survives losing focus.
		_cancel_shaft_drag("")
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if mode == Mode.FATAL or not is_unsaved():
			settings.save_settings()
			get_tree().quit()
		else:
			request_quit()


func _fatal(message: String) -> void:
	mode = Mode.FATAL
	hud.visible = false
	push_error(message)
	var d := Dialogs.MessageDialog.new("RBSB-Tower cannot start", message)
	d.escape_closes = false
	d.closed.connect(func() -> void: get_tree().quit(1))
	d.open_in(modal_host)


func _apply_settings() -> void:
	var want_full := settings.fullscreen
	var is_full := DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	if want_full != is_full and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if want_full else DisplayServer.WINDOW_MODE_WINDOWED)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if settings.vsync else DisplayServer.VSYNC_DISABLED)
	view.ground.show_grid = settings.show_grid
	hud.set_fps_visible(settings.show_fps)
	get_window().content_scale_factor = settings.ui_scale
	Engine.max_fps = settings.max_fps
	view.sim_layer.sprites = _sprite_people() if settings.people_style == SettingsStore.PEOPLE_MAKEHUMAN else null
	view.sim_layer.founder_sprites = _founder_sprite_set() if view.sim_layer.sprites != null else null
	view.set_interior_style(settings.interior_style)


## The people style used until the player picks one (owner decision 2026-12-30): MakeHuman in an
## exported build whose private sprite sets are installed and load (the private .deb or tarball),
## Classic everywhere else. Editor and test runs always start Classic, so tests read the same on
## every machine whether or not it holds the private sets.
static func default_people_style(is_editor: bool, sprites_installed: bool) -> String:
	return SettingsStore.PEOPLE_MAKEHUMAN if sprites_installed and not is_editor else SettingsStore.PEOPLE_CLASSIC


## Stage 3 integration (James 8302881646): the Interiors style used until the player picks one: the 2.5D interiors
## with side faces (B) in the private development build (is_dev_build), Classic everywhere else, the private beta
## packages included. Editor and test runs always start Classic, so existing tests read the same on every machine.
static func default_interior_style(is_editor: bool, dev_build: bool) -> String:
	return InteriorDepth.STYLE_B if dev_build and not is_editor else InteriorDepth.STYLE_CLASSIC


## The private development build: run with its own data folder (override.cfg beside the binary names one
## starting with DEV_DATA_PREFIX), so it never reads or writes the beta's or a portable build's saves.
const DEV_DATA_PREFIX := "RBSB-Tower-Dev"


static func is_dev_build() -> bool:
	return str(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")).begins_with(DEV_DATA_PREFIX)


## B1: the sprite-people atlases, loaded once per folder; null when not installed (Classic is used).
func _sprite_people() -> SpritePeople:
	var dirs: Array[String] = []
	if people_atlas_dir_override != "":
		dirs.append(people_atlas_dir_override)
	else:
		dirs = SpritePeople.candidate_dirs("" if OS.has_feature("editor") else OS.get_executable_path().get_base_dir())
	var key := ";".join(dirs)
	if key != _people_dir_loaded:
		_people_dir_loaded = key
		_people_sprites = SpritePeople.load_first(dirs)
	return _people_sprites


## FS1: Shano's private sprite set, loaded once per folder; null when not installed (he is
## then drawn as his Classic figure, never as a generic sprite).
func _founder_sprite_set() -> SpritePeople:
	var dirs: Array[String] = []
	if founder_atlas_dir_override != "":
		dirs.append(founder_atlas_dir_override)
	elif people_atlas_dir_override != "":
		pass # a test chose the people atlases: never pick up a private founder set from this machine
	else:
		dirs = SpritePeople.founder_candidate_dirs("" if OS.has_feature("editor") else OS.get_executable_path().get_base_dir())
	var key := ";".join(dirs)
	if key != _founder_dir_loaded:
		_founder_dir_loaded = key
		_founder_sprites = SpritePeople.load_founder_first(dirs)
	return _founder_sprites


## True when the window mode the engine started with is a fullscreen mode.
static func started_fullscreen(window_mode: DisplayServer.WindowMode) -> bool:
	return window_mode in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]


func toggle_fullscreen() -> void:
	settings.fullscreen = not settings.fullscreen
	_apply_settings()
	settings.save_settings()


# --- input ------------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_fullscreen"):
		toggle_fullscreen()
		get_viewport().set_input_as_handled()
		return
	if mode != Mode.PLAYING or has_modal():
		_end_left_pan()
		_cancel_shaft_drag("")
		_space_down = false
		return
	if event is InputEventKey and (event as InputEventKey).physical_keycode == KEY_SPACE and not event.is_echo() \
			and not (event as InputEventKey).ctrl_pressed:
		_handle_space(event as InputEventKey)
		get_viewport().set_input_as_handled()
		return
	if _handle_shaft_drag(event):
		get_viewport().set_input_as_handled()
		return
	if _over_docked_ui(event):
		return
	if _handle_left_pan(event):
		get_viewport().set_input_as_handled()
		return
	if camera.handle_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion and _right_down:
		var mm := event as InputEventMouseMotion
		if not _right_dragged and mm.position.distance_to(_right_press_pos) > 5.0:
			_right_dragged = true
		if _right_dragged:
			camera.pan_by(mm.relative, mm.position)
	elif event is InputEventKey and event.is_pressed() and not event.is_echo():
		_handle_key(event)


func _handle_mouse_button(mb: InputEventMouseButton) -> void:
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		if mb.pressed:
			_right_down = true
			_right_dragged = false
			_right_press_pos = mb.position
		else:
			_right_down = false
			if not _right_dragged and moving_flight_id != -1:
				cancel_flight_move()
			elif not _right_dragged:
				set_tool(Hud.TOOL_SELECT)
			_right_dragged = false
		get_viewport().set_input_as_handled()
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if not mb.pressed:
		if _lift_anchor_floor != NO_DRAG:
			get_viewport().set_input_as_handled()
			if hud.is_pointer_over_ui(mb.position):
				_lift_anchor_floor = NO_DRAG
				hud.toast("Lift shaft placement cancelled.", ToastStack.Kind.INFO)
			else:
				finish_lift_drag(camera.screen_to_world(mb.position))
		return
	if hud.is_pointer_over_ui(mb.position):
		return
	get_viewport().set_input_as_handled()
	var world_pos := camera.screen_to_world(mb.position)
	if rules.has_type(current_tool) and rules.get_type(current_tool).is_lift():
		begin_lift_drag(world_pos)
	else:
		click_world(world_pos)


## Presses, wheel steps and touchpad gestures over the docked HUD (top bar, inspector column,
## construction strip) never reach the world: no zoom, pan start, build or selection there.
## Releases and motion still pass, so a drag that began in the world always ends cleanly.
func _over_docked_ui(event: InputEvent) -> bool:
	var pos := Vector2(-1, -1)
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		pos = (event as InputEventMouseButton).position
	elif event is InputEventGesture:
		pos = (event as InputEventGesture).position
	else:
		return false
	return hud.is_pointer_over_ui(pos)


## Space: a tap toggles pause (on release); held, it turns a left drag into panning in any tool.
func _handle_space(e: InputEventKey) -> void:
	if e.pressed:
		if not _space_down:
			_space_down = true
			_space_used = false
		_update_cursor()
		return
	var was_down := _space_down
	_space_down = false
	if was_down and not _space_used and not _left_panning:
		toggle_pause()
	_update_cursor()


## Left-button panning (Select tool, or any tool with Space held). Returns true when it used the
## event. A press over docked UI never starts it; build, demolish and lift-drag presses without
## Space are left to the normal handlers.
func _handle_left_pan(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if mb.pressed:
			if (current_tool != Hud.TOOL_SELECT and not _space_down) or hud.is_pointer_over_ui(mb.position):
				return false
			_left_down = true
			_left_panning = false
			_left_press_pos = mb.position
			if _space_down:
				_space_used = true
			return true
		if not _left_down:
			return false
		var click := not _left_panning and not _space_down and current_tool == Hud.TOOL_SELECT
		_end_left_pan()
		if click:
			click_world(camera.screen_to_world(_left_press_pos))
		return true
	if event is InputEventMouseMotion and _left_down:
		var mm := event as InputEventMouseMotion
		if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0 and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			# The release never reached the game (over a docked panel, focus lost): stop here.
			# Both must say "up": a synthetic pointer warp reports no buttons while one is held.
			_end_left_pan()
			return false
		if not _left_panning and mm.position.distance_to(_left_press_pos) > PAN_THRESHOLD:
			_left_panning = true
			# Catch up the movement below the threshold so the grabbed point stays under the pointer.
			camera.pan_by(mm.position - mm.relative - _left_press_pos, mm.position - mm.relative)
			_update_cursor()
		if _left_panning:
			camera.pan_by(mm.relative, mm.position)
		return true
	return false


## U2: dragging a lift shaft's ▲ or ▼ handle (Select tool, without Space). The press grabs the
## handle; motion previews the largest legal span towards the floor under the pointer (floors,
## price or refund, first conflict and its reason); the release applies it through the same
## resize as the inspector, as one undoable step. Esc, a right click, a release over docked UI or
## a dialog cancel it. Wheel zoom stays available during the drag. Returns true when it used the
## event.
func _handle_shaft_drag(event: InputEvent) -> bool:
	if _handle_room == -1:
		if not (event is InputEventMouseButton):
			return false
		var press := event as InputEventMouseButton
		if not press.pressed or press.button_index != MOUSE_BUTTON_LEFT or current_tool != Hud.TOOL_SELECT \
				or _space_down or hud.is_pointer_over_ui(press.position):
			return false
		var end := view.shaft_handles.end_at(press.position)
		if end == -1:
			return false
		_handle_room = view.shaft_handles.room_id
		_handle_end = end
		_handle_press = press.position
		_handle_intent = false
		var grabbed := state.get_room(_handle_room)
		var end_floor := grabbed.top_floor() if end == ShaftResizePlan.End.TOP else grabbed.floor_index
		var wy := camera.screen_to_world(press.position).y
		var band_top := -(end_floor + 1) * WorldGrid.FLOOR_H + 1.0
		var band_bottom := -end_floor * WorldGrid.FLOOR_H - 1.0
		_handle_offset = wy - clampf(wy, band_top, band_bottom)
		_update_shaft_plan(press.position)
		_update_cursor()
		return true
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0 and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_cancel_shaft_drag("") # the release never reached the game
			return false
		_update_shaft_plan(mm.position)
		return true
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			if hud.is_pointer_over_ui(mb.position):
				_cancel_shaft_drag("Lift shaft change cancelled.")
			else:
				_finish_shaft_drag(mb.position)
			return true
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			_cancel_shaft_drag("Lift shaft change cancelled.")
			return true
		return false
	if event.is_action_pressed("cancel"):
		_cancel_shaft_drag("Lift shaft change cancelled.")
		return true
	return false


## §12.4: what a valid placement shares with the structure already there, and that it stays as
## it is: "Inside Lobby, bays 45–50. The lobby is unchanged." for a lift, "Around Lift Shaft,
## floors G–1, bays 59–61. The shaft is unchanged." for a lobby section. "" when nothing is shared.
func _shared_space_hint(t: RoomType, bay: int, floor_index: int, height: int) -> String:
	var names: PackedStringArray = []
	if t.is_lift():
		for g: Array in state.lobby_groups_in_span(bay, floor_index, t.width_bays, height):
			var first: RoomInstance = g[0]
			var last: RoomInstance = g[g.size() - 1]
			names.append("Lobby, bays %d–%d" % [first.bay, last.end_bay() - 1])
		if names.is_empty():
			return ""
		return "Inside %s. %s" % [" and ".join(names), "The lobby is unchanged." if names.size() == 1 else "The lobbies are unchanged."]
	if t.id == TowerState.LOBBY_TYPE:
		for shaft: RoomInstance in state.shafts_in_span(bay, floor_index, t.width_bays):
			names.append("%s, floors %s–%s, bays %d–%d" % [rules.get_type(shaft.type_id).display_name,
					Floors.label(shaft.floor_index), Floors.label(shaft.top_floor()), shaft.bay, shaft.end_bay() - 1])
		if names.is_empty():
			return ""
		return "Around %s. %s" % [" and ".join(names), "The shaft is unchanged." if names.size() == 1 else "The shafts are unchanged."]
	return ""


var _lift_facts_key: Array = []
var _lift_facts_value: Dictionary = {}


## U4 §4.3/§7, for the lift preview at `p` (bay, bottom, height): the rooms it passes through
## (outlined; they stay open), how far it can reach from the start floor and, when refused, the
## nearest columns where the span fits. Cached until the tower, the money or the rules change.
func _lift_facts(t: RoomType, p: Vector3i, check: ActionResult) -> Dictionary:
	var start := p.y if _lift_anchor_floor == NO_DRAG else _lift_anchor_floor
	var key := [p, start, state.revision, state.balance, rules.lift_min_gap_bays]
	if key == _lift_facts_key:
		return _lift_facts_value
	var passes: Array[Rect2] = []
	var crossed := LiftPlanner.crossed_rooms(state, p.x, p.y, t.width_bays, p.z)
	for r: RoomInstance in crossed:
		passes.append(WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height))
	var ok_lines: Array[String] = []
	var refused_lines: Array[String] = []
	var columns: Array[Rect2] = []
	var passes_line := LiftPlanner.passes_text(state, crossed)
	var reach := LiftPlanner.reach(state, p.x, start)
	var reach_line := "Can reach floors %s–%s from here" % [Floors.label(reach.x), Floors.label(reach.y)] if reach.x != -1 or reach.y != -1 else ""
	if check.is_ok():
		if passes_line != "":
			ok_lines.append(passes_line)
		if reach_line != "":
			ok_lines.append(reach_line)
	else:
		if reach_line != "":
			refused_lines.append(reach_line)
		var near := LiftPlanner.nearest_columns(state, p.x, p.y, p.z)
		refused_lines.append(LiftPlanner.columns_text(near, p.y, p.z))
		for b: int in [near.x, near.y]:
			if b >= 0:
				columns.append(WorldGrid.room_rect(b, p.y, t.width_bays, p.z))
	_lift_facts_key = key
	_lift_facts_value = {"passes": passes, "columns": columns, "ok_lines": ok_lines, "refused_lines": refused_lines}
	return _lift_facts_value


## §12.5: "Lift Shaft, floors G–6 (inside Lobby, bays 0–17)" for a lift standing in lobbies
## (each named, left first); "" for anything else.
func _inside_lobbies_tip(room: RoomInstance) -> String:
	if not rules.get_type(room.type_id).is_lift():
		return ""
	var lobbies: PackedStringArray = []
	for g: Array in state.lobby_groups_for_shaft(room.id):
		var first: RoomInstance = g[0]
		var last: RoomInstance = g[g.size() - 1]
		lobbies.append("Lobby, bays %d–%d" % [first.bay, last.end_bay() - 1])
	if lobbies.is_empty():
		return ""
	return "%s, floors %s–%s (inside %s)" % [rules.get_type(room.type_id).display_name,
			Floors.label(room.floor_index), Floors.label(room.top_floor()), " and ".join(lobbies)]


## True while a lift shaft's end handle is being dragged.
func is_resizing_shaft() -> bool:
	return _handle_room != -1


## The plan for the pointer at `screen_pos`. Before deliberate motion (more than PAN_THRESHOLD
## from the press, measured on screen so wheel zoom alone never counts) the target is the end
## floor itself: nothing changes. After it, the floor under the pointer, corrected by the grab
## offset.
func _shaft_plan_at(screen_pos: Vector2) -> ShaftResizePlan:
	var room := state.get_room(_handle_room)
	var target := room.top_floor() if _handle_end == ShaftResizePlan.End.TOP else room.floor_index
	if not _handle_intent and screen_pos.distance_to(_handle_press) > PAN_THRESHOLD:
		_handle_intent = true
	if _handle_intent:
		var wy := camera.screen_to_world(screen_pos).y - _handle_offset
		target = WorldGrid.cell_at(Vector2(0.0, wy)).y
	return ShaftResizePlan.make(state, _handle_room, _handle_end as ShaftResizePlan.End, target)


func _update_shaft_plan(screen_pos: Vector2) -> void:
	var room := state.get_room(_handle_room)
	if room == null:
		_cancel_shaft_drag("")
		return
	_handle_pointer = screen_pos
	var plan := _shaft_plan_at(screen_pos)
	view.shaft_handles.plan = plan
	view.shaft_handles.show_for(_handle_room, _handle_end)
	view.shaft_handles.queue_redraw()
	view.preview.hide_preview()
	# Keep the tip off the shaft's column so the previewed floors stay visible.
	var x0 := camera.world_to_screen(Vector2(room.bay * WorldGrid.BAY_W, 0)).x
	var x1 := camera.world_to_screen(Vector2(room.end_bay() * WorldGrid.BAY_W, 0)).x
	var column := Rect2(x0 - 6.0, 0.0, x1 - x0 + 12.0, get_viewport().get_visible_rect().size.y)
	var tip := plan.summary(rules.get_type(room.type_id).display_name)
	var passes := LiftPlanner.passes_text(state, LiftPlanner.crossed_rooms(state, room.bay, plan.bottom, room.width, plan.height))
	if passes != "":
		tip += "\n" + passes
	hud.show_cursor_tip(screen_pos, tip, plan.changed, column)


func _finish_shaft_drag(screen_pos: Vector2) -> void:
	var room := state.get_room(_handle_room)
	var plan := _shaft_plan_at(screen_pos) if room != null else null
	var room_id := _handle_room
	var clicked := not _handle_intent # released without deliberate motion
	_cancel_shaft_drag("")
	if plan == null:
		return
	var name := rules.get_type(room.type_id).display_name
	if clicked and not plan.changed:
		# A click on a grip (no drag) changes nothing but opens the shaft, so a short shaft whose
		# grips cover it at low zoom can still be inspected (and its lobby links reached, U3).
		selected_room_id = room_id
		_show_selected_info()
		return
	if plan.changed:
		var result := resize_lift(room_id, plan.bottom, plan.height)
		if result.is_ok() and plan.partial():
			hud.toast("%s stopped at floor %s: %s" % [name, Floors.label(plan.top() if plan.end == ShaftResizePlan.End.TOP else plan.bottom),
					plan.reason], ToastStack.Kind.WARNING)
	elif plan.partial():
		hud.toast("%s unchanged: %s" % [name, plan.reason], ToastStack.Kind.ERROR)


## Ends a handle drag without changing anything; `message` (if any) is toasted.
func _cancel_shaft_drag(message: String) -> void:
	if _handle_room == -1:
		return
	_handle_room = -1
	view.shaft_handles.plan = null
	view.shaft_handles.queue_redraw()
	hud.hide_cursor_tip()
	_update_cursor()
	if message != "":
		hud.toast(message, ToastStack.Kind.INFO)


## Which lift shows its handles: the one being resized; else in the Select tool the lift under
## the cursor (or the one whose handle the cursor is on), else the selected lift.
func _update_shaft_handles(screen_pos: Vector2, in_world: bool) -> void:
	var handles := view.shaft_handles
	if _handle_room != -1:
		return
	if current_tool != Hud.TOOL_SELECT or has_modal():
		handles.hide_handles()
		return
	var id := -1
	var hot := handles.end_at(screen_pos) if in_world else -1
	if hot != -1:
		id = handles.room_id
	elif in_world:
		var cell := WorldGrid.cell_at(camera.screen_to_world(screen_pos))
		var under := state.room_at(cell.x, cell.y)
		if under != null and rules.get_type(under.type_id).is_lift():
			id = under.id
	if id == -1 and selected_room_id != -1:
		var sel := state.get_room(selected_room_id)
		if sel != null and rules.get_type(sel.type_id).is_lift():
			id = sel.id
	if id != handles.room_id:
		handles.show_for(id)
		hot = handles.end_at(screen_pos) if in_world else -1
	handles.show_for(id, hot)
	_update_cursor()


func _end_left_pan() -> void:
	_left_down = false
	if _left_panning:
		_left_panning = false
		_update_cursor()


## True while any pan gesture is moving the view.
func is_panning() -> bool:
	return _left_panning or camera.is_dragging() or _right_dragged


func _update_cursor() -> void:
	var want := Input.CURSOR_DRAG if (_left_panning or _space_down) else Input.CURSOR_ARROW
	if _handle_room != -1 or (want == Input.CURSOR_ARROW and view != null and view.shaft_handles.hot_end != -1):
		want = Input.CURSOR_VSIZE
	if want != _cursor_shape:
		_cursor_shape = want
		Input.set_default_cursor_shape(want as Input.CursorShape)


## Lift tool: the left button went down. The shaft's bay is fixed here; dragging up or down
## chooses its floors, shown live in the placement preview; releasing builds it.
func begin_lift_drag(world_pos: Vector2) -> void:
	var t := rules.get_type(current_tool)
	_lift_anchor_bay = WorldGrid.placement_bay(world_pos, t.width_bays)
	_lift_anchor_floor = WorldGrid.cell_at(world_pos).y


func finish_lift_drag(world_pos: Vector2) -> ActionResult:
	if _lift_anchor_floor == NO_DRAG or not rules.has_type(current_tool):
		_lift_anchor_floor = NO_DRAG
		return null
	var p := _placement_at(rules.get_type(current_tool), world_pos)
	_lift_anchor_floor = NO_DRAG
	return build_at(current_tool, p.x, p.y, p.z)


func is_dragging_lift() -> bool:
	return _lift_anchor_floor != NO_DRAG


## Performs the current tool's action at a world position (also used by automated tests).
## With the lift tool this is a click without a drag: the shortest shaft from that floor up.
func click_world(world_pos: Vector2) -> void:
	var cell := WorldGrid.cell_at(world_pos)
	if moving_flight_id != -1:
		move_flight(moving_flight_id, flight_bay_at(world_pos))
		return
	if rules.has_type(current_tool):
		var p := _placement_at(rules.get_type(current_tool), world_pos)
		build_at(current_tool, p.x, p.y, p.z)
	elif current_tool == Hud.TOOL_DEMOLISH:
		var room := state.room_at(cell.x, cell.y)
		if room == null:
			hud.toast("There is no room there to demolish.", ToastStack.Kind.WARNING)
		else:
			demolish_room(room.id)
	else:
		var pid := view.sim_layer.person_at(world_pos)
		if pid != 0:
			select_person(pid)
			return
		var room := state.room_at(cell.x, cell.y)
		selected_room_id = room.id if room != null else -1
		if room != null:
			_show_selected_info()
		else:
			set_tool(Hud.TOOL_SELECT)


func _handle_key(event: InputEvent) -> void:
	var handled := true
	if event.is_action_pressed("redo", false, true):
		redo()
	elif event.is_action_pressed("undo", false, true):
		undo()
	elif event.is_action_pressed("save_game", false, true):
		open_save_dialog()
	elif event.is_action_pressed("load_game", false, true):
		open_load_dialog()
	elif event.is_action_pressed("cancel"):
		if moving_flight_id != -1:
			cancel_flight_move()
		elif _lift_anchor_floor != NO_DRAG:
			_lift_anchor_floor = NO_DRAG
			hud.toast("Lift shaft placement cancelled.", ToastStack.Kind.INFO)
		elif follow.is_following():
			stop_following() # the person stays selected; the next Esc deselects
		elif current_tool != Hud.TOOL_SELECT or selected_room_id != -1 or selected_person_id != 0:
			selected_room_id = -1
			_set_person(0)
			set_tool(Hud.TOOL_SELECT)
		else:
			open_pause_menu()
	elif event.is_action_pressed("tool_select"):
		set_tool(Hud.TOOL_SELECT)
	elif event.is_action_pressed("tool_demolish"):
		set_tool(Hud.TOOL_DEMOLISH)
	elif event.is_action_pressed("open_finances"):
		open_finances()
	elif event.is_action_pressed("find_people", false, true):
		open_find_dialog()
	elif event.is_action_pressed("toggle_diagnostics"):
		view.sim_layer.diagnostics = not view.sim_layer.diagnostics
	elif event.is_action_pressed("toggle_grid"):
		settings.show_grid = not settings.show_grid
		_apply_settings()
		settings.save_settings()
	elif event.is_action_pressed("toggle_pause"):
		toggle_pause()
	elif event.is_action_pressed("speed_up"):
		change_speed(1)
	elif event.is_action_pressed("speed_down"):
		change_speed(-1)
	elif event.is_action_pressed("show_help"):
		open_help()
	elif event.is_action_pressed("reset_view"):
		stop_following()
		camera.reset_view()
	elif event.is_action_pressed("zoom_in"):
		camera.zoom_by(CameraController.ZOOM_STEP, get_viewport().get_visible_rect().size * 0.5)
	elif event.is_action_pressed("zoom_out"):
		camera.zoom_by(1.0 / CameraController.ZOOM_STEP, get_viewport().get_visible_rect().size * 0.5)
	else:
		handled = false
		var ids := rules.type_ids()
		for i in mini(ids.size(), InputSetup.TOOL_KEYS):
			if event.is_action_pressed("tool_%d" % (i + 1)):
				set_tool(ids[i])
				handled = true
				break
	if handled:
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if mode != Mode.PLAYING:
		return
	# A release that never reached the game (over the HUD, focus lost, a dialog opened) must not
	# leave a lift drag stuck to the pointer.
	if _lift_anchor_floor != NO_DRAG and (has_modal() or not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)):
		_lift_anchor_floor = NO_DRAG
	if _handle_room != -1 and has_modal():
		_cancel_shaft_drag("")
	advance_time(delta)
	_update_follow(delta)
	hud.set_clock(state.clock)
	hud.set_unsaved(is_unsaved())
	# Live figures in the inspector (people in a room, the lift's car), a few times a second.
	_info_refresh += delta
	if _info_refresh >= 0.25:
		_info_refresh = 0.0
		if sim != null:
			hud.set_population(sim.population())
		if selected_room_id != -1 and state.get_room(selected_room_id) != null:
			_show_selected_info()
		elif selected_person_id != 0:
			_show_person_info()
	_update_hover(get_viewport().get_mouse_position())


func _update_hover(screen_pos: Vector2) -> void:
	var vp := get_viewport().get_visible_rect()
	var world_pos := camera.screen_to_world(screen_pos)
	var cell := WorldGrid.cell_at(world_pos)
	var inside := cell.x >= 0 and cell.x < rules.plot_width and rules.has_floor(cell.y)
	hud.set_cursor_cell(cell, inside, camera.zoom.x)
	var in_world := vp.has_point(screen_pos) and not hud.is_pointer_over_ui(screen_pos)
	_update_shaft_handles(screen_pos, in_world and not is_panning() and not _space_down)
	if _handle_room != -1:
		if not has_modal():
			_update_shaft_plan(_handle_pointer) # the pointer of the drag's own events
		return
	if in_world and view.shaft_handles.hot_end != -1:
		view.preview.hide_preview()
		var grip_tip := "Drag to extend or shorten the shaft at this end."
		var gripped := state.get_room(view.shaft_handles.room_id)
		var in_lobbies := _inside_lobbies_tip(gripped) if gripped != null else ""
		hud.show_cursor_tip(screen_pos, grip_tip + ("\n" + in_lobbies if in_lobbies != "" else ""), true)
		return
	if has_modal() or not vp.has_point(screen_pos) or hud.is_pointer_over_ui(screen_pos) or is_panning() or _space_down:
		view.preview.hide_preview()
		hud.hide_cursor_tip()
		return
	if moving_flight_id != -1:
		_preview_flight_move(screen_pos, world_pos)
		return
	if rules.has_type(current_tool):
		var t := rules.get_type(current_tool)
		var p := _placement_at(t, world_pos)
		var check := state.check_build(current_tool, p.x, p.y, p.z)
		var in_way: Array[Rect2] = []
		for r: RoomInstance in check.blockers:
			in_way.append(WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height))
		var lift_facts := _lift_facts(t, p, check) if t.is_lift() else {}
		var crossed: Array[RoomInstance] = []
		if t.is_stairs():
			crossed = state.rooms_crossed_by(RoomInstance.new(-1, current_tool, p.x, p.y, t.width_bays, p.z))
			var marks: Array[Rect2] = []
			for r: RoomInstance in crossed:
				marks.append(WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height))
			lift_facts["passes"] = marks
		view.preview.show_build(current_tool, p.x, p.y, t.width_bays, check.is_ok(), p.z, in_way,
				lift_facts.get("passes", [] as Array[Rect2]), lift_facts.get("columns", [] as Array[Rect2]))
		var cost := state.build_cost(current_tool, p.z, crossed.size())
		var title := t.display_name
		if t.is_transport():
			title += "  %s–%s (%d floors)" % [Floors.label(p.y), Floors.label(p.y + p.z - 1), p.z]
		var tip := "%s  %s\nBalance after: %s" % [title, Money.format(-cost), Money.format(state.balance - cost)]
		var joins := _lobby_join_hint(current_tool, p.x, p.y, t.width_bays)
		if joins != "":
			tip += "\n" + joins
		var shared := _shared_space_hint(t, p.x, p.y, p.z)
		if shared != "":
			tip += "\n" + shared
		for line: String in lift_facts.get("ok_lines", []):
			tip += "\n" + line
		if not crossed.is_empty() and check.is_ok():
			tip += "\n" + _stairs_through_lines(crossed)
		if t.is_lift() and _lift_anchor_floor == NO_DRAG:
			tip += "\nPress and drag up or down to choose the floors."
		if check.is_ok():
			hud.show_cursor_tip(screen_pos, tip, true)
		else:
			var refusal := check.message
			if check.blockers.size() > 1: # §12.4: name everything outlined (up to three, as L)
				var named: PackedStringArray = []
				for r: RoomInstance in check.blockers.slice(0, 3):
					var where := "floor %s" % Floors.label(r.floor_index) if r.height == 1 \
							else "floors %s–%s" % [Floors.label(r.floor_index), Floors.label(r.top_floor())]
					named.append("%s (%s)" % [rules.get_type(r.type_id).display_name, where])
				refusal += ("\nWould lose places: " if check.code == ActionResult.Code.ROOM_LOSES_PLACES else "\nIn the way: ") + ", ".join(named)
				if check.blockers.size() > 3:
					refusal += " and %d more" % (check.blockers.size() - 3)
			for line: String in lift_facts.get("refused_lines", []):
				refusal += "\n" + line
			hud.show_cursor_tip(screen_pos, refusal, false)
		return
	var room := state.room_at(cell.x, cell.y)
	if room == null:
		view.preview.hide_preview()
		hud.hide_cursor_tip()
		return
	# A connected lobby is one room for selection and demolition (slice L).
	var rect := _group_rect(state.lobby_group(room.id))
	if current_tool == Hud.TOOL_DEMOLISH:
		var check := state.check_demolish(room.id)
		var blockers: Array[Rect2] = []
		for b: RoomInstance in check.blockers:
			blockers.append(WorldGrid.room_rect(b.bay, b.floor_index, b.width, b.height))
		view.preview.show_target(rect, check.is_ok(), true, blockers)
		hud.show_cursor_tip(screen_pos, check.message, check.is_ok())
	else:
		view.preview.show_target(rect, true, false)
		# §12.5: a shaft standing in lobbies says so; every other hover keeps no tip.
		var in_lobbies := _inside_lobbies_tip(room)
		if in_lobbies == "":
			hud.hide_cursor_tip()
		else:
			hud.show_cursor_tip(screen_pos, in_lobbies, true)
