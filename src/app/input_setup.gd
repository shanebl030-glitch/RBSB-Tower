## Registers the game's input actions at startup (keyboard and mouse bindings).
class_name InputSetup
extends RefCounted

## Number-key build tools (1..TOOL_KEYS), in catalogue order.
const TOOL_KEYS := 7


static func ensure_actions() -> void:
	_add("cam_left", [_key(KEY_A), _key(KEY_LEFT)])
	_add("cam_right", [_key(KEY_D), _key(KEY_RIGHT)])
	_add("cam_up", [_key(KEY_W), _key(KEY_UP)])
	_add("cam_down", [_key(KEY_S), _key(KEY_DOWN)])
	_add("zoom_in", [_key(KEY_EQUAL), _key(KEY_KP_ADD), _key(KEY_PLUS)])
	_add("zoom_out", [_key(KEY_MINUS), _key(KEY_KP_SUBTRACT)])
	_add("reset_view", [_key(KEY_HOME)])
	_add("toggle_fullscreen", [_key(KEY_F11)])
	_add("undo", [_key(KEY_Z, true)])
	_add("redo", [_key(KEY_Y, true), _key(KEY_Z, true, true)])
	_add("save_game", [_key(KEY_S, true)])
	_add("find_people", [_key(KEY_F, true)])
	_add("load_game", [_key(KEY_O, true)])
	_add("tool_select", [_key(KEY_Q)])
	_add("tool_1", [_key(KEY_1), _key(KEY_KP_1)])
	_add("tool_2", [_key(KEY_2), _key(KEY_KP_2)])
	_add("tool_3", [_key(KEY_3), _key(KEY_KP_3)])
	_add("tool_4", [_key(KEY_4), _key(KEY_KP_4)])
	_add("tool_5", [_key(KEY_5), _key(KEY_KP_5)])
	_add("tool_6", [_key(KEY_6), _key(KEY_KP_6)])
	_add("tool_7", [_key(KEY_7), _key(KEY_KP_7)]) # M3: Manager's Office
	_add("tool_demolish", [_key(KEY_X), _key(KEY_DELETE)])
	_add("open_finances", [_key(KEY_B)])
	_add("toggle_grid", [_key(KEY_G)])
	# QA/review aid (P2): the labelled diagnostic overlay of lifts and travellers.
	_add("toggle_diagnostics", [_key(KEY_F3)])
	_add("show_help", [_key(KEY_F1)])
	_add("toggle_pause", [_key(KEY_SPACE), _key(KEY_PAUSE)])
	_add("speed_up", [_key(KEY_BRACKETRIGHT), _key(KEY_PERIOD)])
	_add("speed_down", [_key(KEY_BRACKETLEFT), _key(KEY_COMMA)])
	_add("cancel", [_key(KEY_ESCAPE)])


static func _add(action: StringName, events: Array[InputEvent]) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for e: InputEvent in events:
		InputMap.action_add_event(action, e)


static func _key(code: Key, ctrl: bool = false, shift: bool = false) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.ctrl_pressed = ctrl
	e.command_or_control_autoremap = ctrl
	e.shift_pressed = shift
	return e
