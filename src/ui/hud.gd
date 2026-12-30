## In-game heads-up display: money, tools, context information, cursor tooltip and toasts.
## The HUD only reports user intent through signals; GameController applies the changes.
##
## Layout (U1, approved by Shano): a top bar, the tower view area, an inspector column docked
## on the right (room/tool panel, then cursor position, clock and speeds at its foot) and a
## construction strip with every tool docked along the bottom. The docked areas reserve their space: they never cover the view area, and the
## camera frames, clamps and zooms within world_rect().
class_name Hud
extends Control

signal tool_selected(tool_id: String)
signal undo_pressed
signal redo_pressed
signal save_pressed
signal menu_pressed
signal finances_pressed
signal demolish_selected_pressed
## U3: an inspector link asks to select (and inspect) another structure.
signal select_room_pressed(room_id: int)
## Inspector lift buttons: resize the selected shaft to span new_bottom over new_height storeys.
signal lift_resize_pressed(room_id: int, new_bottom: int, new_height: int)
## U4d: the stair-flight inspector's "Move this flight" button.
signal move_flight_pressed(room_id: int)
## B3.3: a floor toggle in the lift inspector: make shaft `room_id` stop at (`serve`) or pass `floor`.
signal floor_service_pressed(room_id: int, floor: int, serve: bool)
## A time control was pressed (a SimClock.Speed value).
signal speed_selected(speed: int)
## F2/N2: a new name typed for the person shown in the inspector ("" clears it).
signal person_rename_requested(person_id: int, text: String)
signal find_pressed
## Follow Person: the person panel's Follow / Stop following button, and the chip's Stop.
signal follow_toggled(person_id: int)
signal follow_stop_pressed

const TOOL_SELECT := "select"
const TOOL_DEMOLISH := "demolish"
## Tool buttons size to their text, never narrower than this. All tools must fit one row in the
## 1024-pixel minimum layout width (checked by test_tool_bar_fits_the_minimum_window); when the
## strip is too narrow for full labels the buttons drop their second line (compact mode).
const TOOL_MIN_WIDTH := 92.0
const TOOL_COMPACT_MIN_WIDTH := 64.0
## Width of the docked inspector column (logical pixels).
const COLUMN_WIDTH := 280.0

var rules: GameRules
var toasts: ToastStack
var tool_buttons: Dictionary[String, Button] = {}
var undo_button: Button
var redo_button: Button
var save_button: Button
var finances_button: Button
var menu_button: Button
var top_bar: PanelContainer
var build_bar: PanelContainer
var info_panel: PanelContainer
## Docked areas (U1).
var right_column: PanelContainer
var bottom_strip: PanelContainer
var info_scroll: ScrollContainer
var _world_area: Control
var _tool_scroll: ScrollContainer
var _tool_subtitles: Array[Label] = []
var compact_tools: bool = false

## Time controls by SimClock.Speed value.
var speed_buttons: Dictionary[int, Button] = {}
var clock_label: Label
var time_panel: PanelContainer
var _clock_shown: int = -1
var _speed_group := ButtonGroup.new()
var _balance_label: Label
var _population_label: Label
var _dirty_label: Label
## Which save slot the open tower belongs to (owner report 8146982663): "Slot N" or "Not saved yet".
var _slot_label: Label
var _info_title: Label
var _info_body: Label
## Live figures of the selected room (people, the lift's car), straight under the details and
## above every control. Its height is fixed per room type (room for the longest text each line
## can take, measured in the panel's own font and width), so figures that change while time runs
## never move a button under a held pointer.
var _info_live: Label
var _info_live_box: MarginContainer
## The room type the live block is currently sized for ("" = none).
var _live_sized_for: String = ""
## The links currently shown ([text, room id] pairs): an unchanged refresh keeps the buttons.
var _link_specs: Array[Array] = []
var _info_demolish: Button
## F2/N2 person inspector: the name field (workers and residents only) and why a name was refused.
var _person_row: VBoxContainer
var person_name_edit: LineEdit
var _person_error: Label
var _person_follow: Button
## Follow Person: who is followed now (0: nobody); sets the panel button's text.
var following_id: int = 0
var _follow_chip: PanelContainer
var _follow_label: Label
## The person the inspector shows (0 = a room or nothing), and whose name the field was filled
## with: a refresh never overwrites what the player is typing.
var shown_person_id: int = 0
var find_button: Button
var _info_move_flight: Button
var _move_flight_room: int = -1
var _lift_row: GridContainer
## Under the lift buttons: why each refused change is refused, as visible text (U2).
var _lift_reasons: Label
var _links: VBoxContainer
## Inspector lift buttons by action: "extend_up", "extend_down", "shorten_top", "shorten_bottom".
var lift_buttons: Dictionary[String, Button] = {}
## B3.3: the lift inspector's floor toggles (pressed = the lift stops there), by floor; the box
## holding them with its heading, and the visible reasons for the toggles that are refused.
var _floor_box: VBoxContainer
var _floor_grid: GridContainer
var _floor_reasons: Label
var _floor_buttons: Dictionary[int, Button] = {}
## The shaft (id, bottom, height) the toggles were made for, and the reachability checks cached
## for one layout revision (each needs two route networks, so they are not redone every refresh).
var _floor_key: Array = []
var _floor_check_key: Array = []
var _floor_checks: Dictionary[int, ActionResult] = {}
var _tip: PanelContainer
var _tip_label: Label
var _coords: Label
var _fps: Label
var _group := ButtonGroup.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(p_rules: GameRules) -> void:
	rules = p_rules
	# Container-based layout: resizes correctly at any window size.
	var column := _ignore(VBoxContainer.new())
	column.name = "Layout"
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.add_theme_constant_override("separation", 0)
	add_child(column)
	_build_top_bar(column)
	var middle_row := _ignore(HBoxContainer.new())
	middle_row.name = "MiddleRow"
	middle_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle_row.add_theme_constant_override("separation", 0)
	column.add_child(middle_row)
	# The tower view area: transparent and click-through, so the world receives its input.
	_world_area = _ignore(Control.new())
	_world_area.name = "WorldArea"
	_world_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_world_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle_row.add_child(_world_area)
	# Toasts float at the top left of the view area. They are transient and click-through; the
	# area is a plain Control, so they never add to the layout's minimum size, and the stack
	# drops its oldest toasts when they don't fit.
	var toast_area := _ignore(Control.new())
	toast_area.name = "ToastArea"
	toast_area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	toast_area.offset_left = 12
	toast_area.offset_top = 12
	toast_area.offset_right = -12
	toast_area.offset_bottom = -12
	toast_area.clip_contents = true
	_world_area.add_child(toast_area)
	toasts = ToastStack.new()
	toasts.name = "Toasts"
	toast_area.add_child(toasts)
	toasts.attach_to(toast_area)
	_build_follow_chip(_world_area)
	_build_right_column(middle_row)
	_build_bottom_strip(column)
	_build_overlays()


