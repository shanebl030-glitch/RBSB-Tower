## Ghost preview for the active tool: the real room artwork tinted green (valid) or red
## (invalid) for construction, or a highlight over the room under the cursor for demolition.
class_name PlacementPreview
extends Node2D

const OK_COLOR := Color(0.35, 0.95, 0.6)
const BAD_COLOR := Color(1.0, 0.36, 0.3)

var _ghost: RoomVisual = null
var _ghost_type: String = ""
var _rect: Rect2 = Rect2()
var _valid: bool = false
var _mode: int = 0 # 0 hidden, 1 build, 2 demolish target, 3 inspect hover
var _pulse: float = 0.0
## Structures in the way, outlined: what blocks the targeted demolition (a connected lobby's
## blockers), or what stops the previewed placement (§12.4).
var _blockers: Array[Rect2] = []
## U4b: rooms a previewed lift passes through (thin outline: they stay open), and the nearest
## columns where the dragged span fits (dashed green markers).
var _passes: Array[Rect2] = []
var _columns: Array[Rect2] = []


func hide_preview() -> void:
	_mode = 0
	_blockers.clear()
	_passes.clear()
	_columns.clear()
	if _ghost != null:
		_ghost.visible = false
	queue_redraw()


func show_build(type_id: String, bay: int, floor_index: int, width: int, valid: bool, height: int = 1, blockers: Array[Rect2] = [],
		passes: Array[Rect2] = [], columns: Array[Rect2] = []) -> void:
	_blockers = blockers.duplicate()
	_passes = passes.duplicate()
	_columns = columns.duplicate()
	if _ghost == null or _ghost_type != type_id or _ghost.size.y != height * WorldGrid.FLOOR_H:
		if _ghost != null:
			_ghost.queue_free()
		_ghost = RoomVisual.new()
		add_child(_ghost)
		_ghost.setup(type_id, 0, 0, width, 7, height)
		_ghost_type = type_id
	_rect = WorldGrid.room_rect(bay, floor_index, width, height)
	_ghost.position = _rect.position
	_ghost.visible = true
	_valid = valid
	_ghost.modulate = Color(0.75, 1.0, 0.82, 0.72) if valid else Color(1.0, 0.55, 0.5, 0.45)
	_mode = 1
	queue_redraw()


## `rect`: the whole demolition target (for a lobby, the whole connected lobby). `blockers`: the
## structures that refuse it, outlined so the player can see what to remove first.
func show_target(rect: Rect2, valid: bool, demolish: bool, blockers: Array[Rect2] = []) -> void:
	if _ghost != null:
		_ghost.visible = false
	_blockers = blockers.duplicate()
	_passes.clear()
	_columns.clear()
	_rect = rect
	_valid = valid
	_mode = 2 if demolish else 3
	queue_redraw()


## What the preview currently targets (tests and QA).
func target_rect() -> Rect2:
	return _rect if _mode >= 2 else Rect2()


func target_valid() -> bool:
	return _valid


func blocker_rects() -> Array[Rect2]:
	return _blockers.duplicate() if _mode == 1 or _mode == 2 else ([] as Array[Rect2])


func passes_rects() -> Array[Rect2]:
	return _passes.duplicate() if _mode == 1 else ([] as Array[Rect2])


func column_rects() -> Array[Rect2]:
	return _columns.duplicate() if _mode == 1 else ([] as Array[Rect2])


func _process(delta: float) -> void:
	if _mode != 0:
		_pulse = fposmod(_pulse + delta * 2.2, TAU)
		queue_redraw()


