## Interior depth stage 3, private dev-build integration (James 8302881646; plan 8303018733): the 2.5D interiors
## of offices, cafés, flats and the Manager's Office, drawn in the game from the look reviewed in the preview
## (tools/stage3_preview.gd) and generalised to every layout the game makes: the classic rooms, rooms re-laid
## round a lift shaft (RoomLayout units at their scale) and the compact layouts (office bench pairs, café
## ledge, studio sofa bed).
##
## Every seat is drawn from the same anchor the sitter is placed on (seat_anchors), and desk things follow each
## sitter's facing. A room is recorded into three layers (InteriorDepth.LAYER_*): BACK (the shell and whatever
## stands behind the back row), MID (between the rows) and FRONT (in front of the front row, with the room's cut
## edges). The people slices are drawn between them. The MID and FRONT layers are drawn above the shafts band, so
## they are clipped to the room's free stretches; every layer is clipped to the room.
## Drawing only: the simulation never reads this. Created By Shane BlackbuRn
class_name DepthRoomArt
extends RefCounted

const FY := RoomArt.FLOOR_Y
const CEIL := RoomArt.CEIL
const ZB := InteriorDepth.ZB
const RISE := InteriorDepth.RISE
const WALL_H := InteriorDepth.WALL_H
const BAY := WorldGrid.BAY_W
## A lit monitor's screen (its exact colour: the tests count it).
const SCREEN_ON := Color(0.341, 0.551, 0.62)
const SCREEN_OFF := Color("1b2026")

var type_id := ""
var s := Vector2.ZERO
var seed_value := 0
var layout: RoomLayout = null
var light: RoomLighting.LightState = null
var shear := InteriorDepth.SHEAR_B
var layers: Array[ArtMesh] = []
## A flat's sofa colour (its Classic palette).
var sofa_colour := Color("a99a86")
## The recorder being drawn into (an ArtMesh, or anything with its drawing calls).
var ci: Object = null
## Added to every projected y (drawing straight into world space, draw_cover).
var _oy := 0.0
var _items: Array = [] # [z, order, name, Callable]
var _layer := 0
var _trace: Array = []
var _z := 0.0


# --- entry points --------------------------------------------------------------------------------------------

## The room's three layers (back, middle, front) as recorders, clipped: the room, and for the middle and front
## layers also off the shaft spans (`cut`, room-local x spans, added to the layout's own).
static func build(p_type: String, p_size: Vector2, p_seed: int, p_layout: RoomLayout, p_light: RoomLighting.LightState,
		p_shear: float, cut: Array[Vector2] = []) -> Array[ArtMesh]:
	var a := DepthRoomArt.new()
	a._draw_room(p_type, p_size, p_seed, p_layout, p_light, p_shear)
	var room := [Rect2(Vector2.ZERO, p_size)]
	var free := a._free_rects(cut)
	var out: Array[ArtMesh] = []
	out.append(clip(a.layers[0], room))
	out.append(clip(a.layers[1], free))
	out.append(clip(a.layers[2], free))
	return out


## The named pieces drawn, in order: [name, depth, layer] (for the tests and the QA notes).
static func trace(p_type: String, p_size: Vector2, p_seed: int, p_layout: RoomLayout, p_shear: float) -> Array:
	var a := DepthRoomArt.new()
	a._draw_room(p_type, p_size, p_seed, p_layout, RoomLighting.LightState.new(), p_shear)
	return a._trace


## A key for the light state the layers depend on (lit ceiling lamps, screens, the flat's lamps).
static func light_key(l: RoomLighting.LightState) -> int:
	if l == null:
		return -1
	return (1 if l.lit else 0) | (l.screens & 0xffff) << 1 | (l.lamps & 0xff) << 17 | (1 if l.public else 0) << 25


## The glass of the room's back-wall windows (room-local screen rects), for the night seen through them.
static func windows(p_type: String, p_size: Vector2, p_seed: int, p_layout: RoomLayout, p_shear: float) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for w: Rect2 in _window_specs(p_type, p_size, p_seed, p_layout):
		var a := InteriorDepth.project(w.position.x, w.end.y, ZB, p_shear)
		var b := InteriorDepth.project(w.end.x, w.position.y, ZB, p_shear)
		out.append(Rect2(a, b - a))
	return out


## Every seat drawn in the room: {x: chair (the sitter's feet), z, facing (0: either way), seat_top, top (the desk
## or table top the hands rest on, 0 for none), keyboard_x, monitor_x (desks), kind}.
static func seat_anchors(p_type: String, p_size: Vector2, p_seed: int, p_layout: RoomLayout) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match p_type:
		"office":
			var n := 6
			for i in n:
				var sp := RoomArt.spot_place("office", p_size, p_seed, i, p_layout)
				var x := (sp[0] as Vector2).x
				var f := float(sp[1])
				var k := float(sp[2]) / RoomArt.OFFICE_SEAT_H
				var compact := p_layout != null and p_layout.compact
				var z := InteriorDepth.FRONT_Z if compact or i < 3 else InteriorDepth.BACK_Z
				var reach := 17.0 * k
				var key := 9.0
				if compact:
					# Bench pairs face each other: their screens stand back to back half way between them.
					var j := i + 1 if f > 0.0 else i - 1
					var other := (RoomArt.spot_place("office", p_size, p_seed, clampi(j, 0, n - 1), p_layout)[0] as Vector2).x
					reach = minf(17.0, absf(other - x) * 0.5) if j >= 0 and j < n else 17.0
					key = minf(9.0, reach - 1.5)
				var props := InteriorDepth.desk_props(x, f, reach)
				out.append({"x": x, "z": z, "facing": f, "seat_top": FurnitureAnchors.OFFICE_CHAIR_TOP * k,
						"top": FurnitureAnchors.OFFICE_DESK_TOP * k, "keyboard_x": x + f * key, "monitor_x": float(props["monitor_x"]),
						"kind": "desk", "spot": i, "scale": k})
		"manager_office":
			var seat: Array = RoomArt.manager_seat(p_size)
			var x: float = seat[0]
			var f: float = seat[1]
			var props := InteriorDepth.desk_props(x, f)
			out.append({"x": x, "z": InteriorDepth.MANAGER_Z, "facing": f, "seat_top": FurnitureAnchors.MANAGER_CHAIR_TOP,
					"top": FurnitureAnchors.MANAGER_DESK_TOP, "keyboard_x": float(props["keyboard_x"]), "monitor_x": float(props["monitor_x"]),
					"kind": "manager", "spot": 0, "scale": 1.0})
		"cafe":
			if p_layout != null and p_layout.compact:
				return out
			var tables := p_layout.tables if p_layout != null else maxi(1, int((p_size.x * 0.5) / 44.0))
			for i in RoomSpots.CAFE_SEATS:
				var sp := RoomArt.spot_place("cafe", p_size, p_seed, i, p_layout)
				var x := (sp[0] as Vector2).x
				var table := i < 2 * tables
				var k := float(sp[2]) / (RoomArt.CAFE_SEAT_H if table else RoomArt.STOOL_SEAT_H)
				out.append({"x": x, "z": InteriorDepth.FRONT_Z if table else InteriorDepth.STOOL_Z, "facing": float(sp[1]) if table else 0.0,
						"seat_top": (FurnitureAnchors.SIDE_CHAIR_TOP if table else FurnitureAnchors.STOOL_TOP) * k,
						"top": FurnitureAnchors.CAFE_TABLE_TOP * k if table else FurnitureAnchors.COUNTER_TOP, "kind": "chair" if table else "stool",
						"spot": i, "scale": k})
		"apartment":
			if p_layout != null and p_layout.compact:
				for i in 3:
					var sp := p_layout.spot(i)
					out.append({"x": (sp[0] as Vector2).x, "z": InteriorDepth.SOFA_Z, "facing": 0.0, "seat_top": FurnitureAnchors.SOFA_SEAT_TOP,
							"top": 0.0, "kind": "sofa", "spot": i, "scale": 1.0})
				return out
			var liv := _unit_of("living", p_layout)
			var bed := _unit_of("bedroom", p_layout)
			if liv.y > 0.0:
				for lx: float in [-48.0, -22.0]:
					out.append({"x": liv.x + lx * liv.y, "z": InteriorDepth.SOFA_Z, "facing": 0.0, "seat_top": FurnitureAnchors.SOFA_SEAT_TOP * liv.y,
							"top": 0.0, "kind": "sofa", "spot": -1, "scale": liv.y})
			if bed.y > 0.0:
				out.append({"x": bed.x + 2.0 * bed.y, "z": InteriorDepth.BED_SIT_Z, "facing": 0.0, "seat_top": FurnitureAnchors.BED_TOP * bed.y,
						"top": 0.0, "kind": "bed", "spot": -1, "scale": bed.y})
	return out