## Follow Person chip, centred at the top of the view area: "Following <name>" (or why they are
## not shown) and a Stop button. Hidden while nobody is followed.
func _build_follow_chip(area: Control) -> void:
	var holder := _ignore(CenterContainer.new())
	holder.name = "FollowChipHolder"
	holder.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	holder.offset_top = 10
	area.add_child(holder)
	_follow_chip = PanelContainer.new()
	_follow_chip.name = "FollowChip"
	_follow_chip.theme_type_variation = "TopBar"
	_follow_chip.visible = false
	holder.add_child(_follow_chip)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_follow_chip.add_child(row)
	_follow_label = UiTheme.label("")
	_follow_label.name = "FollowChipLabel"
	_follow_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_follow_label)
	var stop := UiTheme.button("Stop")
	stop.name = "FollowStopButton"
	stop.focus_mode = Control.FOCUS_NONE
	stop.pressed.connect(func() -> void: follow_stop_pressed.emit())
	row.add_child(stop)


## Shows the chip with `text`, or hides it when `text` is "". `pid` is who is followed (0: nobody).
func set_following(pid: int, text: String) -> void:
	following_id = pid
	if _follow_chip != null:
		_follow_chip.visible = text != ""
		if _follow_label.text != text:
			_follow_label.text = text
	_refresh_follow_button()


func _refresh_follow_button() -> void:
	if _person_follow != null:
		_person_follow.text = "Stop following" if following_id != 0 and following_id == shown_person_id else "Follow"


## The part of the window where the tower is shown (viewport coordinates).
func world_rect() -> Rect2:
	return _world_area.get_global_rect() if _world_area != null else get_viewport_rect()


## Inspector column: the room/tool panel in a vertical scroll area filling the column.
func _build_right_column(parent: Control) -> void:
	right_column = PanelContainer.new()
	right_column.name = "RightColumn"
	right_column.theme_type_variation = "DockColumn"
	right_column.custom_minimum_size = Vector2(COLUMN_WIDTH, 0)
	right_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_column.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(right_column)
	var col := _ignore(VBoxContainer.new())
	col.add_theme_constant_override("separation", 6)
	right_column.add_child(col)
	info_scroll = ScrollContainer.new()
	info_scroll.name = "InfoScroll"
	info_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	info_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(info_scroll)
	_build_info_panel(info_scroll)
	col.add_child(HSeparator.new())
	_coords = UiTheme.label("", "DimLabel", HORIZONTAL_ALIGNMENT_RIGHT)
	_coords.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL)
	_coords.clip_text = true
	_coords.custom_minimum_size = Vector2(1, 0)
	col.add_child(_coords)
	_build_time_panel(col)


## Construction strip: every tool, in one row across the full window width. If even the compact
## form cannot fit, a scroll bar appears so no tool is ever out of reach.
func _build_bottom_strip(parent: Control) -> void:
	bottom_strip = PanelContainer.new()
	bottom_strip.name = "BottomStrip"
	bottom_strip.theme_type_variation = "DockStrip"
	bottom_strip.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(bottom_strip)
	var row := _ignore(HBoxContainer.new())
	row.add_theme_constant_override("separation", 10)
	bottom_strip.add_child(row)
	_tool_scroll = ScrollContainer.new()
	_tool_scroll.name = "ToolScroll"
	_tool_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tool_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_tool_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_tool_scroll)
	_build_tool_bar(_tool_scroll)
	_tool_scroll.resized.connect(_update_compact)
	_update_compact.call_deferred()


## Drops the tools' second line (key and price, still in their hover hints) when the strip is
## too narrow for full labels, and restores it when there is room again.
func _update_compact() -> void:
	if _tool_scroll == null:
		return
	var want := _tools_width(false) > _tool_scroll.size.x
	if want != compact_tools:
		_set_compact(want)


func _tools_width(compact: bool) -> float:
	var was := compact_tools
	_set_compact(compact)
	var w := build_bar.get_combined_minimum_size().x
	_set_compact(was)
	return w


func _set_compact(on: bool) -> void:
	compact_tools = on
	for l: Label in _tool_subtitles:
		l.visible = not on
	for id: String in tool_buttons:
		var b := tool_buttons[id]
		var content := b.get_child(0) as Control
		b.custom_minimum_size.x = maxf(TOOL_COMPACT_MIN_WIDTH if on else TOOL_MIN_WIDTH, content.get_combined_minimum_size().x + 10.0)


static func _ignore(c: Control) -> Control:
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


# --- construction of the layout ---------------------------------------------------------------

func _build_top_bar(parent: Control) -> void:
	top_bar = PanelContainer.new()
	top_bar.name = "TopBar"
	top_bar.theme_type_variation = "TopBar"
	parent.add_child(top_bar)
	var row := _ignore(HBoxContainer.new())
	row.add_theme_constant_override("separation", 14)
	top_bar.add_child(row)
	var title := UiTheme.label("RBSB-Tower", "HeadingLabel")
	title.add_theme_color_override("font_color", UiTheme.ACCENT)
	row.add_child(title)
	row.add_child(VSeparator.new())
	_balance_label = _stat(row, "BALANCE")
	_population_label = _stat(row, "POPULATION")
	_population_label.name = "PopulationLabel"
	_population_label.text = "0"
	var spacer := _ignore(Control.new())
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var save_state := _ignore(VBoxContainer.new())
	save_state.alignment = BoxContainer.ALIGNMENT_CENTER
	save_state.add_theme_constant_override("separation", 0)
	row.add_child(save_state)
	_slot_label = UiTheme.label("", "DimLabel")
	_slot_label.name = "SlotLabel"
	_slot_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	HoverTip.set_hint(_slot_label, "The save slot this tower was last saved to or loaded from")
	save_state.add_child(_slot_label)
	_dirty_label = UiTheme.label("", "DimLabel")
	_dirty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	save_state.add_child(_dirty_label)
	undo_button = _bar_button(row, "Undo", "Undo last construction or demolition (Ctrl+Z)", undo_pressed)
	redo_button = _bar_button(row, "Redo", "Redo (Ctrl+Y or Ctrl+Shift+Z)", redo_pressed)
	find_button = _bar_button(row, "Find", "Find Shano or anyone by name (Ctrl+F)", find_pressed)
	find_button.name = "FindButton"
	finances_button = _bar_button(row, "Finances", "Accounts, occupancy and traffic (B)", finances_pressed)
	save_button = _bar_button(row, "Save", "Save the game (Ctrl+S)", save_pressed)
	menu_button = _bar_button(row, "Menu", "Pause menu (Esc)", menu_pressed)