func _draw() -> void:
	if _mode == 0:
		return
	var a := 0.75 + 0.25 * sin(_pulse)
	match _mode:
		1:
			var c := OK_COLOR if _valid else BAD_COLOR
			if not _valid:
				draw_rect(_rect, Color(c, 0.18))
				var x := _rect.position.x - _rect.size.y
				while x < _rect.end.x:
					var p0 := Vector2(maxf(x, _rect.position.x), _rect.position.y + maxf(0.0, _rect.position.x - x))
					var p1 := Vector2(minf(x + _rect.size.y, _rect.end.x), _rect.end.y - maxf(0.0, x + _rect.size.y - _rect.end.x))
					draw_line(p0, p1, Color(c, 0.35), 2.0)
					x += 14.0
			draw_rect(_rect.grow(1.0), Color(c, a), false, 2.5)
			_corner_ticks(_rect.grow(4.0), Color(c, a))
			for p: Rect2 in _passes:
				draw_rect(p.grow(-1.0), Color(0.55, 0.8, 1.0, 0.75), false, 1.5)
			for col: Rect2 in _columns:
				_column_marker(col, a)
			for b: Rect2 in _blockers:
				_blocker_outline(b, a)
		2:
			var c2 := BAD_COLOR if _valid else Color(1.0, 0.75, 0.3)
			draw_rect(_rect, Color(c2, 0.22))
			draw_rect(_rect.grow(1.0), Color(c2, a), false, 3.0)
			if _valid:
				var cc := _rect.get_center()
				draw_line(cc + Vector2(-12, -12), cc + Vector2(12, 12), Color(c2, a), 4.0, true)
				draw_line(cc + Vector2(12, -12), cc + Vector2(-12, 12), Color(c2, a), 4.0, true)
			for b: Rect2 in _blockers:
				_blocker_outline(b, a)
		3:
			draw_rect(_rect.grow(1.0), Color(1, 1, 1, 0.55 * a), false, 2.0)


## A structure in the way: amber diagonal hatch, a thick dashed outline and a warning mark at its
## top-left corner, so it stands out from the (plainly tinted) refused target.
func _blocker_outline(r: Rect2, a: float) -> void:
	var c := Color(1.0, 0.72, 0.22)
	draw_rect(r, Color(c, 0.12))
	var x := r.position.x - r.size.y
	while x < r.end.x:
		var p0 := Vector2(maxf(x, r.position.x), r.end.y - maxf(0.0, r.position.x - x))
		var p1 := Vector2(minf(x + r.size.y, r.end.x), r.position.y + maxf(0.0, x + r.size.y - r.end.x))
		draw_line(p0, p1, Color(c, 0.45), 3.0)
		x += 18.0
	var edges := [[r.position, Vector2(r.end.x, r.position.y)], [Vector2(r.end.x, r.position.y), r.end],
			[r.end, Vector2(r.position.x, r.end.y)], [Vector2(r.position.x, r.end.y), r.position]]
	for e: Array in edges:
		draw_dashed_line(e[0], e[1], Color(c, a), 4.0, 12.0)
	var m := r.position + Vector2(18, 18)
	draw_circle(m, 14.0, Color("2a1a08"))
	draw_circle(m, 12.0, Color(c, 1.0))
	draw_rect(Rect2(m.x - 2.0, m.y - 8.0, 4.0, 10.0), Color("2a1a08"))
	draw_rect(Rect2(m.x - 2.0, m.y + 4.0, 4.0, 4.0), Color("2a1a08"))


## A column where the dragged span fits: a dashed green outline with a down arrow at its top.
func _column_marker(r: Rect2, a: float) -> void:
	var c := Color(OK_COLOR, 0.85 * a)
	draw_rect(r, Color(OK_COLOR, 0.08))
	var edges := [[r.position, Vector2(r.end.x, r.position.y)], [Vector2(r.end.x, r.position.y), r.end],
			[r.end, Vector2(r.position.x, r.end.y)], [Vector2(r.position.x, r.end.y), r.position]]
	for e: Array in edges:
		draw_dashed_line(e[0], e[1], c, 2.5, 10.0)
	var top := Vector2(r.get_center().x, r.position.y - 6.0)
	Paint.colored_polygon(self, PackedVector2Array([top + Vector2(-9, -12), top + Vector2(9, -12), top]), c)


func _corner_ticks(r: Rect2, c: Color) -> void:
	var l := 10.0
	for corner: Vector2 in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		var sx := 1.0 if corner.x == r.position.x else -1.0
		var sy := 1.0 if corner.y == r.position.y else -1.0
		draw_line(corner, corner + Vector2(l * sx, 0), c, 3.0)
		draw_line(corner, corner + Vector2(0, l * sy), c, 3.0)
