## World camera: smooth zoom toward the cursor, drag/keyboard panning, clamped to the plot.
##
## The tower is shown only in the *view area*: the part of the window not covered by the docked
## HUD (top bar, inspector column, construction strip). Clamping, Home framing and zooming
## without a cursor are computed for that area, so no built cell is ever stuck behind docked UI.
## `position` keeps Camera2D's meaning (the world point at the window centre), so the
## screen↔world mapping is the canvas transform at every window size and UI scale.
class_name CameraController
extends Camera2D

## Emitted when the player moves the view by hand (drag, touchpad, touch or keys); Follow
## Person stops then. Scripted moves (centre_on, zoom) do not emit it.
signal panned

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
## Returns the view area in viewport (logical) coordinates; an empty rect means the whole window.
var view_source: Callable = Callable()
var _last_view: Rect2 = Rect2()
var _last_vp: Vector2 = Vector2.ZERO
## The view area currently used (viewport coordinates).
var view_rect: Rect2:
	get = _get_view_rect


func _ready() -> void:
	position_smoothing_enabled = false
	ignore_rotation = true


func configure(plot_bounds: Rect2) -> void:
	bounds = plot_bounds
	_home_position = Vector2(bounds.get_center().x, -WorldGrid.FLOOR_H * 3.0)
	_home_zoom = 1.0
	reset_view(true)


func reset_view(instant: bool = false) -> void:
	_target_zoom = _home_zoom
	if instant:
		zoom = Vector2.ONE * _home_zoom
	centre_on(_home_position)


## The world point Home frames at the centre of the view area.
func home_point() -> Vector2:
	return _home_position


## Puts `world` at the centre of the view area (kept there while a zoom is still easing in).
func centre_on(world: Vector2) -> void:
	var c := _get_view_rect().get_center()
	position = world - (c - _vp_size() * 0.5) / zoom.x
	_anchored = not is_equal_approx(zoom.x, _target_zoom)
	_zoom_anchor_screen = c
	_zoom_anchor_world = world
	_clamp()


func target_zoom() -> float:
	return _target_zoom


func zoom_by(factor: float, screen_anchor: Vector2) -> void:
	_target_zoom = clampf(_target_zoom * factor, MIN_ZOOM, MAX_ZOOM)
	_zoom_anchor_screen = screen_anchor
	_zoom_anchor_world = screen_to_world(screen_anchor)
	_anchored = true


## Zooms about the centre of the view area (keyboard zoom, scripted views).
func set_zoom_level(z: float) -> void:
	_target_zoom = clampf(z, MIN_ZOOM, MAX_ZOOM)
	var c := _get_view_rect().get_center()
	_zoom_anchor_screen = c
	_zoom_anchor_world = screen_to_world(c)
	_anchored = true


## Every pan (left/Space drag, middle and right drag, touchpad pan gesture) goes through here:
## moves the view by `screen_delta` (the content follows the pointer) and clamps. If a wheel
## zoom is still easing, it carries on to its target anchored at `pointer`, so the point under
## the pointer stays there: the pan is kept and nothing snaps back to the old anchor.
func pan_by(screen_delta: Vector2, pointer: Vector2) -> void:
	position -= screen_delta / zoom.x
	_clamp()
	_rebase_anchor(pointer)
	if screen_delta != Vector2.ZERO:
		panned.emit()


## Re-anchors a zoom in progress at `screen` with whatever world point is there now.
func _rebase_anchor(screen: Vector2) -> void:
	if not is_equal_approx(zoom.x, _target_zoom):
		_anchored = true
		_zoom_anchor_screen = screen
		_zoom_anchor_world = screen_to_world(screen)
	else:
		_anchored = false


## Converts a viewport (logical) position to world space using the current position and zoom.
func screen_to_world(screen: Vector2) -> Vector2:
	return position + (screen - _vp_size() * 0.5) / zoom.x


## Inverse of screen_to_world.
func world_to_screen(world: Vector2) -> Vector2:
	return (world - position) * zoom.x + _vp_size() * 0.5