## Clock and time controls: at the foot of the inspector column, under the cursor position.
func _build_time_panel(parent: Control) -> void:
	time_panel = PanelContainer.new()
	time_panel.name = "TimePanel"
	time_panel.theme_type_variation = "Flat"
	parent.add_child(time_panel)
	var rows := _ignore(VBoxContainer.new())
	rows.add_theme_constant_override("separation", 4)
	time_panel.add_child(rows)
	var row := _ignore(HBoxContainer.new())
	rows.add_child(row)
	clock_label = _stat(row, "TIME")
	clock_label.name = "ClockLabel"
	clock_label.custom_minimum_size = Vector2(118, 0)
	var speeds := _ignore(HBoxContainer.new())
	speeds.name = "SpeedButtons"
	speeds.add_theme_constant_override("separation", 4)
	rows.add_child(speeds)
	var hints := {
		SimClock.Speed.PAUSED: "Pause time (Space)",
		SimClock.Speed.NORMAL: "Normal speed: 30 game seconds per second ([ or , to slow down)",
		SimClock.Speed.FAST: "3× speed (] or . to speed up)",
		SimClock.Speed.FASTEST: "10× speed: a game hour every 12 seconds",
	}
	for sp: int in [SimClock.Speed.PAUSED, SimClock.Speed.NORMAL, SimClock.Speed.FAST, SimClock.Speed.FASTEST]:
		var b := UiTheme.button("II" if sp == SimClock.Speed.PAUSED else SimClock.SPEED_LABELS[sp])
		b.name = "Speed%d" % sp
		b.toggle_mode = true
		b.button_group = _speed_group
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(36, 0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		HoverTip.set_hint(b, hints[sp])
		var value := sp
		b.pressed.connect(func() -> void: speed_selected.emit(value))
		speeds.add_child(b)
		speed_buttons[sp] = b
	speed_buttons[SimClock.Speed.NORMAL].set_pressed_no_signal(true)


func _stat(row: HBoxContainer, caption: String) -> Label:
	var box := _ignore(VBoxContainer.new())
	box.add_theme_constant_override("separation", -2)
	box.add_child(UiTheme.label(caption, "CaptionLabel"))
	var value := UiTheme.label("$0", "ValueLabel")
	box.add_child(value)
	row.add_child(box)
	return value


func _bar_button(row: HBoxContainer, text: String, tip: String, sig: Signal) -> Button:
	var b := UiTheme.button(text)
	b.name = text + "Button"
	# HUD buttons don't take keyboard focus: every action has a hotkey, and focus would
	# otherwise steal the arrow keys used for panning.
	b.focus_mode = Control.FOCUS_NONE
	HoverTip.set_hint(b, tip)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(func() -> void: sig.emit())
	row.add_child(b)
	return b


func _build_tool_bar(parent: Control) -> void:
	build_bar = PanelContainer.new()
	build_bar.name = "BuildBar"
	build_bar.theme_type_variation = "Flat"
	build_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(build_bar)
	var row := _ignore(HBoxContainer.new())
	row.add_theme_constant_override("separation", 4)
	build_bar.add_child(row)
	_add_tool(row, TOOL_SELECT, "Select", "Inspect", "Q", "select")
	row.add_child(VSeparator.new())
	var key := 1
	for id: String in rules.type_ids():
		var t := rules.get_type(id)
		var price := Money.format(t.cost_for(t.default_height()))
		if t.is_lift():
			price += "+" # base price for the shortest shaft; each extra floor costs more
		_add_tool(row, id, t.tool_name(), price, str(key), id, t.display_name)
		key += 1
	row.add_child(VSeparator.new())
	_add_tool(row, TOOL_DEMOLISH, "Demolish", "Remove", "X", "demolish")


func _add_tool(row: HBoxContainer, tool_id: String, title: String, subtitle: String, key: String, icon: String, full_name: String = "") -> void:
	var b := Button.new()
	b.name = "Tool_" + tool_id
	b.toggle_mode = true
	b.button_group = _group
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(TOOL_MIN_WIDTH, 56)
	HoverTip.set_hint(b, "%s (%s)" % [full_name if not full_name.is_empty() else title, key])
	var content := _ignore(HBoxContainer.new())
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 6
	content.offset_right = -4
	content.add_theme_constant_override("separation", 5)
	content.add_child(ToolIcon.new(icon))
	var text := VBoxContainer.new()
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.add_theme_constant_override("separation", -3)
	var tl := UiTheme.label(title)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sl := UiTheme.label("%s · %s" % [key, subtitle], "DimLabel")
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.add_child(tl)
	text.add_child(sl)
	_tool_subtitles.append(sl)
	content.add_child(text)
	b.add_child(content)
	# Size the button to its content so labels are never clipped (re-evaluated whenever the
	# content's minimum size changes, e.g. once fonts are resolved).
	var fit := func() -> void:
		b.custom_minimum_size.x = maxf(TOOL_COMPACT_MIN_WIDTH if compact_tools else TOOL_MIN_WIDTH, content.get_combined_minimum_size().x + 10.0)
	content.minimum_size_changed.connect(fit)
	fit.call_deferred()
	b.pressed.connect(func() -> void: tool_selected.emit(tool_id))
	row.add_child(b)
	tool_buttons[tool_id] = b


func _build_info_panel(parent: Control) -> void:
	info_panel = PanelContainer.new()
	info_panel.name = "InfoPanel"
	info_panel.theme_type_variation = "Flat"
	info_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(info_panel)
	var col := _ignore(VBoxContainer.new())
	col.add_theme_constant_override("separation", 6)
	info_panel.add_child(col)
	_info_title = UiTheme.label("", "HeadingLabel")
	col.add_child(_info_title)
	_info_body = UiTheme.label("")
	_info_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_body.custom_minimum_size = Vector2(COLUMN_WIDTH - 40.0, 0)
	_info_body.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	col.add_child(_info_body)
	_info_live = UiTheme.label("")
	_info_live.name = "InfoLive"
	_info_live.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_live.custom_minimum_size = Vector2(COLUMN_WIDTH - 40.0, 0)
	_info_live.add_theme_color_override("font_color", UiTheme.TEXT)
	_info_live.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_info_live.visible = false
	_info_live_box = MarginContainer.new()
	_info_live_box.name = "InfoLiveBox"
	_info_live_box.add_theme_constant_override("margin_top", 8)
	_info_live_box.visible = false
	_info_live_box.add_child(_info_live)
	col.add_child(_info_live_box)
	# U3 links to related structures, straight under the description so they are visible as the
	# inspector opens (above the lift buttons and their reasons).
	_person_row = VBoxContainer.new()
	_person_row.name = "PersonNameRow"
	_person_row.add_theme_constant_override("separation", 4)
	_person_row.visible = false
	person_name_edit = LineEdit.new()
	person_name_edit.name = "PersonNameEdit"
	person_name_edit.placeholder_text = "Type a name, then press Enter"
	person_name_edit.max_length = TowerSim.MAX_NAME_LENGTH + 8 # room to type spaces that get tidied
	person_name_edit.custom_minimum_size = Vector2(COLUMN_WIDTH - 40.0, 0)
	person_name_edit.text_submitted.connect(func(text: String) -> void:
		if shown_person_id != 0:
			person_rename_requested.emit(shown_person_id, text))
	_person_row.add_child(person_name_edit)
	_person_error = UiTheme.label("")
	_person_error.name = "PersonNameError"
	_person_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_person_error.custom_minimum_size = Vector2(COLUMN_WIDTH - 40.0, 0)
	_person_error.add_theme_color_override("font_color", UiTheme.NEGATIVE.lightened(0.2))
	_person_error.visible = false
	_person_row.add_child(_person_error)
	col.add_child(_person_row)
	_person_follow = UiTheme.button("Follow")
	_person_follow.name = "PersonFollowButton"
	_person_follow.focus_mode = Control.FOCUS_NONE
	_person_follow.visible = false
	_person_follow.pressed.connect(func() -> void:
		if shown_person_id != 0:
			follow_toggled.emit(shown_person_id))
	col.add_child(_person_follow)
	_links = VBoxContainer.new()
	_links.name = "InspectorLinks"
	_links.add_theme_constant_override("separation", 4)
	_links.visible = false
	col.add_child(_links)
	_info_demolish = UiTheme.button("Demolish this room", "DangerButton")
	_info_demolish.name = "InfoDemolishButton"
	_info_demolish.focus_mode = Control.FOCUS_NONE
	_info_demolish.pressed.connect(func() -> void: demolish_selected_pressed.emit())
	_lift_row = GridContainer.new()
	_lift_row.name = "LiftResizeButtons"
	_lift_row.columns = 2
	_lift_row.add_theme_constant_override("h_separation", 6)
	_lift_row.add_theme_constant_override("v_separation", 6)
	_lift_row.visible = false
	for spec: Array in [["extend_up", "Extend up"], ["extend_down", "Extend down"],
			["shorten_top", "Shorten top"], ["shorten_bottom", "Shorten bottom"]]:
		var b := UiTheme.button(spec[1])
		b.name = "Lift_" + spec[0]
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_lift_row.add_child(b)
		lift_buttons[spec[0]] = b
	col.add_child(_lift_row)
	_lift_reasons = UiTheme.label("")
	_lift_reasons.name = "LiftReasons"
	_lift_reasons.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lift_reasons.custom_minimum_size = Vector2(COLUMN_WIDTH - 40.0, 0)
	_lift_reasons.add_theme_color_override("font_color", UiTheme.NEGATIVE.lightened(0.2))
	_lift_reasons.visible = false
	col.add_child(_lift_reasons)
	_floor_box = VBoxContainer.new()
	_floor_box.name = "LiftFloorService"
	_floor_box.add_theme_constant_override("separation", 4)
	_floor_box.visible = false
	var floor_heading := UiTheme.label("Stops at (click to change):")
	floor_heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	floor_heading.custom_minimum_size = Vector2(COLUMN_WIDTH - 40.0, 0)
	floor_heading.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	_floor_box.add_child(floor_heading)
	_floor_grid = GridContainer.new()
	_floor_grid.name = "LiftFloorButtons"
	_floor_grid.columns = 8
	_floor_grid.add_theme_constant_override("h_separation", 3)
	_floor_grid.add_theme_constant_override("v_separation", 3)
	_floor_box.add_child(_floor_grid)
	_floor_reasons = UiTheme.label("")
	_floor_reasons.name = "LiftFloorReasons"
	_floor_reasons.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_floor_reasons.custom_minimum_size = Vector2(COLUMN_WIDTH - 40.0, 0)
	_floor_reasons.add_theme_color_override("font_color", UiTheme.NEGATIVE.lightened(0.2))
	_floor_reasons.visible = false
	_floor_box.add_child(_floor_reasons)
	_info_move_flight = UiTheme.button("Move this flight")
	_info_move_flight.name = "InfoMoveFlightButton"
	_info_move_flight.focus_mode = Control.FOCUS_NONE
	_info_move_flight.visible = false
	_info_move_flight.pressed.connect(func() -> void:
		if _move_flight_room != -1:
			move_flight_pressed.emit(_move_flight_room))
	col.add_child(_info_move_flight)
	col.add_child(_info_demolish)
	# B3.3: after Demolish, so the controls above keep their place in the column.
	col.add_child(_floor_box)


func _build_overlays() -> void:
	_fps = UiTheme.label("", "DimLabel")
	_fps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fps)
	_fps.position = Vector2(14, 70)
	_fps.visible = false
	_tip = PanelContainer.new()
	_tip.theme_type_variation = "Tooltip"
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.visible = false
	_tip_label = UiTheme.label("")
	_tip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.add_child(_tip_label)
	add_child(_tip)