## The double bed's covers for bed sleeper `spot` (0 in front, 1 behind): {x1: the foot of the bed, lane: its
## half of the bed in depth, pillow: the pillow's x span, top: the mattress top}; empty for the sofa sleeper and
## the studio's sofa bed.
static func duvet(p_size: Vector2, p_layout: RoomLayout, spot: int) -> Dictionary:
	if spot > 1 or (p_layout != null and p_layout.compact):
		return {}
	var u := _unit_of("bedroom", p_layout)
	if u.y <= 0.0:
		return {}
	var k := u.y
	return {"x1": u.x + 19.5 * k, "lane": Vector2(2.6, 11.0) if spot == 0 else Vector2(11.0, 18.6),
			"pillow": Vector2(u.x - 45.0 * k, u.x - 33.0 * k), "top": FurnitureAnchors.BED_TOP * k}


## Animated parts drawn over the back layer: the TV's flicker, steam over the coffee machine and cups.
static func draw_anim(rec: ArtMesh, p_type: String, p_size: Vector2, p_seed: int, t: float, p_layout: RoomLayout,
		p_light: RoomLighting.LightState, p_shear: float) -> void:
	var a := DepthRoomArt.new()
	a.type_id = p_type
	a.s = p_size
	a.seed_value = p_seed
	a.layout = p_layout
	a.light = p_light if p_light != null else RoomLighting.LightState.new()
	a.shear = p_shear
	a.ci = rec
	a._anim(t)


## A bed sleeper's half of the duvet, drawn over them up to the shoulders (part of the sleeper, in their people
## slice): from x0 to x1 (world x along the room), over depth lane, on a mattress `top` px above the floor line at
## world y `floor_y`.
static func draw_cover(rec: Object, floor_y: float, x0: float, x1: float, lane: Vector2, top: float, col: Color, p_shear: float) -> void:
	var a := DepthRoomArt.new()
	a.ci = rec
	a.shear = p_shear
	a._oy = floor_y - FY
	a.box(x0, x1, top - 1.5, top + 3.0, lane.x, lane.y, col, col.lightened(0.12))
	a.box(x0 + 6.0, x1 - 6.0, top + 3.0, top + 4.2, lane.x + 1.0, lane.y - 1.0, col.lightened(0.05), col.lightened(0.16))


# --- projection and shapes ---------------------------------------------------------------------------------

func P(x: float, y: float, z: float) -> Vector2:
	return Vector2(x + shear * z, _oy + FY - y - RISE * z)


func _poly(pts: PackedVector2Array, col: Color) -> void:
	if col.a > 0.0:
		Paint.colored_polygon(ci, pts, col)


## A box: x0..x1, y0..y1 above the floor, depth z0 (front) .. z1 (back). Front, top and (B) right side faces.
func box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, col: Color,
		top: Color = Color(0, 0, 0, 0), side: Color = Color(0, 0, 0, 0)) -> void:
	var tc := top if top.a > 0.0 else col.lightened(0.16)
	var sc := side if side.a > 0.0 else col.darkened(0.24)
	if shear > 0.0:
		_poly(PackedVector2Array([P(x1, y0, z0), P(x1, y0, z1), P(x1, y1, z1), P(x1, y1, z0)]), sc)
		_trace.append(["side face", _z, _layer])
	_poly(PackedVector2Array([P(x0, y1, z0), P(x1, y1, z0), P(x1, y1, z1), P(x0, y1, z1)]), tc)
	_poly(PackedVector2Array([P(x0, y0, z0), P(x1, y0, z0), P(x1, y1, z0), P(x0, y1, z0)]), col)


func front(x0: float, x1: float, y0: float, y1: float, z: float, col: Color) -> void:
	_poly(PackedVector2Array([P(x0, y0, z), P(x1, y0, z), P(x1, y1, z), P(x0, y1, z)]), col)


func shadow(x0: float, x1: float, z0: float, z1: float, a: float = 0.16) -> void:
	for i in 3:
		var g := 1.5 * (2 - i)
		_poly(PackedVector2Array([P(x0 - g, 0, z0 - g * 0.5), P(x1 + g, 0, z0 - g * 0.5), P(x1 + g, 0, z1 + g),
				P(x0 - g, 0, z1 + g)]), Color(0, 0, 0, a / 3.0))


func wall_rect(x0: float, x1: float, y0: float, y1: float, col: Color) -> void:
	front(x0, x1, y0, y1, ZB, col)


func line3(a: Vector2, b: Vector2, col: Color, w: float = 1.0) -> void:
	ci.draw_line(a, b, col, w)


## Adds a piece of furniture at depth `z`, drawn in the layer that depth gives (or `layer` when not -1).
func _add(z: float, name: String, fn: Callable, order: int = 0, layer: int = -1) -> void:
	_items.append([z, order, name, fn, layer])


func _draw_room(p_type: String, p_size: Vector2, p_seed: int, p_layout: RoomLayout, p_light: RoomLighting.LightState, p_shear: float) -> void:
	type_id = p_type
	s = p_size
	seed_value = p_seed
	layout = p_layout
	light = p_light if p_light != null else RoomLighting.LightState.new()
	shear = p_shear
	layers = [ArtMesh.new(), ArtMesh.new(), ArtMesh.new()]
	ci = layers[0]
	_layer = 0
	match type_id:
		"office":
			_office()
		"cafe":
			_cafe()
		"apartment":
			_apartment()
		"manager_office":
			_manager()
	_items.sort_custom(func(a: Array, b: Array) -> bool:
		return float(a[0]) > float(b[0]) or (float(a[0]) == float(b[0]) and int(a[1]) < int(b[1])))
	for it: Array in _items:
		_z = float(it[0])
		_layer = int(it[4]) if int(it[4]) >= 0 else InteriorDepth.item_layer(type_id, _z)
		ci = layers[_layer]
		if String(it[2]) != "":
			_trace.append([it[2], _z, _layer])
		(it[3] as Callable).call()
	_layer = InteriorDepth.LAYER_BACK
	ci = layers[0]
	_lights()
	_layer = InteriorDepth.LAYER_FRONT
	ci = layers[2]
	# The room's cut edges, frontmost: the ceiling band (the slab above, seen edge on), this floor's slab with its
	# lit edge, and the party walls at both ends.
	Paint.vgrad(ci, Rect2(0, 0, s.x, CEIL), Color("2d3138"), Color("3a3f47"))
	Paint.vgrad(ci, Rect2(0, FY, s.x, RoomArt.SLAB), Color("5a5f68"), Color("3c4048"))
	ci.draw_line(Vector2(0, FY + 0.5), Vector2(s.x, FY + 0.5), Color("8a9099"), 1.0)
	ci.draw_rect(Rect2(0, 0, 2, FY), RoomArt.FRAME)
	ci.draw_rect(Rect2(s.x - 2, 0, 2, FY), RoomArt.FRAME)
	if layout != null and layout.entry_x >= 0.0:
		RoomArt._room_entry_sign(ci, layout.entry_x)


## The room's free x spans as rectangles: the room less the layout's shaft spans and `cut`.
func _free_rects(cut: Array[Vector2]) -> Array:
	var spans: Array[Vector2] = cut.duplicate()
	if layout != null:
		spans.append_array(layout.cover)
	spans.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var out: Array = []
	var x := 0.0
	for c: Vector2 in spans:
		if c.x > x:
			out.append(Rect2(x, 0, c.x - x, s.y))
		x = maxf(x, c.y)
	if x < s.x:
		out.append(Rect2(x, 0, s.x - x, s.y))
	return out


## `rec` clipped to the union of `rects` (which do not overlap): whole triangles inside one are kept; the
## others are cut, their colours interpolated at the new corners.
static func clip(rec: ArtMesh, rects: Array) -> ArtMesh:
	var out := ArtMesh.new()
	var v := rec.verts
	var c := rec.cols
	for i in range(0, v.size() - 2, 3):
		var a := v[i]
		var b := v[i + 1]
		var d := v[i + 2]
		var lo := Vector2(minf(a.x, minf(b.x, d.x)), minf(a.y, minf(b.y, d.y)))
		var hi := Vector2(maxf(a.x, maxf(b.x, d.x)), maxf(a.y, maxf(b.y, d.y)))
		var kept := false
		for r: Rect2 in rects:
			if lo.x >= r.position.x and hi.x <= r.end.x and lo.y >= r.position.y and hi.y <= r.end.y:
				out.tri(a, b, d, c[i], c[i + 1], c[i + 2])
				kept = true
				break
		if kept:
			continue
		var tri := PackedVector2Array([a, b, d])
		var area := (b - a).cross(d - a)
		if absf(area) < 0.000001:
			continue
		for r: Rect2 in rects:
			if hi.x <= r.position.x or lo.x >= r.end.x or hi.y <= r.position.y or lo.y >= r.end.y:
				continue
			var box_pts := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
			for piece: PackedVector2Array in Geometry2D.intersect_polygons(tri, box_pts):
				var pc := PackedColorArray()
				for p: Vector2 in piece:
					var wb := (p - a).cross(d - a) / area
					var wd := (b - a).cross(p - a) / area
					var wa := 1.0 - wb - wd
					pc.append(c[i] * wa + c[i + 1] * wb + c[i + 2] * wd)
				for k in range(1, piece.size() - 1):
					out.tri(piece[0], piece[k], piece[k + 1], pc[0], pc[k], pc[k + 1])
	return out


