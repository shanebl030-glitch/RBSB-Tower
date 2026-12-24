## U2: the ▲ and ▼ handles at the ends of a lift shaft (Select tool: the selected lift, or the
## lift under the cursor) and, while one is dragged, the preview of what releasing would do:
## added floors in green, removed floors in amber, the first floor that cannot change in red
## with the unit in the way outlined. Handles keep a fixed on-screen size at every zoom.
## Drawing only; the plan comes from ShaftResizePlan and the input from GameController.
## Created By Shane BlackbuRn
class_name ShaftHandles
extends Node2D

## Handle size on screen in logical pixels (at every zoom).
const HANDLE_PX := Vector2(44, 20)
## Gap between the shaft's end and its handle, in screen pixels.
const INSET_PX := 3.0
## Extra screen pixels around a handle that still grab it.
const GRAB_MARGIN := 4.0
const HANDLE_COLOR := Color(0.95, 0.71, 0.27)
const ADD_COLOR := Color(0.35, 0.95, 0.6)
const REMOVE_COLOR := Color(1.0, 0.72, 0.3)
const BLOCK_COLOR := Color(1.0, 0.36, 0.3)

var state: TowerState
var camera: CameraController
## The lift whose handles are shown (-1: none).
var room_id: int = -1
## The end under the pointer or being dragged (-1: none), drawn highlighted.
var hot_end: int = -1
## Set while a handle is being dragged.
var plan: ShaftResizePlan = null


func show_for(id: int, hot: int = -1) -> void:
	if id != room_id or hot != hot_end:
		room_id = id
		hot_end = hot
		queue_redraw()


func hide_handles() -> void:
	show_for(-1)


func _shaft_rect() -> Rect2:
	var r := state.get_room(room_id) if state != null and room_id != -1 else null
	if r == null:
		return Rect2()
	return WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height)


## The handle's rectangle in world space: a grip just inside the shaft's end floor (so pressing
## it points at the end floor itself and a click without moving changes nothing), centred on the
## shaft, with a fixed on-screen size (shrunk only if the floor is drawn smaller than the grip).
func _handle_world(end: int, shaft: Rect2) -> Rect2:
	var z := camera.zoom.x if camera != null else 1.0
	var inset := INSET_PX / z
	var size := Vector2(HANDLE_PX.x / z, minf(HANDLE_PX.y / z, WorldGrid.FLOOR_H - 2.0 * inset))
	var x := shaft.get_center().x - size.x * 0.5
	if end == ShaftResizePlan.End.TOP:
		return Rect2(Vector2(x, shaft.position.y + inset), size)
	return Rect2(Vector2(x, shaft.end.y - inset - size.y), size)


## The handle's rectangle on screen (logical viewport pixels); empty when no handles are shown.
func handle_screen_rect(end: int) -> Rect2:
	var shaft := _shaft_rect()
	if shaft.size == Vector2.ZERO or camera == null:
		return Rect2()
	var w := _handle_world(end, shaft)
	return Rect2(camera.world_to_screen(w.position), w.size * camera.zoom.x)


## The end whose handle is under `screen` (-1: none).
func end_at(screen: Vector2) -> int:
	if room_id == -1:
		return -1
	for end: int in [ShaftResizePlan.End.TOP, ShaftResizePlan.End.BOTTOM]:
		if handle_screen_rect(end).grow(GRAB_MARGIN).has_point(screen):
			return end
	return -1


func _process(_delta: float) -> void:
	if room_id != -1:
		queue_redraw() # handles follow the zoom and the pulse


func _draw() -> void:
	var shaft := _shaft_rect()
	if shaft.size == Vector2.ZERO:
		return
	var z := camera.zoom.x if camera != null else 1.0
	var px := 1.0 / z
	if plan != null:
		_draw_plan(shaft, px)
		# The dragged handle sits on the end the release would give.
		var r := state.get_room(room_id)
		var preview := WorldGrid.room_rect(r.bay, plan.bottom, r.width, plan.height)
		_draw_handle(_handle_world(plan.end, preview), plan.end, true, px)
		var other := ShaftResizePlan.End.BOTTOM if plan.end == ShaftResizePlan.End.TOP else ShaftResizePlan.End.TOP
		_draw_handle(_handle_world(other, shaft), other, false, px)
		return
	for end: int in [ShaftResizePlan.End.TOP, ShaftResizePlan.End.BOTTOM]:
		_draw_handle(_handle_world(end, shaft), end, end == hot_end, px)