# --- updates ----------------------------------------------------------------------------------

func update_money(state: TowerState) -> void:
	_balance_label.text = Money.format(state.balance)



## The inspector's current text (for tests and QA).
func info_text() -> String:
	return _info_body.text + ("\n\n" + _info_live.text if _info_live_box.visible and _info_live.visible else "")


func info_title_text() -> String:
	return _info_title.text


func info_demolish_button() -> Button:
	return _info_demolish


## Office staff and residents living or working in the tower (visitors not counted).
func set_population(n: int) -> void:
	var text := str(n)
	if _population_label.text != text:
		_population_label.text = text


## Shows the game time (updated when the minute changes).
func set_clock(clock: SimClock) -> void:
	var minute := clock.seconds / 60
	if minute == _clock_shown:
		return
	_clock_shown = minute
	clock_label.text = clock.label()


func set_speed(sp: int) -> void:
	for id: int in speed_buttons:
		speed_buttons[id].set_pressed_no_signal(id == sp)
	clock_label.add_theme_color_override("font_color", UiTheme.ACCENT if sp == SimClock.Speed.PAUSED else UiTheme.TEXT)


## `slot`: the save slot the open tower belongs to, 0 when it has never been saved or loaded.
func set_slot(slot: int) -> void:
	_slot_label.text = "Slot %d" % slot if slot > 0 else "Not saved yet"


