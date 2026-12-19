## Hover hints for buttons, drawn inside the UI layer instead of with Godot's tooltip popups.
##
## Why: with the official Godot 4.7.2 *release* export templates, every engine tooltip popup logs
## two "Attempt to disconnect a nonexistent connection" errors when it closes (the debug template
## and the editor do not). Reproduced with a minimal project; see docs/QA-REPORT-0.1.0.md. The
## errors are harmless but would fill a player's log and mask real errors in QA, so the game sets
## hints with HoverTip.set_hint() (never Control.tooltip_text) and shows them here. No Popup or
## Window is ever created.
##
## Behaviour matches a normal tooltip: shown after the mouse rests on a control for DELAY seconds,
## hidden as soon as the mouse leaves it, a mouse button is pressed, or the control disappears.
## Controls covered by a modal are never "hovered", so their hints never show through it.
class_name HoverTip
extends PanelContainer

const META := &"hover_hint"
const DELAY := 0.5
const GAP := Vector2(14, 22)
const MARGIN := 6.0

## Seconds the mouse must rest before the hint appears (tests may lower it).
var delay := DELAY

var _label: Label
var _target: Control
var _rest := 0.0
var _suppressed := false


## Gives `control` a hover hint and the same text as its accessibility description.
static func set_hint(control: Control, text: String) -> void:
	control.tooltip_text = ""
	control.set_meta(META, text)
	control.accessibility_description = text


static func hint_of(control: Control) -> String:
	return str(control.get_meta(META, "")) if control != null else ""


func _init() -> void:
	name = "HoverTip"
	theme_type_variation = "Tooltip"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	z_index = 100
	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		# Clicking dismisses the hint until the mouse moves onto another control.
		_suppressed = true
		_hide()


## The text currently shown, or "" when hidden (for tests and QA).
func shown_text() -> String:
	return _label.text if visible else ""


func _process(delta: float) -> void:
	var hovered := _hint_owner(get_viewport().gui_get_hovered_control())
	if hovered != _target:
		_target = hovered
		_rest = 0.0
		_suppressed = false
		_hide()
	if _target == null or _suppressed or not _target.is_visible_in_tree():
		_hide()
		return
	_rest += delta
	if _rest < delay:
		return
	var text := hint_of(_target)
	if not visible or _label.text != text:
		_label.text = text
		visible = true
		reset_size()
		_place(get_viewport().get_mouse_position())


## The nearest control at or above `c` that has a hint (hints on a button cover its children).
func _hint_owner(c: Control) -> Control:
	while c != null:
		if not hint_of(c).is_empty():
			return c
		c = c.get_parent() as Control
	return null


func _place(cursor: Vector2) -> void:
	var vp := get_viewport_rect().size
	var p := cursor + GAP
	if p.x + size.x > vp.x - MARGIN:
		p.x = cursor.x - GAP.x - size.x
	if p.y + size.y > vp.y - MARGIN:
		p.y = cursor.y - GAP.y - size.y
	p.x = clampf(p.x, MARGIN, maxf(MARGIN, vp.x - size.x - MARGIN))
	p.y = clampf(p.y, MARGIN, maxf(MARGIN, vp.y - size.y - MARGIN))
	global_position = p


func _hide() -> void:
	visible = false
