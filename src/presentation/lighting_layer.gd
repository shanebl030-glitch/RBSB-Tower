## P3.2: dims every room whose lights are off: a little by day (daylight through the glass), a lot
## at night. Drawn above the people layer, so people asleep in a dark flat are dimmed with it, and
## below the building frame. Lit and public rooms are never dimmed.
## Also draws the separate safety layer: the exit signs on the stairs glow green, more visibly at
## night (emergency lighting; always on, whatever the occupancy).
## Created By Shane BlackbuRn
class_name LightingLayer
extends Node2D

## The tint of an unlit room (deep blue night shade).
const SHADE := Color(0.035, 0.05, 0.12)
const SIGN_GLOW := Color(0.35, 1.0, 0.55)

var _darkness: Dictionary[int, float] = {}
var _rects: Dictionary[int, Rect2] = {}
## U4b: room id -> the spans of a room crossed by shafts that are not dimmed (the shafts).
var _holes: Dictionary[int, Array] = {}
var _signs: PackedVector2Array = PackedVector2Array()
var _sign_alpha: float = 0.0
var _windows: Array[Rect2] = []
var _lamps: PackedVector2Array = PackedVector2Array()
var _lamp_alpha: float = 0.0
var _window_night: float = 0.0
## The night seen through a window (P3.2): the painted daytime view is covered after dusk.
const NIGHT_GLASS := Color(0.05, 0.08, 0.17)


## Replaces what is drawn. `darkness`: room id -> how dark (0-1); `rects`: room id -> world rect;
## `signs`: exit-sign centres (world); `sign_alpha`: the safety glow's strength.
## `holes` (U4b): room id -> world rects inside the room left undimmed (the shafts crossing it).
func set_lighting(darkness: Dictionary[int, float], rects: Dictionary[int, Rect2], signs: PackedVector2Array, sign_alpha: float,
		holes: Dictionary[int, Array] = {}) -> void:
	if darkness == _darkness and rects == _rects and signs == _signs and is_equal_approx(sign_alpha, _sign_alpha) and holes == _holes:
		return
	_darkness = darkness
	_rects = rects
	_holes = holes
	_signs = signs
	_sign_alpha = sign_alpha
	queue_redraw()


## Flat windows (world rects) and how strongly the night shows through them (0 by day).
func set_windows(windows: Array[Rect2], night: float) -> void:
	if windows == _windows and is_equal_approx(night, _window_night):
		return
	_windows = windows
	_window_night = night
	queue_redraw()


## Street lamp heads (world) and how brightly they shine (0 by day).
func set_street_lamps(lamps: PackedVector2Array, alpha: float) -> void:
	if lamps == _lamps and is_equal_approx(alpha, _lamp_alpha):
		return
	_lamps = lamps
	_lamp_alpha = alpha
	queue_redraw()


func street_lamps() -> PackedVector2Array:
	return _lamps if _lamp_alpha > 0.0 else PackedVector2Array()


func street_lamp_alpha() -> float:
	return _lamp_alpha


func window_night() -> float:
	return _window_night


## The window rects currently darkened (tests).
func night_windows() -> Array[Rect2]:
	return _windows if _window_night > 0.0 else ([] as Array[Rect2])


## How dark room `room_id` is drawn (0 = not dimmed).
func darkness_of(room_id: int) -> float:
	return _darkness.get(room_id, 0.0)


## The rectangles currently dimmed (tests): a room crossed by shafts gives one per uncovered
## stretch.
func dark_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for id: int in _rects:
		if _darkness.get(id, 0.0) > 0.0:
			out.append_array(_pieces(id))
	return out


## Room `id`'s rect less its holes, as rects left to right.
func _pieces(id: int) -> Array[Rect2]:
	var r: Rect2 = _rects[id]
	var out: Array[Rect2] = []
	var cuts: Array = _holes.get(id, [])
	if cuts.is_empty():
		out.append(r)
		return out
	var spans: Array[Vector2] = []
	for c: Rect2 in cuts:
		spans.append(Vector2(c.position.x, c.end.x))
	spans.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var x := r.position.x
	for sp: Vector2 in spans:
		if sp.x > x:
			out.append(Rect2(x, r.position.y, minf(sp.x, r.end.x) - x, r.size.y))
		x = maxf(x, sp.y)
	if x < r.end.x:
		out.append(Rect2(x, r.position.y, r.end.x - x, r.size.y))
	return out


func _draw() -> void:
	if _window_night > 0.0:
		for w: Rect2 in _windows:
			draw_rect(w, Color(NIGHT_GLASS, _window_night))
			# A few lit windows of the city beyond, in the glass.
			var k := int(w.position.x * 7.0 + w.position.y * 3.0)
			for i in 3:
				var p := w.position + Vector2(fposmod(k * (i + 3) * 1.37, w.size.x - 4.0) + 1.0, w.size.y * (0.45 + 0.15 * i))
				draw_rect(Rect2(p, Vector2(2, 1.5)), Color(1.0, 0.85, 0.5, 0.6 * _window_night))
	for id: int in _darkness:
		var a: float = _darkness[id]
		if a > 0.0 and _rects.has(id):
			for piece: Rect2 in _pieces(id):
				draw_rect(piece, Color(SHADE, a))
	if _lamp_alpha > 0.0:
		for p: Vector2 in _lamps:
			Paint.light_cone(self, p + Vector2(0, 2), 8, 70, 84, Color(1.0, 0.86, 0.55, 0.16 * _lamp_alpha))
			Paint.glow(self, p, Vector2(16, 10), Color(1.0, 0.9, 0.65, 0.7 * _lamp_alpha), 14)
	if _sign_alpha > 0.01:
		for p: Vector2 in _signs:
			Paint.glow(self, p, Vector2(16, 10), Color(SIGN_GLOW, 0.35 * _sign_alpha), 10)