func set_unsaved(unsaved: bool) -> void:
	_dirty_label.text = "Unsaved changes" if unsaved else ""


func set_history(can_undo: bool, can_redo: bool) -> void:
	undo_button.disabled = not can_undo
	redo_button.disabled = not can_redo


func set_active_tool(tool_id: String) -> void:
	# set_pressed_no_signal does not update the ButtonGroup, so set every button explicitly.
	for id: String in tool_buttons:
		tool_buttons[id].set_pressed_no_signal(id == tool_id)
	if tool_id == TOOL_SELECT:
		show_info("Select", "Click a room or a person to inspect it. Ctrl+F: find Shano or anyone you have named.\n\nDrag to pan the view (also middle/right drag, WASD or arrows; hold Space and drag with any tool) · Mouse wheel: zoom · Home: reset view · F1: all controls.", false)
	elif tool_id == TOOL_DEMOLISH:
		show_info("Demolish", "Click a room to remove it. You receive a %d%% refund of its construction cost.\n\nRooms that support other rooms cannot be removed until those rooms are gone (the rooms above, or for a basement, the levels below it).\n\nLobby sections built side by side form one lobby. Demolishing removes the whole lobby in one step, and only once nothing stands on or below any part of it." % rules.refund_percent, false)
	else:
		var t := rules.get_type(tool_id)
		if t.is_lift():
			show_info(t.display_name, "%s\n\nCost: %s + %s per floor\n%d bays · %d to %d floors · %s\n\nPress on one end floor, drag to the other, release (a click builds %d floors). Esc cancels.\nOne car serves every floor the shaft spans. Later, in the Select tool, drag the handles at its top and bottom ends (or use the inspector buttons) to extend or shorten it." % [
				t.description, Money.format(t.cost), Money.format(t.cost_per_floor), t.width_bays, t.min_height, t.max_height,
				t.floor_rule_text(), t.min_height], false)
		elif t.is_stairs():
			show_info(t.display_name, "%s\n\nCost: %s\nWidth: %d bays · links a floor with the one above\nPlacement: %s (lower floor)\nDemolition refund: %s\n\nLeft click on the lower floor to build · Right click or Esc to cancel." % [
				t.description, Money.format(t.cost), t.width_bays, t.floor_rule_text(), Money.format(rules.refund_for(t.id))], false)
		else:
			show_info(t.display_name, "%s\n\nCost: %s\nWidth: %d bays\nPlacement: %s\nDemolition refund: %s\n\nLeft click to build · Right click or Esc to cancel." % [
				t.description, Money.format(t.cost), t.width_bays, t.floor_rule_text(), Money.format(rules.refund_for(t.id))], false)


## Sizes the live block for rooms of type `t`: as many lines as the longest text of each line
## slot wraps to at the block's width, and never more (RoomStatus.live_line_choices). Hidden for
## types without live figures. Only re-measured when the type changes.
func _size_live_block(t: RoomType) -> void:
	# The details label shares the column and is always laid out (the live label may not be yet).
	var width := maxf(_info_body.size.x, _info_live.custom_minimum_size.x)
	var key := "%s@%d" % [t.id, roundi(width)]
	if key == _live_sized_for:
		return
	_live_sized_for = key
	var font := _info_live.get_theme_font("font")
	var font_size := _info_live.get_theme_font_size("font_size")
	var line_h := font.get_height(font_size)
	var lines := 0
	for choices: PackedStringArray in RoomStatus.live_line_choices(t):
		var most := 1
		for c: String in choices:
			var h := font.get_multiline_string_size(c, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, -1,
					TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE).y
			most = maxi(most, roundi(h / line_h))
		lines += most
	_info_live.visible = lines > 0
	_info_live_box.visible = lines > 0
	_info_live.max_lines_visible = lines if lines > 0 else -1
	var spacing := _info_live.get_theme_constant("line_spacing")
	_info_live.custom_minimum_size.y = lines * line_h + maxi(lines - 1, 0) * spacing if lines > 0 else 0.0


func show_info(title: String, body: String, demolish_button: bool) -> void:
	_hide_person()
	_set_info_text(title, body, demolish_button)
	_set_links([])
	_lift_row.visible = false
	_lift_reasons.visible = false
	_info_move_flight.visible = false
	_move_flight_room = -1
	_info_live.visible = false
	_info_live_box.visible = false
	_live_sized_for = ""


## Title, details and demolish button only. Room inspectors refresh through this a few times a
## second, so it never hides, re-shows or rebuilds a control (a hidden button drops its press).
func _set_info_text(title: String, body: String, demolish_button: bool) -> void:
	if _info_title.text != title:
		_info_title.text = title
	if _info_body.text != body:
		_info_body.text = body
	_info_demolish.visible = demolish_button


## `live`: current figures from the simulation (RoomStatus), shown under the room details.
## F2/N2: the inspector for one person: their name as the title, role, place and what they are
## doing, and a name field for workers and residents (the founder's name is permanent). Called a
## few times a second while time runs; the field is refilled only when another person is shown.
func show_person_info(sim: TowerSim, state: TowerState, p: Person) -> void:
	var fresh := shown_person_id != p.id
	if fresh:
		show_info("", "", false)
		shown_person_id = p.id
		_person_error.visible = false
	_set_info_text(sim.person_name(p), PersonStatus.describe(sim, state, p), false)
	var editable := sim.can_rename(p)
	_person_follow.visible = true
	_refresh_follow_button()
	_person_row.visible = editable
	person_name_edit.editable = editable
	if fresh:
		person_name_edit.text = sim.names.get(p.id, "")