# --- shell, windows, small things ----------------------------------------------------------------------------

func _shell(wall_top: Color, wall_bot: Color, floor_c: Color, plank: float = 4.0) -> void:
	Paint.vgrad(ci, Rect2(0, CEIL, s.x, FY - CEIL), wall_top, wall_bot)
	_poly(PackedVector2Array([P(0, 0, 0), P(s.x, 0, 0), P(s.x, 0, ZB), P(0, 0, ZB)]), floor_c)
	var z := 0.0
	var i := 0
	while z < ZB:
		var z1 := minf(z + plank, ZB)
		var col := floor_c.darkened(0.04 + 0.05 * (z / ZB)) if i % 2 == 0 else floor_c.lightened(0.03).darkened(0.05 * (z / ZB))
		_poly(PackedVector2Array([P(0, 0, z), P(s.x, 0, z), P(s.x, 0, z1), P(0, 0, z1)]), col)
		var sx := fposmod(float(i) * 37.0, 60.0)
		while sx < s.x:
			line3(P(sx, 0, z), P(sx, 0, z1), Color(0, 0, 0, 0.10), 0.6)
			sx += 60.0
		z += plank
		i += 1
	_poly(PackedVector2Array([P(0, 0, ZB - 3), P(s.x, 0, ZB - 3), P(s.x, 0, ZB), P(0, 0, ZB)]), Color(0, 0, 0, 0.10))
	wall_rect(0, s.x, 0, 2.5, wall_bot.darkened(0.25))
	if shear > 0.0:
		_poly(PackedVector2Array([P(0, 0, 0), P(0, 0, ZB), P(0, WALL_H + RISE * ZB, ZB), P(0, WALL_H + RISE * ZB, 0)]), wall_bot.darkened(0.14))


## The back-wall windows of each type: (x0, y0 above the floor, width, height) on the wall.
static func _window_specs(p_type: String, p_size: Vector2, p_seed: int, p_layout: RoomLayout) -> Array[Rect2]:
	var out: Array[Rect2] = []
	match p_type:
		"office":
			if p_layout == null:
				var span := RoomArt._office_open_span(p_size, p_seed)
				out.append(Rect2(span.x + 4.0, 33.0, span.y - span.x - 8.0, 29.0))
			else:
				for i in p_layout.stretches.size():
					var u := p_layout.usable(i)
					if u.y - u.x >= 44.0:
						out.append(Rect2(u.x + 6.0, 33.0, u.y - u.x - 12.0, 29.0))
		"cafe":
			if p_layout == null:
				out.append(Rect2(8.0, 32.0, p_size.x * 0.46 - 8.0, 32.0))
			else:
				var runs := p_layout.counter_runs()
				for i in p_layout.stretches.size():
					var u := p_layout.usable(i)
					var x0 := u.x + 4.0
					var x1 := u.y - 4.0
					for r: Vector2 in runs:
						if r.x >= u.x - 0.5 and r.y <= u.y + 0.5:
							if r.x - u.x > u.y - r.y:
								x1 = minf(x1, r.x - 4.0)
							else:
								x0 = maxf(x0, r.y + 4.0)
					if x1 - x0 >= 28.0:
						out.append(Rect2(x0, 32.0, x1 - x0, 32.0))
		"apartment":
			if p_layout != null and p_layout.compact:
				return out
			var liv := _unit_of("living", p_layout)
			if liv.y > 0.0:
				out.append(Rect2(liv.x - 44.0 * liv.y, 34.0, 71.0 * liv.y, 28.0))
			var bed := _unit_of("bedroom", p_layout)
			if bed.y > 0.0:
				out.append(Rect2(bed.x - 40.0 * bed.y, 26.0, 50.0 * bed.y, 34.0))
		"manager_office":
			out.append(Rect2(48.0, 32.0, 70.0, 32.0))
	return out


func _windows() -> void:
	var k := 0
	for w: Rect2 in _window_specs(type_id, s, seed_value, layout):
		window(w.position.x, w.end.x, w.position.y, w.end.y, seed_value + k)
		k += 1


## A window in the back wall with the daytime view beyond it (at night the NightGlass layer covers the glass).
func window(x0: float, x1: float, y0: float, y1: float, sv: int) -> void:
	var a := P(x0, y1, ZB)
	var b := P(x1, y0, ZB)
	var r := Rect2(a, b - a)
	Paint.vgrad(ci, r, Color("8cc0e6"), Color("dcebf3"))
	var rng := Paint.rng_for(sv)
	var x := r.position.x
	while x < r.end.x:
		var bw := minf(rng.randf_range(5, 11), r.end.x - x)
		var bh := rng.randf_range(0.25, 0.75) * r.size.y
		ci.draw_rect(Rect2(x, r.end.y - bh, maxf(bw - 1.0, 0.1), bh), Color(0.55, 0.66, 0.76, 0.85))
		x += bw
	var tx := r.position.x + 2.0
	while tx < r.end.x - 2.0:
		var rad := minf(rng.randf_range(2.5, 4.5), minf(tx - r.position.x, r.end.x - tx))
		_poly(_disc(Vector2(tx, r.end.y - rad), rad, 10), Color(0.36, 0.55, 0.34, 0.9))
		tx += rng.randf_range(3.0, 6.0)
	_poly(PackedVector2Array([r.position + Vector2(r.size.x * 0.15, 0), r.position + Vector2(r.size.x * 0.32, 0),
			r.position + Vector2(r.size.x * 0.12, r.size.y), r.position + Vector2(0, r.size.y)]), Color(1, 1, 1, 0.10))
	var fc := Color("2b2f35")
	ci.draw_rect(r, fc, false, 1.2)
	var n := maxi(1, int(r.size.x / 18.0))
	for i in range(1, n + 1):
		var mx := r.position.x + r.size.x * i / float(n + 1)
		ci.draw_line(Vector2(mx, r.position.y), Vector2(mx, r.end.y), fc, 0.9)
	wall_rect(x0 - 2, x1 + 2, y0 - 1.5, y0, Color("e9e5dd"))