## The world rectangle visible in the view area.
func view_world_rect() -> Rect2:
	var r := _get_view_rect()
	var a := screen_to_world(r.position)
	return Rect2(a, r.size / zoom.x)


func clamp_now() -> void:
	_clamp()


func _vp_size() -> Vector2:
	return get_viewport_rect().size if is_inside_tree() else Vector2(1024, 720)


func _get_view_rect() -> Rect2:
	var full := Rect2(Vector2.ZERO, _vp_size())
	if view_source.is_valid():
		var r: Rect2 = view_source.call()
		if r.has_area():
			r = r.intersection(full)
			if r.has_area():
				return r
	return full


## Keeps the world point at the centre of the view area in place when the window or the
## docked UI changes size (resize, fullscreen, UI scale).
func _follow_view_changes() -> void:
	var r := _get_view_rect()
	var vp := _vp_size()
	if _last_vp != Vector2.ZERO and (not r.is_equal_approx(_last_view) or not vp.is_equal_approx(_last_vp)):
		var focus := position + (_last_view.get_center() - _last_vp * 0.5) / zoom.x
		position = focus - (r.get_center() - vp * 0.5) / zoom.x
		if _anchored:
			_zoom_anchor_screen = r.get_center() if _zoom_anchor_screen == _last_view.get_center() else _zoom_anchor_screen
	_last_view = r
	_last_vp = vp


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
		pan_by(mm.relative, mm.position)
		return true
	elif event is InputEventMagnifyGesture:
		var mg := event as InputEventMagnifyGesture
		zoom_by(mg.factor, mg.position)
		return true
	elif event is InputEventPanGesture:
		var pg := event as InputEventPanGesture
		pan_by(-pg.delta * 20.0, pg.position)
		return true
	return false


## Right-button drag panning is started by the game controller (right click also cancels tools).
func begin_drag() -> void:
	_dragging = true


func end_drag() -> void:
	_dragging = false


func _process(delta: float) -> void:
	_follow_view_changes()
	if input_enabled and not _any_text_focus() and not Input.is_key_pressed(KEY_CTRL) and not Input.is_key_pressed(KEY_META):
		var dir := Vector2(
			Input.get_axis("cam_left", "cam_right"),
			Input.get_axis("cam_up", "cam_down"))
		if dir != Vector2.ZERO:
			position += dir.normalized() * PAN_SPEED * delta / zoom.x
			# A zoom in progress keeps easing about the same screen point, over the moved view.
			_rebase_anchor(_zoom_anchor_screen if _anchored else _get_view_rect().get_center())
			panned.emit()
	var current := zoom.x
	if not is_equal_approx(current, _target_zoom):
		var next := lerpf(current, _target_zoom, 1.0 - exp(-14.0 * delta))
		if absf(next - _target_zoom) < 0.0005:
			next = _target_zoom
		zoom = Vector2.ONE * next
		if _anchored:
			# Keep the world point under the cursor fixed while zooming.
			position = _zoom_anchor_world - (_zoom_anchor_screen - _vp_size() * 0.5) / next
	elif _anchored:
		_anchored = false
	_clamp()


## Keeps the visible part of the view area over the plot (plus a margin): it can show every
## edge of the plot, including the deepest basement, but never drift far away from it. When the
## plot is smaller than the view area it is centred in it.
func _clamp() -> void:
	var z := zoom.x
	var r := _get_view_rect()
	var half := _vp_size() * 0.5
	var area := bounds.grow_individual(MARGIN.x, MARGIN.y, MARGIN.x, 300.0)
	# position = world at the window centre; the view area spans position + (r - half) / z.
	var min_c := area.position - (r.position - half) / z
	var max_c := area.end - (r.end - half) / z
	var centred := area.get_center() - (r.get_center() - half) / z
	var p := position
	p.x = centred.x if min_c.x > max_c.x else clampf(p.x, min_c.x, max_c.x)
	p.y = centred.y if min_c.y > max_c.y else clampf(p.y, min_c.y, max_c.y)
	position = p
	if is_inside_tree():
		force_update_scroll()


func _any_text_focus() -> bool:
	var f := get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is TextEdit