## After a rename attempt: "" clears the reason and shows the accepted name in the field.
func set_person_name_result(error: String, accepted: String) -> void:
	_person_error.text = error
	_person_error.visible = error != ""
	if error == "":
		person_name_edit.text = accepted


func person_error_text() -> String:
	return _person_error.text if _person_error.visible else ""


func _hide_person() -> void:
	if shown_person_id == 0:
		return
	shown_person_id = 0
	_person_row.visible = false
	_person_follow.visible = false
	_person_error.visible = false
	if person_name_edit.has_focus():
		person_name_edit.release_focus()


## The inspector's links to related structures (U3): a shaft links to every lobby it stands in,
## a lobby to every shaft standing in it. Empty when there are none.
func inspector_link_buttons() -> Array[Button]:
	var out: Array[Button] = []
	if _links.visible:
		for c: Node in _links.get_children():
			if c is Button and not c.is_queued_for_deletion():
				out.append(c)
	return out


func _set_links(links: Array[Array]) -> void:
	if links == _link_specs and _links.get_child_count() == links.size():
		return # same targets and labels: keep the buttons (and any press in progress)
	_link_specs = links.duplicate(true)
	for c: Node in _links.get_children():
		_links.remove_child(c)
		c.queue_free()
	for link: Array in links:
		var b := UiTheme.button(link[0])
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART # long titles wrap, never clip
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id: int = link[1]
		b.pressed.connect(func() -> void: select_room_pressed.emit(id))
		HoverTip.set_hint(b, link[0])
		_links.add_child(b)
	_links.visible = not links.is_empty()


## Links for the inspector of `room`: [text, room id] pairs.
func _links_for(state: TowerState, room: RoomInstance) -> Array[Array]:
	var links: Array[Array] = []
	if rules.get_type(room.type_id).is_lift():
		for group: Array in state.lobby_groups_for_shaft(room.id):
			var typed: Array[RoomInstance] = []
			typed.assign(group)
			links.append(["Select %s" % state.lobby_title(typed), typed[0].id])
		# U4: grandfathered close neighbours, then the rooms it passes through.
		for pair: Array in state.close_pairs():
			var other_id: int = pair[1] if pair[0] == room.id else (pair[0] if pair[1] == room.id else -1)
			var other := state.get_room(other_id)
			if other != null:
				links.append(["Select %s" % _shaft_title(other), other.id])
		var crossed := LiftPlanner.crossed_rooms(state, room.bay, room.floor_index, room.width, room.height)
		for r: RoomInstance in crossed.slice(0, MAX_ROOM_LINKS):
			links.append(["Select %s, %s, bays %d–%d" % [rules.get_type(r.type_id).display_name, _floors_text(r.floor_index, r.floor_index),
					r.bay, r.end_bay() - 1], r.id])
	elif room.type_id == TowerState.LOBBY_TYPE:
		for shaft: RoomInstance in state.shafts_in_group(state.lobby_group(room.id)):
			links.append(["Select %s" % _shaft_title(shaft), shaft.id])
	else:
		for shaft: RoomInstance in LiftPlanner.shafts_crossing(state, room):
			links.append(["Select %s" % _shaft_title(shaft), shaft.id])
	return links


## Room links listed under a shaft (the rest are named in its text).
const MAX_ROOM_LINKS := 6


## "Lift Shaft, floors G–4, bays 10–12".
func _shaft_title(shaft: RoomInstance) -> String:
	return "%s, floors %s–%s, bays %d–%d" % [rules.get_type(shaft.type_id).display_name,
			Floors.label(shaft.floor_index), Floors.label(shaft.top_floor()), shaft.bay, shaft.end_bay() - 1]


func _floors_text(lo: int, hi: int) -> String:
	return "floor %s" % Floors.label(lo) if lo == hi else "floors %s–%s" % [Floors.label(lo), Floors.label(hi)]


## U4 inspector lines: a room crossed by shafts says so; a shaft lists the rooms it passes through
## and any grandfathered close neighbour.
func _crossing_lines(state: TowerState, room: RoomInstance) -> String:
	var lines: PackedStringArray = []
	var t := rules.get_type(room.type_id)
	if t.is_lift():
		var crossed := LiftPlanner.crossed_rooms(state, room.bay, room.floor_index, room.width, room.height)
		var passes := LiftPlanner.passes_text(state, crossed)
		if passes != "":
			lines.append(passes)
		if crossed.size() > MAX_ROOM_LINKS:
			lines.append("Links below: the first %d, going up." % MAX_ROOM_LINKS)
		for pair: Array in state.close_pairs():
			var other_id: int = pair[1] if pair[0] == room.id else (pair[0] if pair[1] == room.id else -1)
			var other := state.get_room(other_id)
			if other != null:
				lines.append("Closer than the %d-bay spacing to %s (bays %d–%d) on %s; built before the rule." % [
						rules.lift_min_gap_bays, rules.get_type(other.type_id).display_name, other.bay, other.end_bay() - 1,
						_floors_text(pair[2], pair[3])])
	elif room.type_id != TowerState.LOBBY_TYPE:
		var spans: PackedStringArray = []
		for shaft: RoomInstance in LiftPlanner.shafts_crossing(state, room):
			spans.append("%d–%d" % [shaft.bay, shaft.end_bay() - 1])
		if spans.size() == 1:
			lines.append("A lift passes through (bays %s). The room stays open." % spans[0])
		elif spans.size() > 1:
			lines.append("Lifts pass through (bays %s). The room stays open." % ", ".join(spans))
	return "\n".join(lines)