static func _disc(c: Vector2, r: float, n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	return pts


func plant(x: float, z: float, h: float, sv: int, pot: Color = Color("d8d2c6")) -> void:
	var pw := h * 0.3
	box(x - pw * 0.5, x + pw * 0.5, 0, h * 0.3, z, z + pw * 0.8, pot)
	var rng := Paint.rng_for(sv)
	var c := P(x + pw * 0.2, h * 0.62, z + pw * 0.4)
	for i in 7:
		var off := Vector2(rng.randf_range(-h * 0.22, h * 0.22), rng.randf_range(-h * 0.3, h * 0.25))
		_poly(_disc(c + off, h * rng.randf_range(0.11, 0.17), 10), Color("4f7d45").darkened(rng.randf_range(0.0, 0.25)))
	for i in 4:
		var off := Vector2(rng.randf_range(-h * 0.15, h * 0.15), rng.randf_range(-h * 0.25, h * 0.1))
		_poly(_disc(c + off, h * 0.07, 8), Color("77a463"))


func _side_chair(x: float, z: float, facing: float, col: Color, k: float = 1.0) -> void:
	var seat := FurnitureAnchors.SIDE_CHAIR_TOP * k
	box(x - 5 * k, x + 5 * k, seat - 2.5 * k, seat, z - 2.5, z + 2.5, col)
	var bx := x - facing * 5.0 * k
	box(bx - 1, bx + 1, seat, seat + 13 * k, z - 2.5, z + 2.5, col.darkened(0.1))
	for lx: float in [x - 4.5 * k, x + 4.0 * k]:
		box(lx, lx + 0.9, 0, seat - 2.5 * k, z - 2, z - 1.2, Color("2b2b2b"))
		box(lx, lx + 0.9, 0, seat - 2.5 * k, z + 1.5, z + 2.3, Color("2b2b2b"))


## A flat monitor at (mx, depth zc) on a top `top` px high, its screen turned to face `facing`'s sitter.
func monitor(mx: float, zc: float, facing: float, top: float, lit: bool, i: int, k: float = 1.0) -> void:
	var n: Vector2 = InteriorDepth.desk_props(0.0, facing)["screen_normal"]
	var half := Vector2(3.2, -3.2 * facing) * k
	var a := Vector2(mx, zc) - half
	var b := Vector2(mx, zc) + half
	var back := -n * 1.0
	var dark := Color("1f2329")
	box(mx - 0.6, mx + 0.6, top, top + 4 * k, zc - 0.6, zc + 0.6, Color("3a4048"))
	box(mx - 2.5 * k, mx + 2.5 * k, top, top + 0.7, zc - 1.6, zc + 1.6, Color("3a4048"))
	var y0 := top + 4.0 * k
	var y1 := top + 14.0 * k
	_poly(PackedVector2Array([P(a.x + back.x, y0, a.y + back.y), P(b.x + back.x, y0, b.y + back.y), P(b.x + back.x, y1, b.y + back.y),
			P(a.x + back.x, y1, a.y + back.y)]), dark.darkened(0.2))
	_poly(PackedVector2Array([P(a.x, y0, a.y), P(b.x, y0, b.y), P(b.x, y1, b.y), P(a.x, y1, a.y)]), dark)
	var ia := a.lerp(b, 0.12)
	var ib := a.lerp(b, 0.88)
	_poly(PackedVector2Array([P(ia.x, y0 + 1.0, ia.y), P(ib.x, y0 + 1.0, ib.y), P(ib.x, y1 - 1.0, ib.y), P(ia.x, y1 - 1.0, ia.y)]),
			SCREEN_ON if lit else SCREEN_OFF)
	if lit:
		for l in 3:
			var yy := y1 - 3.0 - l * 2.2 * k
			var e := ia.lerp(ib, 0.35 + 0.15 * ((i + l) % 3))
			line3(P(ia.x, yy, ia.y).lerp(P(ib.x, yy, ib.y), 0.1), P(e.x, yy, e.y), Color(1, 1, 1, 0.5), 0.6)


func keyboard(kx: float, z: float, top: float, k: float = 1.0) -> void:
	box(kx - 3.6 * k, kx + 3.6 * k, top, top + 0.8, z - 1.2, z + 1.4, Color("2a2e33"), Color("3b4047"))


func _screen_on(i: int) -> bool:
	return light != null and (light.screens >> i) & 1 != 0


# --- office --------------------------------------------------------------------------------------------------

func _office() -> void:
	_shell(Color("eceae5"), Color("dcd8cf"), Color("8e8a83"), 3.0)
	var specs := _window_specs("office", s, seed_value, layout)
	_windows()
	# Oak slat panels where there is no window.
	for sx in range(2, int(s.x) - 2, 3):
		var fx := float(sx)
		var clear := true
		for w: Rect2 in specs:
			if fx > w.position.x - 8.0 and fx < w.end.x + 6.0:
				clear = false
		if clear:
			wall_rect(fx, fx + 2.0, 3, WALL_H - 2, Color("b98d5e") if sx % 6 == 0 else Color("a87c50"))
	# A storage credenza along the back wall under each window, with files and a plant.
	var wi := 0
	for w: Rect2 in specs:
		var wx0 := w.position.x
		var wx1 := w.end.x
		var sv := seed_value + 3 + wi
		wi += 1
		_add(ZB - 4.0, "credenza", func() -> void:
			box(wx0, wx1, 0, 17, ZB - 5.0, ZB - 0.5, Color("c9a477"), Color("dcc096"))
			var rng := Paint.rng_for(sv)
			var bx := wx0 + 4.0
			while bx < wx1 - 12.0:
				var bw := 2.0 + float(rng.randi() % 3)
				front(bx, bx + bw, 17, 17 + 6 + float(rng.randi() % 3), ZB - 3.0, RoomArt.ACCENTS[rng.randi() % RoomArt.ACCENTS.size()].darkened(0.3))
				bx += bw + (6.0 if rng.randf() < 0.2 else 0.8)
			var dx := wx0 + 14.0
			while dx < wx1 - 8.0:
				line3(P(dx, 3, ZB - 5.0), P(dx, 15, ZB - 5.0), Color(0, 0, 0, 0.15), 0.7)
				dx += 28.0
			if wx1 - wx0 > 40.0:
				plant(wx1 - 8.0, ZB - 4.5, 18, sv + 9))
	if layout == null:
		_office_meeting()
	var anchors := seat_anchors("office", s, seed_value, layout)
	if layout != null and layout.compact:
		_office_bench(anchors)
	else:
		for a: Dictionary in anchors:
			_desk_items(a)


## The classic office's meeting corner behind a glass partition (the side RoomArt._office picks).
func _office_meeting() -> void:
	var span := RoomArt._office_open_span(s, seed_value)
	var left_meeting := span.x > 20.0
	var mx0 := 4.0 if left_meeting else s.x - BAY * 2.6 - 4.0
	var mx1 := mx0 + BAY * 2.6
	var px := mx1 if left_meeting else mx0
	var mc := (mx0 + mx1) * 0.5
	_add(8.0, "meeting table", func() -> void:
		shadow(mc - 18, mc + 18, 5, 11)
		box(mc - 18, mc + 18, 17, 19, 5, 11, Color("e9e4da"))
		box(mc - 1.5, mc + 1.5, 0, 17, 7.5, 8.5, Color("5a5f66"))
		_side_chair(mc - 25, 8.0, 1.0, Color("6f7d72"))
		_side_chair(mc + 25, 8.0, -1.0, Color("6f7d72"))
		box(mc - 4, mc + 3, 19, 20, 7, 9, Color("f5f2ea")), 0, InteriorDepth.LAYER_BACK)
	_add(0.5, "partition", func() -> void:
		_poly(PackedVector2Array([P(px, 0, 0), P(px, 0, ZB), P(px, WALL_H + RISE * ZB, ZB), P(px, WALL_H + RISE * ZB, 0)]),
				Color(0.75, 0.88, 0.96, 0.16))
		line3(P(px, 0, 0), P(px, WALL_H + RISE * ZB, 0), Color("3a424c"), 1.2)
		line3(P(px, 0, ZB), P(px, 0, 0), Color("3a424c"), 0.8), 2)
	plant(span.y - 4.0 if left_meeting else span.x - 2.0, 2.0, 22, seed_value + 5)


## One desk and its chair, placed from the sitter's anchor: the desk in front of them, the chair back behind
## them, the monitor and keyboard on their facing side.
func _desk_items(a: Dictionary) -> void:
	var cx := float(a["x"])
	var f := float(a["facing"])
	var rz := float(a["z"])
	var k := float(a["scale"])
	var i := int(a["spot"])
	var top := float(a["top"])
	var dx := cx + f * 9.0 * k
	var oak := Color("d2b48a")
	var dark := Color("3d434b")
	var lit := _screen_on(i)
	var mx := float(a["monitor_x"])
	var kx := float(a["keyboard_x"])
	var row := "back" if rz > InteriorDepth.FRONT_Z + 1.0 else "front"
	_add(rz + 0.5, "desk " + row, func() -> void:
		shadow(dx - 15 * k, dx + 15 * k, rz - 2, rz + 6, 0.14)
		var ped := dx + f * 9.5 * k
		box(ped - 4.5 * k, ped + 4.5 * k, 0, top - 2.5 * k, rz, rz + 6, dark)
		var leg := dx - f * 13.25 * k
		box(leg - 0.75, leg + 0.75, 0, top - 2.5 * k, rz, rz + 6, dark)
		box(dx - 15 * k, dx + 15 * k, top - 2.5 * k, top, rz - 2, rz + 6, oak, oak.lightened(0.2))
		monitor(mx, rz + 3.0, f, top, lit, i, k)
		keyboard(kx, rz - 0.2, top, k)
		box(kx + f * 6.0 * k - 1.0, kx + f * 6.0 * k + 1.0, top, top + 0.6, rz - 0.6, rz + 0.8, Color("2a2e33"))
		_task_chair(cx, f, rz, FurnitureAnchors.OFFICE_CHAIR_TOP * k, k))
	_add(rz - 2.0, "desk edge " + row, func() -> void:
		front(dx - 15 * k, dx + 15 * k, top - 2.5 * k, top, rz - 2, oak.darkened(0.12))
		var p0 := dx - 14.0 * k if f < 0.0 else dx - 12.5 * k
		var p1 := dx + 12.5 * k if f < 0.0 else dx + 14.0 * k
		front(p0, p1, 7 * k, top - 2.5 * k, rz - 1.6, Color("e4ddd1"))
		line3(P(p0, 7 * k, rz - 1.6), P(p1, 7 * k, rz - 1.6), Color(0, 0, 0, 0.18), 0.6))


func _task_chair(cx: float, f: float, rz: float, seat: float, k: float) -> void:
	box(cx - 5 * k, cx + 5 * k, seat - 2.5 * k, seat, rz - 1, rz + 3, Color("2e3640"))
	var bx := cx - f * 5.5 * k
	box(bx - 1, bx + 1, seat, seat + 13 * k, rz, rz + 2.5, Color("2e3640"))
	box(cx - 0.6, cx + 0.6, 2, seat - 2.5 * k, rz + 0.5, rz + 1.5, Color("6b737c"))
	box(cx - 5 * k, cx + 5 * k, 0, 1.2, rz - 1, rz + 3, Color("50565e"))


## The compact office: one bench desk along its stretch, the pairs facing each other across their screens.
func _office_bench(anchors: Array[Dictionary]) -> void:
	var u := layout.usable(layout.compact_stretch)
	var rz := InteriorDepth.FRONT_Z
	var top := FurnitureAnchors.OFFICE_DESK_TOP
	var oak := Color("d2b48a")
	_add(rz + 0.6, "desk front", func() -> void:
		shadow(u.x + 1, u.y - 1, rz - 2, rz + 6, 0.14)
		for lx: float in [u.x + 2.0, u.y - 3.5]:
			box(lx, lx + 1.5, 0, top - 2.5, rz, rz + 6, Color("3d434b"))
		box(u.x + 1, u.y - 1, top - 2.5, top, rz - 2, rz + 6, oak, oak.lightened(0.2)))
	for a: Dictionary in anchors:
		var cx := float(a["x"])
		var f := float(a["facing"])
		var i := int(a["spot"])
		var mx := float(a["monitor_x"])
		var kx := float(a["keyboard_x"])
		var lit := _screen_on(i)
		_add(rz + 0.5, "", func() -> void:
			monitor(mx - f * 0.8, rz + 3.0, f, top, lit, i, 0.8)
			keyboard(kx, rz - 0.2, top, 0.7)
			_task_chair(cx, f, rz, FurnitureAnchors.OFFICE_CHAIR_TOP, 0.9))
	_add(rz - 2.0, "desk edge front", func() -> void:
		front(u.x + 1, u.y - 1, top - 2.5, top, rz - 2, oak.darkened(0.12))
		front(u.x + 2, u.y - 2, 7, top - 2.5, rz - 1.6, Color("e4ddd1")))


# --- café ------------------------------------------------------------------------------------------------------

func _cafe() -> void:
	_shell(Color("f0e6d5"), Color("e2d3ba"), Color("a97d55"), 3.5)
	wall_rect(0, s.x, 2.5, 26, Color("8d5b3a"))
	var fx := 2.0
	while fx < s.x:
		line3(P(fx, 3, ZB), P(fx, 25, ZB), Color(0, 0, 0, 0.14), 0.6)
		fx += 3.0
	_windows()
	var anchors := seat_anchors("cafe", s, seed_value, layout)
	var runs: Array[Vector2] = []
	if layout == null:
		runs.append(Vector2(s.x * 0.52, s.x * 0.96))
	elif layout.compact:
		pass
	else:
		runs = layout.counter_runs()
	if layout != null and layout.compact:
		_cafe_ledge()
	for r_i in runs.size():
		_cafe_counter(runs[r_i], r_i == 0, anchors)
	# Tables and their chairs (seats 2i and 2i + 1 are table i).
	var t := 0
	while t * 2 + 1 < anchors.size() and anchors[t * 2]["kind"] == "chair":
		var left: Dictionary = anchors[t * 2]
		var right: Dictionary = anchors[t * 2 + 1]
		_cafe_table((float(left["x"]) + float(right["x"])) * 0.5, float(left["scale"]), t)
		t += 1
	for a: Dictionary in anchors:
		if a["kind"] == "stool":
			_stool(float(a["x"]), float(a["scale"]))
	if layout == null:
		plant(s.x * 0.47, 20.0, 24, seed_value + 4, Color("c9734f"))
	else:
		for n: Vector2 in layout.niches:
			if n.y - n.x >= RoomLayout.NICHE_MIN:
				plant((n.x + n.y) * 0.5, 18.0, clampf((n.y - n.x) * 0.9, 16.0, 26.0), seed_value + int(n.x), Color("c9734f"))


## A serving counter over the run (x0..x1) with the stools in front; the first (longest) run also has the back
## counter with the espresso machine, the grinders and the menu board.
func _cafe_counter(run: Vector2, main: bool, anchors: Array[Dictionary]) -> void:
	var c0 := run.x
	var cw := run.y - run.x
	if main:
		var board := Rect2(P(c0 + 10, 64, ZB), P(c0 + cw - 10, 46, ZB) - P(c0 + 10, 64, ZB))
		if board.size.x > 20.0:
			Paint.box(ci, board, Color("2f3a34"), 1, Color("6f442a"), 1)
			var rng := Paint.rng_for(seed_value)
			for i in 4:
				ci.draw_line(board.position + Vector2(4, 4 + i * 3.5), board.position + Vector2(4 + board.size.x * rng.randf_range(0.35, 0.6), 4 + i * 3.5),
						Color(0.95, 0.93, 0.85, 0.7), 0.8)
				ci.draw_line(board.position + Vector2(board.size.x - 10, 4 + i * 3.5), board.position + Vector2(board.size.x - 4, 4 + i * 3.5), Color("f3c66b"), 0.8)
		for sy: float in [36.0, 42.0]:
			wall_rect(c0 + 6, c0 + cw - 4, sy, sy + 1.2, Color("5a3622"))
			var jx := c0 + 8.0
			while jx < c0 + cw - 8:
				wall_rect(jx, jx + 3, sy + 1.2, sy + 4.5, Color(0.9, 0.86, 0.8, 0.9) if int(jx) % 2 == 0 else Color("7a5230"))
				jx += 5.0
		_add(ZB - 2.0, "back counter", func() -> void:
			box(c0 + 4, c0 + cw, 0, 24, ZB - 4, ZB - 0.5, Color("6f442a"), Color("e9e6e0"))
			box(c0 + 10, c0 + 28, 24, 36, ZB - 3.5, ZB - 1, Color("b9c0c7"))
			box(c0 + 12, c0 + 26, 31, 33, ZB - 3.6, ZB - 3.4, Color("2a2f35"))
			for gx: float in [c0 + 34.0, c0 + 40.0]:
				if gx + 4.0 < c0 + cw:
					box(gx, gx + 4, 24, 33, ZB - 3, ZB - 1.5, Color("3b3f45")))
	var mugs: Array[float] = []
	for a: Dictionary in anchors:
		if a["kind"] == "stool" and float(a["x"]) >= c0 - 0.5 and float(a["x"]) <= run.y + 0.5:
			mugs.append(float(a["x"]))
	var prng := Paint.rng_for(seed_value + 1)
	var top := FurnitureAnchors.COUNTER_TOP
	_add(13.0, "counter", func() -> void:
		shadow(c0, c0 + cw, 13, 19, 0.18)
		box(c0, c0 + cw, 0, top - 2.5, 13, 19, Color("8a5c39"), Color("efece7"), Color("6b4329"))
		var fl := c0 + 2.0
		while fl < c0 + cw:
			line3(P(fl, 1, 13), P(fl, top - 3.5, 13), Color(0, 0, 0, 0.13), 0.6)
			fl += 3.0
		box(c0 - 1.5, c0 + cw + 1.5, top - 2.5, top, 12.5, 19.5, Color("e6e2db"), Color("f4f2ee"))
		line3(P(c0, 3, 13), P(c0 + cw, 3, 13), Color(1.0, 0.85, 0.55, 0.25), 1.0)
		for mx: float in mugs:
			box(mx - 1.5, mx + 1.5, top, top + 3.0, 14.0, 15.6, Color("f7f4ee"))
		if main and cw > 40.0:
			var case_x := c0 + cw - 30
			box(case_x, case_x + 26, top, top + 11.5, 14, 18, Color(0.85, 0.93, 1.0, 0.28), Color(0.9, 0.96, 1.0, 0.35), Color(0.8, 0.9, 1.0, 0.25))
			for k in 5:
				_poly(_disc(P(case_x + 4 + k * 4.5, top + 3.0, 15), 1.6, 8), RoomArt.ACCENTS[prng.randi() % RoomArt.ACCENTS.size()].lightened(0.25)))


## A counter stool (refined for the back-view customers, James 8302881646): a round seat, the post, a footrest
## ring at FurnitureAnchors.STOOL_FOOTREST where the customer's feet rest, and the base.
func _stool(sx: float, k: float) -> void:
	_add(InteriorDepth.STOOL_Z + 0.5, "stool", func() -> void:
		var st := FurnitureAnchors.STOOL_TOP * k
		var ring := FurnitureAnchors.STOOL_FOOTREST
		var post := FurnitureAnchors.STOOL_POST_HALF
		var zc := InteriorDepth.STOOL_Z
		shadow(sx - 4, sx + 4, zc - 1.5, zc + 1.5, 0.12)
		box(sx - 4, sx + 4, 0, 0.8, zc - 1.5, zc + 1.5, Color("2b2b2b"))
		box(sx - post, sx + post, 0.8, st - 2.5 * k, zc - 0.5, zc + 0.5, Color("3a3a3a"))
		box(sx - 3.6, sx + 3.6, ring - 0.9, ring, zc - 1.8, zc + 1.8, Color("4a4d52"), Color("6a6e74"))
		box(sx - 5, sx + 5, st - 2.5 * k, st, zc - 2, zc + 2, Color("b07a4a")))


## The compact café's standing ledge (everyone stands there: honest crowding, RoomLayout).
func _cafe_ledge() -> void:
	var u := layout.usable(layout.compact_stretch)
	_add(4.0, "ledge", func() -> void:
		shadow(u.x + 1, u.y - 1, 2, 6, 0.14)
		for lx: float in [u.x + 2.0, u.y - 3.5]:
			box(lx, lx + 1.2, 0, 22, 3, 4.5, Color("2b2b2b"))
		box(u.x + 1, u.y - 1, 22, 24, 2, 6, Color("b07a4a"), Color("c79468")), 0, InteriorDepth.LAYER_BACK)


func _cafe_table(tx: float, k: float, t: int) -> void:
	var tt := FurnitureAnchors.CAFE_TABLE_TOP * k
	var fz := InteriorDepth.FRONT_Z
	var steam := light != null and (light.steam >> (1 + t)) & 1 != 0
	_add(fz + 0.5, "table", func() -> void:
		shadow(tx - 10 * k, tx + 10 * k, 2, 9, 0.14)
		box(tx - 0.9, tx + 0.9, 0, tt - 2.5 * k, 5, 6, Color("2b2b2b"))
		box(tx - 4 * k, tx + 4 * k, 0, 0.8, 3.5, 7.5, Color("2b2b2b"))
		_side_chair(tx - 14 * k, fz, 1.0, Color("b5753f"), k)
		_side_chair(tx + 14 * k, fz, -1.0, Color("b5753f"), k))
	_add(fz + 0.2, "table top", func() -> void:
		box(tx - 9 * k, tx + 9 * k, tt - 2.5 * k, tt, 2.4, 8.5, Color("d6cdbf"), Color("ece6dc"))
		box(tx - 7.5 * k, tx - 4.5 * k, tt, tt + 2.5, 5.5, 7, Color("f7f4ee"))
		box(tx + 4.5 * k, tx + 7.5 * k, tt, tt + 2.5, 5.5, 7, Color("f7f4ee"))
		box(tx - 2 * k, tx + 2 * k, tt, tt + 0.6, 4.5, 7.5, Color("f0ebe2"))
		if steam:
			box(tx - 7.0 * k, tx - 5.0 * k, tt + 2.5, tt + 2.9, 5.8, 6.7, Color("5a3a26"))
			box(tx + 5.0 * k, tx + 7.0 * k, tt + 2.5, tt + 2.9, 5.8, 6.7, Color("5a3a26")))
	_add(fz - 2.6, "table edge", func() -> void:
		front(tx - 9 * k, tx + 9 * k, tt - 2.5 * k, tt, 2.4, Color("c4baab")))


# --- flat ------------------------------------------------------------------------------------------------------

## A flat's unit centre and scale: Vector2(x, scale), scale 0 when the layout has none of that kind.
static func _unit_of(kind: String, p_layout: RoomLayout) -> Vector2:
	if p_layout == null:
		return Vector2(RoomActivity.CLASSIC_UNITS[kind], 1.0)
	if p_layout.compact:
		return Vector2(-1.0, 0.0)
	var it := p_layout.find(kind, 0)
	return Vector2(it.x, it.scale) if it != null else Vector2(-1.0, 0.0)


## A box in a unit's own coordinates (x from its centre, heights scaled with it, depth not).
func ubox(u: Vector2, x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, col: Color,
		top: Color = Color(0, 0, 0, 0), side: Color = Color(0, 0, 0, 0)) -> void:
	box(u.x + x0 * u.y, u.x + x1 * u.y, y0 * u.y, y1 * u.y, z0, z1, col, top, side)


func _apartment() -> void:
	# The flat's own Classic colours (RoomArt.APARTMENT_PALETTES), so a tower keeps its variety of flats.
	var pal: Array = RoomArt.APARTMENT_PALETTES[RoomArt.apartment_palette_index(seed_value)]
	_shell(pal[0], pal[1], Color("b58d62"), 4.0)
	sofa_colour = pal[2]
	if layout != null and layout.compact:
		_studio()
		return
	_windows()
	var duvet_c := RoomArt.apartment_duvet(seed_value, layout)
	var sofa_c := sofa_colour
	var liv := _unit_of("living", layout)
	var kit := _unit_of("kitchen", layout)
	var bed := _unit_of("bedroom", layout)
	# Partitions between neighbouring units of one stretch (the back half only: the room is cut away in front).
	var units: Array = []
	for kind: String in ["living", "kitchen", "bedroom"]:
		var u := _unit_of(kind, layout)
		if u.y > 0.0:
			units.append([u.x - RoomLayout.NOMINAL[kind] * u.y * 0.5, u.x + RoomLayout.NOMINAL[kind] * u.y * 0.5, _stretch_of(u.x)])
	units.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for i in range(1, units.size()):
		if int(units[i][2]) != int(units[i - 1][2]):
			continue
		var wx := (float(units[i - 1][1]) + float(units[i][0])) * 0.5
		_add(12.5, "partition", func() -> void:
			box(wx - 1.5, wx + 1.5, 0, WALL_H + RISE * ZB, 12, ZB, Color("d8cfc0"))
			front(wx - 1.5, wx + 1.5, 0, 62, 12, Color("cfc5b4")))
	if liv.y > 0.0:
		_living(liv, sofa_c)
	if kit.y > 0.0:
		_kitchen(kit)
	if bed.y > 0.0:
		_bedroom(bed, duvet_c)


func _stretch_of(x: float) -> int:
	if layout == null:
		return 0
	for i in layout.stretches.size():
		if x >= layout.stretches[i].x and x <= layout.stretches[i].y:
			return i
	return -1


func _living(u: Vector2, sofa_c: Color) -> void:
	var tv_on := light != null and light.screens & 1 != 0
	var lamp_on := light != null and light.lamps & RoomLighting.LAMP_FLOOR != 0
	_add(ZB - 3.0, "tv", func() -> void:
		ubox(u, -67, -65, 0, 46, ZB - 4, ZB - 3, Color("2d2d2d"))
		ubox(u, -71, -61, 46, 56, ZB - 6, ZB - 1, Color("fff1cf") if lamp_on else Color("f1e3c6"))
		ubox(u, 28, 66, 0, 12, ZB - 6, ZB - 1, Color("3a3f46"))
		ubox(u, 32, 62, 14, 36, ZB - 3.5, ZB - 3, Color("3d6f8f") if tv_on else Color("15181c"))
		ubox(u, 46, 48, 12, 14, ZB - 3.5, ZB - 3, Color("2a2e33")))
	_add(17.0, "sofa", func() -> void:
		_poly(PackedVector2Array([P(u.x - 70 * u.y, 0.1, 3), P(u.x + 38 * u.y, 0.1, 3), P(u.x + 38 * u.y, 0.1, 19), P(u.x - 70 * u.y, 0.1, 19)]), Color("d9cdb7"))
		shadow(u.x - 68 * u.y, u.x - 2 * u.y, 8, 21, 0.2)
		ubox(u, -66, -4, 0, 4, 8.5, 20.5, Color("3a2e24"))
		ubox(u, -66, -4, 4, FurnitureAnchors.SOFA_SEAT_TOP, 8, 18, sofa_c, sofa_c.lightened(0.12))
		ubox(u, -66, -4, 4, FurnitureAnchors.SOFA_BACK_TOP, 17, 21, sofa_c.darkened(0.08))
		ubox(u, -69, -64, 4, 22, 8, 21, sofa_c.darkened(0.04))
		ubox(u, -6, -1, 4, 22, 8, 21, sofa_c.darkened(0.04))
		ubox(u, -60, -50, FurnitureAnchors.SOFA_SEAT_TOP, FurnitureAnchors.SOFA_SEAT_TOP + 8, 15, 17, Color("7e8f6e")))
	_add(3.0, "coffee table", func() -> void:
		shadow(u.x + 6 * u.y, u.x + 32 * u.y, 3, 8, 0.14)
		ubox(u, 7, 9, 0, 8, 4, 7, Color("6b4a33"))
		ubox(u, 29, 31, 0, 8, 4, 7, Color("6b4a33"))
		ubox(u, 6, 32, 8, 11, 3, 8, Color("8a6447"), Color("a07a58"))
		ubox(u, 12, 18, 11, 13, 4.5, 6.5, Color("e9e0cf")))


func _kitchen(u: Vector2) -> void:
	wall_rect(u.x - 40 * u.y, u.x + 20 * u.y, 24 * u.y, 38 * u.y, Color("d9d2c5"))
	_add(ZB - 0.2, "cabinets", func() -> void:
		ubox(u, -40, 20, 40, 56, ZB - 4, ZB, Color("c8a57c"))
		for k in 3:
			var kx := u.x + (-40.0 + 60.0 * (k + 1) / 3.0) * u.y
			line3(P(kx, 41 * u.y, ZB - 4), P(kx, 55 * u.y, ZB - 4), Color(0, 0, 0, 0.18), 0.6))
	_add(15.0, "kitchen", func() -> void:
		shadow(u.x - 40 * u.y, u.x + 22 * u.y, 15, ZB, 0.15)
		ubox(u, -40, 22, 0, 24, 15, ZB - 0.5, Color("e8e3da"), Color("3b3f45"))
		for k in 3:
			var kx := u.x + (-40.0 + 62.0 * (k + 1) / 3.0) * u.y
			line3(P(kx, 1, 15), P(kx, 23 * u.y, 15), Color(0, 0, 0, 0.14), 0.6)
		ubox(u, -32, -18, 24, 24.6, 17, 21, Color("1e2226"))
		ubox(u, -10, -2, 24, 30, 17, 19, Color("b58d62"))
		shadow(u.x + 24 * u.y, u.x + 41 * u.y, 13, ZB, 0.15)
		ubox(u, 24, 41, 0, 60, 13, ZB - 0.5, Color("dfe3e7"), Color("eef1f3"), Color("bfc6cd"))
		line3(P(u.x + 24 * u.y, 38 * u.y, 13), P(u.x + 41 * u.y, 38 * u.y, 13), Color("b7bec6"), 0.8)
		ubox(u, 26.5, 27.5, 42, 52, 12.6, 13, Color("8a929b")))


func _bedroom(u: Vector2, duvet_c: Color) -> void:
	var lamp_on := light != null and light.lamps & RoomLighting.LAMP_BEDSIDE != 0
	var k := u.y
	var bt := FurnitureAnchors.BED_TOP
	# A framed print over the wardrobe side of the wall.
	var fr := Rect2(P(u.x + 14 * k, 52 * k, ZB), P(u.x + 32 * k, 38 * k, ZB) - P(u.x + 14 * k, 52 * k, ZB))
	Paint.box(ci, fr, Color("efe8da"), 0, Color("6b4a33"), 1)
	Paint.colored_polygon(ci, PackedVector2Array([fr.position + Vector2(2, fr.size.y - 2), fr.position + Vector2(fr.size.x * 0.45, fr.size.y * 0.45),
			fr.position + Vector2(fr.size.x - 2, fr.size.y - 2)]), Color("8fa58a"))
	_add(18.0, "bed", func() -> void:
		shadow(u.x - 51 * k, u.x + 19 * k, 3, 19, 0.2)
		ubox(u, -52, -47, 0, 34, 3, 19, Color("7a5a40"))
		ubox(u, -47, 19, 0, 4, 3.5, 18.5, Color("6b4a33"))
		ubox(u, -47, 19, 4, bt, 3, 19, Color("f5f2ec"), Color("fbfaf7"))
		ubox(u, -45, -33, bt, bt + 4, 11, 18, Color("ffffff"))
		ubox(u, -45, -33, bt, bt + 4, 4, 10.5, Color("fafafa"))
		# The made duvet's back half (the partner's side).
		box(u.x - 31 * k, u.x + 19.5 * k, bt * k - 1.5, bt * k + 2.5, 11.0, 18.6, duvet_c, duvet_c.lightened(0.12))
		ubox(u, 22, 32, 0, 14, 12, 18, Color("8a6447"))
		ubox(u, 26.5, 27.5, 14, 21, 14.5, 15.5, Color("2d2d2d"))
		ubox(u, 23, 31, 21, 28, 13, 17, Color("fff1cf") if lamp_on else Color("f1e3c6"))
		shadow(u.x + 35 * k, u.x + 54 * k, 14, ZB, 0.15)
		ubox(u, 35, 54, 0, 64, 14, ZB - 0.5, Color("cbb79c"), Color("d8c8b0"), Color("a8916f"))
		line3(P(u.x + 44.5 * k, 2, 14), P(u.x + 44.5 * k, 62 * k, 14), Color("a8916f"), 0.8))
	_add(11.0, "duvet front", func() -> void:
		# The made duvet's front half: over the partner behind, under the front sleeper (whose own covers match).
		box(u.x - 31 * k, u.x + 19.5 * k, bt * k - 1.5, bt * k + 2.5, 2.6, 11.0, duvet_c, duvet_c.lightened(0.12))
		box(u.x - 1 * k, u.x + 19.8 * k, bt * k + 2.5, bt * k + 3.5, 2.5, 11.0, duvet_c.darkened(0.2)))


## The compact studio: a sofa bed along its stretch (the three places on it), a rug and a shelf.
func _studio() -> void:
	var u := layout.usable(layout.compact_stretch)
	var sofa_c := sofa_colour
	var duvet_c := RoomArt.apartment_duvet(seed_value, layout)
	wall_rect(u.x + 4, u.y - 4, 40, 42, Color("8a6447"))
	_add(17.0, "sofa", func() -> void:
		_poly(PackedVector2Array([P(u.x + 1, 0.1, 3), P(u.y - 1, 0.1, 3), P(u.y - 1, 0.1, 19), P(u.x + 1, 0.1, 19)]), Color("d9cdb7"))
		shadow(u.x + 1, u.y - 1, 8, 21, 0.2)
		box(u.x + 1, u.y - 1, 0, 4, 8.5, 20.5, Color("3a2e24"))
		box(u.x + 1, u.y - 1, 4, FurnitureAnchors.SOFA_SEAT_TOP, 8, 18, sofa_c, sofa_c.lightened(0.12))
		box(u.x + 1, u.y - 1, 4, FurnitureAnchors.SOFA_BACK_TOP, 17, 21, sofa_c.darkened(0.08))
		box(u.x + 1, minf(u.x + 14, u.y - 1), FurnitureAnchors.SOFA_SEAT_TOP, FurnitureAnchors.SOFA_SEAT_TOP + 4, 10, 17, duvet_c))


# --- Manager's Office -------------------------------------------------------------------------------------------

func _manager() -> void:
	_shell(Color("ece5d8"), Color("dcd2c2"), Color("7a5a40"), 4.0)
	wall_rect(0, s.x, 2.5, 28, Color("6f533c"))
	var px := 10
	while px < int(s.x) - 10:
		wall_rect(px, px + 18, 6, 24, Color(0, 0, 0, 0.07))
		px += 22
	_windows()
	var dx := s.x - 58.0
	var pq := Rect2(P(dx - 30, 60, ZB), P(dx + 30, 48, ZB) - P(dx - 30, 60, ZB))
	Paint.box(ci, pq, Color("2a2622"), 1, Color("d4af37"), 1)
	var sign_h := 5.0
	Paint.block_text(ci, Vector2(pq.position.x + (pq.size.x - Paint.block_text_width("RBSB-TOWER", sign_h)) * 0.5, pq.position.y + (pq.size.y - sign_h) * 0.5),
			"RBSB-TOWER", sign_h, Color("e8c766"))
	_add(ZB - 3.0, "bookcase", func() -> void:
		shadow(8, 38, 16, ZB, 0.16)
		box(8, 38, 0, 66, 16, ZB - 0.5, Color("5d4634"), Color("6e5440"), Color("3e2e22"))
		var rng := Paint.rng_for(seed_value + 2)
		for k in 3:
			var sy := 30.0 + k * 12.0
			front(10, 36, sy, sy + 1.2, 16, Color("3e2e22"))
			var bx := 11.0
			while bx < 34:
				var bw := 2.0 + float(rng.randi() % 2)
				front(bx, bx + bw, sy + 1.2, sy + 8 + float(rng.randi() % 2), 16, RoomArt.ACCENTS[rng.randi() % RoomArt.ACCENTS.size()].darkened(0.3))
				bx += bw + 0.7
		front(10, 36, 2, 27, 16, Color("6e5440"))
		line3(P(23, 3, 16), P(23, 26, 16), Color("3e2e22"), 0.7)
		plant(s.x - 14, ZB - 5, 30, seed_value + 7, Color("c9b79c")))
	_add(13.0, "meeting table", func() -> void:
		var mx := 72.0
		_poly(PackedVector2Array([P(36, 0.1, 6), P(106, 0.1, 6), P(106, 0.1, 20), P(36, 0.1, 20)]), Color("9b6b4f"))
		shadow(mx - 18, mx + 18, 10, 16)
		box(mx - 1.2, mx + 1.2, 0, 16, 12.5, 13.5, Color("4b3a2c"))
		box(mx - 18, mx + 18, 16, 19, 10, 16, Color("7a5a40"), Color("8c6a4c"))
		box(mx - 4, mx + 3, 19, 19.6, 12, 14, Color("f4f1ea"))
		_armchair(mx - 27, 13.0, 1.0)
		_armchair(mx + 27, 13.0, -1.0))
	var a: Dictionary = seat_anchors("manager_office", s, seed_value, null)[0]
	var cx := float(a["x"])
	var cf := float(a["facing"])
	var top := FurnitureAnchors.MANAGER_DESK_TOP
	var lit := _screen_on(0)
	var mxv := float(a["monitor_x"])
	var kxv := float(a["keyboard_x"])
	_add(9.5, "manager chair", func() -> void:
		shadow(dx - 26, dx + 26, 4, 14, 0.2)
		box(dx - 26, dx + 26, top - 3, top, 4, 14, Color("7a5a40"), Color("8c6a4c"))
		monitor(mxv, 11.0, cf, top, lit, 1)
		keyboard(kxv, 8.8, top)
		box(dx - 22, dx - 21, top, top + 10, 9, 10, Color("2b2b2b"))
		box(dx - 24, dx - 18, top + 10, top + 13, 8, 11, Color("d9b64a"))
		var seat := FurnitureAnchors.MANAGER_CHAIR_TOP
		box(cx - 6, cx + 6, seat - 3, seat, 7, 11, Color("2a2420"))
		var cb := cx - cf * 6.75
		box(cb - 1.25, cb + 1.25, seat, 32, 7.5, 10.5, Color("2a2420"))
		box(cx - 0.6, cx + 0.6, 2, seat - 3, 8.5, 9.5, Color("6b737c"))
		box(cx - 6, cx + 6, 0, 1.2, 7, 11, Color("50565e")))
	_add(4.0, "manager panel", func() -> void:
		front(dx - 26, dx + 26, top - 3, top, 4, Color("6f533c"))
		box(dx - 24, dx + 24, 1.5, top - 3, 4.5, 13, Color("6f533c"), Color(0, 0, 0, 0), Color("5a4331"))
		front(dx - 24, dx + 24, 0, 1.5, 4.5, Color("3e2e22"))
		for k in 3:
			front(dx - 22 + k * 15.5, dx - 9 + k * 15.5, 4, top - 6, 4.4, Color(0, 0, 0, 0.06))
		var plate := Rect2(P(dx - 12, 13, 4.3), P(dx + 12, 8, 4.3) - P(dx - 12, 13, 4.3))
		Paint.box(ci, plate, Color("1f2329"), 0, Color("c9a447"), 1)
		var nh := 3.2
		Paint.block_text(ci, Vector2(plate.get_center().x - Paint.block_text_width("SHANO", nh) * 0.5, plate.position.y + (plate.size.y - nh) * 0.5),
				"SHANO", nh, Color("e2c160")))


func _armchair(x: float, z: float, facing: float) -> void:
	var c := Color("8a7f72")
	shadow(x - 7, x + 7, z - 4, z + 4, 0.14)
	box(x - 6, x + 6, 0, 3, z - 3.5, z + 3.5, Color("3a2e24"))
	box(x - 6, x + 6, 3, FurnitureAnchors.SIDE_CHAIR_TOP, z - 4, z + 4, c, c.lightened(0.1))
	var bx := x - facing * 6.0
	box(bx - 2, bx + 2, 3, FurnitureAnchors.SIDE_CHAIR_TOP + 14, z - 4, z + 4, c.darkened(0.1))


# --- lighting and animation ----------------------------------------------------------------------------------

## Ceiling lamps: panels (pendants over the café), bright while the room is lit.
func _lights() -> void:
	var lit := light != null and (light.lit or light.public)
	var spacing := {"office": 54.0, "cafe": 46.0, "apartment": 70.0, "manager_office": 64.0}.get(type_id, 60.0) as float
	var n := maxi(1, int(s.x / spacing))
	var top := WALL_H + RISE * ZB
	for i in n:
		var x := s.x * (i + 0.5) / n
		if type_id == "cafe":
			var z := 16.0 if layout == null and x > s.x * 0.5 else 8.0
			var lamp := P(x, top - 22.0, z)
			ci.draw_line(Vector2(lamp.x, CEIL), lamp, Color("1b1b1b"), 0.7)
			Paint.colored_polygon(ci, PackedVector2Array([lamp + Vector2(-4, 5), lamp + Vector2(4, 5), lamp + Vector2(2, 0), lamp + Vector2(-2, 0)]), Color("22262b"))
			if lit:
				ci.draw_rect(Rect2(lamp + Vector2(-3, 5), Vector2(6, 1.2)), Color("ffe3b3"))
				Paint.glow(ci, lamp + Vector2(0, 6), Vector2(8, 4), Color(1.0, 0.85, 0.6, 0.35), 12)
		else:
			var a := P(x - 8, top - 0.5, 10)
			ci.draw_rect(Rect2(a, Vector2(16, 1.2)), Color("fff6e4") if lit else Color("d9d6cf"))
			if lit:
				Paint.glow(ci, a + Vector2(8, 1.5), Vector2(11, 4), Color(1.0, 0.88, 0.65, 0.3), 12)
	if lit:
		Paint.light_cone(ci, Vector2(s.x * 0.5, CEIL + 1.5), s.x * 0.5, s.x * 0.9, FY - CEIL - 6, Color(1.0, 0.86, 0.6, 0.05))


func _anim(t: float) -> void:
	match type_id:
		"apartment":
			if layout != null and layout.compact:
				return
			var u := _unit_of("living", layout)
			if u.y > 0.0 and light.screens & 1 != 0:
				var a := P(u.x + 32 * u.y, 36 * u.y, ZB - 3.5)
				var b := P(u.x + 62 * u.y, 14 * u.y, ZB - 3.5)
				var f := 0.5 + 0.5 * sin(t * 7.3) * sin(t * 2.1 + 1.0)
				ci.draw_rect(Rect2(a, b - a), Color(0.55, 0.75, 0.95, 0.10 + 0.12 * f))
		"cafe":
			if layout != null and layout.compact:
				return
			var runs: Array[Vector2] = []
			if layout == null:
				runs.append(Vector2(s.x * 0.52, s.x * 0.96))
			else:
				runs = layout.counter_runs()
			if not runs.is_empty() and light.steam & 1 != 0:
				var c0 := runs[0].x
				_steam(P(c0 + 19, 37, ZB - 2.5), t)
			var anchors := seat_anchors("cafe", s, seed_value, layout)
			var i := 0
			while i * 2 + 1 < anchors.size() and anchors[i * 2]["kind"] == "chair":
				if (light.steam >> (1 + i)) & 1 != 0:
					var tx := (float(anchors[i * 2]["x"]) + float(anchors[i * 2 + 1]["x"])) * 0.5
					var k := float(anchors[i * 2]["scale"])
					_steam(P(tx - 6 * k, FurnitureAnchors.CAFE_TABLE_TOP * k + 3.0, 6.2), t + i)
					_steam(P(tx + 6 * k, FurnitureAnchors.CAFE_TABLE_TOP * k + 3.0, 6.2), t + i + 0.5)
				i += 1


func _steam(at: Vector2, t: float) -> void:
	for k in 3:
		var ph := fposmod(t * 0.6 + k / 3.0, 1.0)
		var p := at + Vector2(sin((t + k) * 2.3) * 1.2, -ph * 9.0)
		ci.draw_circle(p, 1.0 + ph * 1.2, Color(1, 1, 1, 0.35 * (1.0 - ph)))
