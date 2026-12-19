## World camera: smooth zoom toward the cursor, drag/keyboard panning, clamped to the plot.
class_name CameraController
extends Camera2D

const MIN_ZOOM := 0.25
const MAX_ZOOM := 3.0
const ZOOM_STEP := 1.15
const PAN_SPEED := 900.0 # logical px per second at zoom 1
const MARGIN := Vector2(480, 360)

var bounds: Rect2 = Rect2(0, -2880, 2048, 2880)
var input_enabled: bool = true
var _target_zoom: float = 1.0
var _zoom_anchor_screen: Vector2 = Vector2.ZERO
var _zoom_anchor_world: Vector2 = Vector2.ZERO
var _anchored: bool = false
var _dragging: bool = false
var _home_position: Vector2 = Vector2.ZERO
var _home_zoom: float = 1.0


func _ready() -> void:
	position_smoothing_enabled = false
	ignore_rotation = true


func configure(plot_bounds: Rect2) -> void:
	bounds = plot_bounds
	_home_position = Vector2(bounds.get_center().x, -WorldGrid.FLOOR_H * 3.0)
	_home_zoom = 1.0
	reset_view(true)


func reset_view(instant: bool = false) -> void:
	_anchored = false
	_target_zoom = _home_zoom
	position = _home_position
	if instant:
		zoom = Vector2.ONE * _home_zoom
	_clamp()


func target_zoom() -> float:
	return _target_zoom


func zoom_by(factor: float, screen_anchor: Vector2) -> void:
	_target_zoom = clampf(_target_zoom * factor, MIN_ZOOM, MAX_ZOOM)
	_zoom_anchor_screen = screen_anchor
	_zoom_anchor_world = screen_to_world(screen_anchor)
	_anchored = true


func set_zoom_level(z: float) -> void:
	_target_zoom = clampf(z, MIN_ZOOM, MAX_ZOOM)
	_anchored = false


## Converts a viewport (logical) position to world space using the current position and zoom.
func screen_to_world(screen: Vector2) -> Vector2:
	return position + (screen - get_viewport_rect().size * 0.5) / zoom.x


func is_dragging() -> bool:
	return _dragging


func handle_input(event: InputEvent) -> bool:
	if not input_enabled:
		_dragging = false
		return false
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_by(pow(ZOOM_STEP, mb.factor if mb.factor > 0.0 else 1.0), mb.position)
			return true
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_by(1.0 / pow(ZOOM_STEP, mb.factor if mb.factor > 0.0 else 1.0), mb.position)
			return true
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = mb.pressed
			return true
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		position -= mm.relative / zoom.x
		_anchored = false
		_clamp()
		return true
	elif event is InputEventMagnifyGesture:
		var mg := event as InputEventMagnifyGesture
		zoom_by(mg.factor, mg.position)
		return true
	elif event is InputEventPanGesture:
		var pg := event as InputEventPanGesture
		position += pg.delta * 20.0 / zoom.x
		_clamp()
		return true
	return false


## Right-button drag panning is started by the game controller (right click also cancels tools).
func begin_drag() -> void:
	_dragging = true


func end_drag() -> void:
	_dragging = false


func _process(delta: float) -> void:
	if input_enabled and not _any_text_focus() and not Input.is_key_pressed(KEY_CTRL) and not Input.is_key_pressed(KEY_META):
		var dir := Vector2(
			Input.get_axis("cam_left", "cam_right"),
			Input.get_axis("cam_up", "cam_down"))
		if dir != Vector2.ZERO:
			position += dir.normalized() * PAN_SPEED * delta / zoom.x
			_anchored = false
	var current := zoom.x
	if not is_equal_approx(current, _target_zoom):
		var next := lerpf(current, _target_zoom, 1.0 - exp(-14.0 * delta))
		if absf(next - _target_zoom) < 0.0005:
			next = _target_zoom
		zoom = Vector2.ONE * next
		if _anchored:
			# Keep the world point under the cursor fixed while zooming.
			position = _zoom_anchor_world - (_zoom_anchor_screen - get_viewport_rect().size * 0.5) / next
	elif _anchored:
		_anchored = false
	_clamp()


func _clamp() -> void:
	var vp := get_viewport_rect().size / zoom.x
	var area := bounds.grow_individual(MARGIN.x, MARGIN.y, MARGIN.x, 300.0)
	var min_c := area.position + vp * 0.5
	var max_c := area.end - vp * 0.5
	var p := position
	p.x = area.get_center().x if min_c.x > max_c.x else clampf(p.x, min_c.x, max_c.x)
	p.y = area.get_center().y if min_c.y > max_c.y else clampf(p.y, min_c.y, max_c.y)
	position = p
	force_update_scroll()


func _any_text_focus() -> bool:
	var f := get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is TextEdit