func show_room_info(state: TowerState, room: RoomInstance, live: String = "") -> void:
	_hide_person()
	var t := rules.get_type(room.type_id)
	var place := "%s, bays %d–%d" % [_floor_title(room.floor_index), room.bay, room.end_bay() - 1]
	if room.height > 1:
		place = "Floors %s–%s (%d floors), bays %d–%d" % [Floors.label(room.floor_index), Floors.label(room.top_floor()),
				room.height, room.bay, room.end_bay() - 1]
	var check := state.check_demolish(room.id)
	var cost := t.cost_for(room.height)
	var refund := rules.refund_for(room.type_id, room.height)
	var group := state.lobby_group(room.id)
	if room.type_id == TowerState.LOBBY_TYPE:
		# One connected lobby, whichever section was clicked (slice L).
		var last := group[group.size() - 1]
		place = "%s, bays %d–%d (%s)" % [_floor_title(room.floor_index), group[0].bay, last.end_bay() - 1,
				"1 section" if group.size() == 1 else "%d sections" % group.size()]
		cost = 0
		refund = 0
		for g: RoomInstance in group:
			cost += rules.get_type(g.type_id).cost_for(g.height)
			refund += rules.refund_for(g.type_id, g.height)
	var body := "%s · %s\n%s\n\nConstruction cost: %s\nRefund if demolished: %s" % [
		t.category, t.description.get_slice(".", 0), place, Money.format(cost), Money.format(refund)]
	if not check.is_ok():
		body += "\n\n" + check.message
	var money: PackedStringArray = []
	if t.rent_per_day > 0:
		money.append("Rent %s a day while let" % Money.format(t.rent_per_day))
	if t.revenue_per_guest > 0:
		money.append("Takings %s a visitor" % Money.format(t.revenue_per_guest))
	if t.upkeep_for(room.height) > 0:
		money.append("Upkeep %s a day" % Money.format(t.upkeep_for(room.height)))
	if not money.is_empty():
		body += "\n" + " · ".join(money)
	var crossing := _crossing_lines(state, room)
	if crossing != "":
		body += "\n\n" + crossing
	if t.is_lift() and not room.skip.is_empty():
		var names: PackedStringArray = []
		for f: int in room.skip:
			names.append(Floors.label(f))
		body += "\n\nPasses floor%s %s without stopping." % ["" if names.size() == 1 else "s", ", ".join(names)]
	_set_info_text(t.display_name, body, true)
	_set_links(_links_for(state, room))
	_size_live_block(t)
	if _info_live.text != live:
		_info_live.text = live
	_info_demolish.disabled = not check.is_ok()
	_info_demolish.text = "Demolish this lobby" if room.type_id == TowerState.LOBBY_TYPE \
			else ("Demolish this room" if not t.is_transport() else ("Demolish these stairs" if t.is_stairs() else "Demolish this %s" % t.display_name.to_lower()))
	if t.is_lift():
		_show_lift_buttons(state, room)
		_show_floor_service(state, room)
	else:
		_lift_row.visible = false
		_lift_reasons.visible = false
		_floor_box.visible = false
	_move_flight_room = room.id if t.is_stairs() else -1
	_info_move_flight.visible = t.is_stairs()
	if t.is_stairs():
		var label := "Move this flight (from %s)" % Money.format(rules.stair_move_fee)
		if _info_move_flight.text != label:
			_info_move_flight.text = label


## Lift inspector: each button moves one end by one floor. It is enabled only when that change is
## allowed (planned by ShaftResizePlan, the same plan the drag handles use); its hint shows the
## exact cost or refund, and every refusal is also written out under the buttons.
func _show_lift_buttons(state: TowerState, room: RoomInstance) -> void:
	_lift_row.visible = true
	var specs := {
		"extend_up": [ShaftResizePlan.End.TOP, room.top_floor() + 1],
		"extend_down": [ShaftResizePlan.End.BOTTOM, room.floor_index - 1],
		"shorten_top": [ShaftResizePlan.End.TOP, room.top_floor() - 1],
		"shorten_bottom": [ShaftResizePlan.End.BOTTOM, room.floor_index + 1],
	}
	var reasons: Array[String] = []
	for action: String in specs:
		var spec: Array = specs[action]
		var plan := ShaftResizePlan.make(state, room.id, spec[0], spec[1])
		var b := lift_buttons[action]
		b.disabled = not plan.changed
		var bottom := plan.bottom
		var height := plan.height
		if plan.changed:
			HoverTip.set_hint(b, "%s to floors %s–%s: %s" % [b.text, Floors.label(bottom), Floors.label(plan.top()),
					Money.format(plan.money_delta)])
		else:
			HoverTip.set_hint(b, plan.reason)
			reasons.append("%s: %s" % [b.text, plan.reason])
		for c: Dictionary in b.pressed.get_connections():
			b.pressed.disconnect(c["callable"])
		var room_id := room.id
		b.pressed.connect(func() -> void: lift_resize_pressed.emit(room_id, bottom, height))
	_lift_reasons.text = "\n".join(reasons)
	_lift_reasons.visible = not reasons.is_empty()


## B3.3: one toggle per floor the shaft spans, lowest first (pressed = it stops there). A floor it
## always stops at, or whose loss would cut off rooms people reach now, is disabled with the reason
## as its hint; those reasons are also written out under the toggles. The toggles are made again
## only when the shaft's span changes, so a click held across a live refresh lands.
func _show_floor_service(state: TowerState, room: RoomInstance) -> void:
	_floor_box.visible = true
	var key := [room.id, room.floor_index, room.height]
	if key != _floor_key:
		_floor_key = key
		for c: Node in _floor_grid.get_children():
			_floor_grid.remove_child(c)
			c.queue_free()
		_floor_buttons.clear()
		for f in range(room.floor_index, room.top_floor() + 1):
			var b := UiTheme.button(Floors.label(f), "FloorChip")
			b.name = "LiftFloor_%s" % Floors.label(f)
			b.toggle_mode = true
			b.focus_mode = Control.FOCUS_NONE
			b.custom_minimum_size = Vector2(26, 26)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var room_id := room.id
			var floor := f
			b.pressed.connect(func() -> void:
				floor_service_pressed.emit(room_id, floor, bool(b.get_meta("serve", false))))
			_floor_grid.add_child(b)
			_floor_buttons[f] = b
	var check_key := [state.layout_revision, room.id]
	if check_key != _floor_check_key:
		_floor_check_key = check_key
		_floor_checks.clear()
	var reasons: Array[String] = []
	for f: int in _floor_buttons:
		var b := _floor_buttons[f]
		var stops := room.stops_at(f)
		b.set_pressed_no_signal(stops)
		b.set_meta("serve", not stops)
		if not stops:
			b.disabled = false
			HoverTip.set_hint(b, "Floor %s: the lift passes it. Click to stop there again (free)." % Floors.label(f))
			continue
		if not _floor_checks.has(f):
			_floor_checks[f] = state.check_floor_service(room.id, f, false)
		var check: ActionResult = _floor_checks[f]
		b.disabled = not check.is_ok()
		if check.is_ok():
			HoverTip.set_hint(b, "Floor %s: the lift stops here. Click to pass it without stopping (free)." % Floors.label(f))
		else:
			HoverTip.set_hint(b, check.message)
			if check.code == ActionResult.Code.CUTS_OFF:
				reasons.append(check.message)
	_floor_reasons.text = "\n".join(reasons)
	_floor_reasons.visible = not reasons.is_empty()