func _draw_handle(rect: Rect2, end: int, hot: bool, px: float) -> void:
	var fill := HANDLE_COLOR.lightened(0.25) if hot else HANDLE_COLOR
	draw_rect(rect, Color(0.08, 0.1, 0.13, 0.85))
	draw_rect(rect.grow(-2.0 * px), Color(fill, 0.95 if hot else 0.8))
	draw_rect(rect, Color(1, 1, 1, 0.9 if hot else 0.55), false, 1.5 * px)
	var c := rect.get_center()
	var w := rect.size.y * 0.42
	var up := end == ShaftResizePlan.End.TOP
	var tip := c + Vector2(0, -w * 0.6 if up else w * 0.6)
	var base := c.y + (w * 0.5 if up else -w * 0.5)
	Paint.colored_polygon(self, PackedVector2Array([tip, Vector2(c.x - w, base), Vector2(c.x + w, base)]), Color(0.08, 0.1, 0.13, 0.95))


func _floor_rect(shaft: Rect2, floor_index: int) -> Rect2:
	return Rect2(shaft.position.x, -(floor_index + 1) * WorldGrid.FLOOR_H, shaft.size.x, WorldGrid.FLOOR_H)


func _draw_plan(shaft: Rect2, px: float) -> void:
	for f: int in plan.added_floors():
		var r := _floor_rect(shaft, f)
		draw_rect(r, Color(ADD_COLOR, 0.32))
		draw_rect(r.grow(-1.0 * px), Color(ADD_COLOR, 0.9), false, 2.0 * px)
	for f: int in plan.removed_floors():
		var r := _floor_rect(shaft, f)
		draw_rect(r, Color(REMOVE_COLOR, 0.22))
		_hatch(r, Color(REMOVE_COLOR, 0.6), px)
		draw_rect(r.grow(-1.0 * px), Color(REMOVE_COLOR, 0.9), false, 2.0 * px)
	if plan.partial() and state.rules.has_floor(plan.blocked_floor):
		var r := _floor_rect(shaft, plan.blocked_floor)
		draw_rect(r, Color(BLOCK_COLOR, 0.25))
		_hatch(r, Color(BLOCK_COLOR, 0.7), px)
		draw_rect(r.grow(-1.0 * px), BLOCK_COLOR, false, 2.5 * px)
	var blocker := state.get_room(plan.blocker_id) if plan.blocker_id != -1 else null
	if blocker != null:
		var br := WorldGrid.room_rect(blocker.bay, blocker.floor_index, blocker.width, blocker.height)
		draw_rect(br, Color(BLOCK_COLOR, 0.12))
		draw_rect(br.grow(2.0 * px), BLOCK_COLOR, false, 3.0 * px)
	# Where the pointer asked for, when the shaft cannot get there.
	if plan.requested_floor != (plan.top() if plan.end == ShaftResizePlan.End.TOP else plan.bottom):
		var y := -(plan.requested_floor + (1 if plan.end == ShaftResizePlan.End.TOP else 0)) * WorldGrid.FLOOR_H
		var x := shaft.position.x - 10.0 * px
		while x < shaft.end.x + 10.0 * px:
			draw_line(Vector2(x, y), Vector2(minf(x + 8.0 * px, shaft.end.x + 10.0 * px), y), Color(1, 1, 1, 0.8), 2.0 * px)
			x += 14.0 * px


func _hatch(r: Rect2, c: Color, px: float) -> void:
	var step := 14.0
	var x := r.position.x - r.size.y
	while x < r.end.x:
		var p0 := Vector2(maxf(x, r.position.x), r.position.y + maxf(0.0, r.position.x - x))
		var p1 := Vector2(minf(x + r.size.y, r.end.x), r.end.y - maxf(0.0, x + r.size.y - r.end.x))
		draw_line(p0, p1, c, 2.0 * px)
		x += step