## B3.3: the lift inspector's floor toggles by floor (empty unless a shaft is shown).
func floor_service_buttons() -> Dictionary[int, Button]:
	return _floor_buttons if _floor_box.visible else ({} as Dictionary[int, Button])


## B3.3: the visible reasons under the floor toggles ("" when none are shown).
func floor_service_reason_text() -> String:
	return _floor_reasons.text if _floor_box.visible and _floor_reasons.visible else ""


## The visible refusal reasons under the lift buttons ("" when none are shown).
func lift_reason_text() -> String:
	return _lift_reasons.text if _lift_reasons.visible else ""


## The live status block of the inspector, and its current text (tests and QA).
func live_label() -> Label:
	return _info_live


func live_text() -> String:
	return _info_live.text if _info_live.is_visible_in_tree() else ""


func lift_reason_label() -> Label:
	return _lift_reasons


## `avoid`: a screen area the tip must not cover when it can help it (U2: the lift shaft column
## being resized, so the floors previewed in it stay visible).
func show_cursor_tip(screen_pos: Vector2, text: String, ok: bool, avoid: Rect2 = Rect2()) -> void:
	_tip_label.text = text
	_tip_label.add_theme_color_override("font_color", UiTheme.TEXT if ok else UiTheme.NEGATIVE)
	_tip_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_tip_label.custom_minimum_size = Vector2.ZERO
	_tip.visible = true
	_tip.reset_size()
	if avoid.has_area() and visible:
		# Wrap to the wider side of the tower area beside `avoid`, so the tip fits there.
		var area := world_rect()
		var side := maxf(area.end.x - avoid.end.x, avoid.position.x - area.position.x) - 2.0 * TIP_GAP.x
		var pad := _tip.size - _tip_label.size
		if side > 160.0 and _tip.size.x > side:
			_tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_tip_label.custom_minimum_size = Vector2(side - pad.x, 0)
			_tip_label.size = Vector2(side - pad.x, 0)
			# The container's cached minimum only updates next frame: size the panel from the
			# label's wrapped height now, so every line fits from the first frame.
			_tip.size = Vector2(side, _tip_label.get_minimum_size().y + pad.y)
	_tip.global_position = _tip_position(screen_pos, _tip.size, avoid)


## Places the cursor tip beside the cursor without covering the info panel (whose instructions
## must stay readable) and without leaving the screen: below-right of the cursor first, then
## below-left, then beside the panel on the cursor's side.
const TIP_GAP := Vector2(18, 20)


func _tip_position(cursor: Vector2, tip_size: Vector2, avoid: Rect2 = Rect2()) -> Vector2:
	const GAP := TIP_GAP
	const MARGIN := 6.0
	var vp := get_viewport_rect().size
	var blocked := Rect2()
	if info_panel != null and info_panel.is_visible_in_tree():
		blocked = info_panel.get_global_rect().grow(MARGIN)
	var candidates: Array[Vector2] = []
	if avoid.has_area():
		var y := cursor.y - tip_size.y * 0.5
		candidates.append(Vector2(avoid.end.x + GAP.x, y))
		candidates.append(Vector2(avoid.position.x - GAP.x - tip_size.x, y))
	candidates.append(cursor + GAP)
	candidates.append(Vector2(cursor.x - GAP.x - tip_size.x, cursor.y + GAP.y))
	if blocked.has_area():
		candidates.append(Vector2(blocked.position.x - tip_size.x, cursor.y + GAP.y))
	# Beside an area to avoid (a shaft being resized), stay inside the tower area too.
	var bounds := Rect2(Vector2.ZERO, vp)
	if avoid.has_area() and visible:
		bounds = world_rect()
	var fallback := Vector2.ZERO
	for i in candidates.size():
		var p := candidates[i]
		p.x = clampf(p.x, bounds.position.x + MARGIN, maxf(bounds.position.x + MARGIN, bounds.end.x - tip_size.x - MARGIN))
		p.y = clampf(p.y, bounds.position.y + MARGIN, maxf(bounds.position.y + MARGIN, bounds.end.y - tip_size.y - MARGIN))
		if i == 0:
			fallback = p
		var r := Rect2(p, tip_size)
		if (not blocked.has_area() or not r.intersects(blocked)) and (not avoid.has_area() or not r.intersects(avoid)):
			return p
	return fallback


func hide_cursor_tip() -> void:
	_tip.visible = false


func cursor_tip_text() -> String:
	return _tip_label.text if _tip.visible else ""


func set_cursor_cell(cell: Vector2i, inside: bool, zoom: float) -> void:
	var where := ""
	if inside:
		where = _floor_title(cell.y) + " · Bay %d   " % cell.x
	_coords.text = "%sZoom %d%%" % [where, roundi(zoom * 100.0)]


func set_fps_visible(v: bool) -> void:
	_fps.visible = v


func _process(_delta: float) -> void:
	if _fps.visible:
		_fps.text = "%d FPS · %.1f ms" % [Engine.get_frames_per_second(), 1000.0 / maxf(1.0, Engine.get_frames_per_second())]


func toast(message: String, kind: ToastStack.Kind = ToastStack.Kind.INFO) -> void:
	toasts.push(message, kind)


## True when the pointer is outside the tower view area (over the top bar, the inspector column
## or the construction strip), so the world must ignore it.
func is_pointer_over_ui(screen_pos: Vector2) -> bool:
	if not is_visible_in_tree():
		return false
	if _follow_chip != null and _follow_chip.is_visible_in_tree() and _follow_chip.get_global_rect().has_point(screen_pos):
		return true # the Follow chip floats over the view
	return not world_rect().has_point(screen_pos)


## "Ground floor", "Floor 7", "Basement B2" for status lines.
static func _floor_title(floor_index: int) -> String:
	if floor_index == 0:
		return "Ground floor"
	if floor_index < 0:
		return "Basement %s" % Floors.label(floor_index)
	return "Floor %d" % floor_index
