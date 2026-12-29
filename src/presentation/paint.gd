## Small drawing helpers shared by the procedural artwork. All art in RBSB-Tower is drawn
## from vector primitives at runtime (no bitmap assets), so it stays sharp at any zoom or
## resolution and is entirely original.
class_name Paint
extends RefCounted


## Polygons smaller than this (in px², at 100% zoom) cannot be seen and are not drawn.
const MIN_VISIBLE_AREA := 0.05


## The one path by which RBSB-Tower submits filled polygons, to a CanvasItem or an ArtMesh.
##
## Godot 4.7's renderer re-triangulates every draw_polygon() and computes the winding from
## absolute float32 coordinates. For a tiny polygon away from the origin that sum is dominated
## by rounding, the winding comes out wrong and the engine logs "Invalid polygon data,
## triangulation failed" (proven by tests/unit/test_art_mesh.gd). Here the polygon is measured
## and triangulated relative to its first vertex, where the arithmetic is exact enough, and the
## triangles are submitted directly so the engine never has to triangulate them again.
static func polygon(ci: Object, points: PackedVector2Array, colors: PackedColorArray) -> void:
	var n := points.size()
	if n < 3 or local_area(points) < MIN_VISIBLE_AREA:
		return
	var idx := triangulate_local(points)
	if idx.is_empty():
		# Only a genuinely self-intersecting outline gets here: a bug in the calling artwork.
		push_error("Paint.polygon: self-intersecting polygon not drawn: %s" % [points])
		return
	if ci is CanvasItem:
		RenderingServer.canvas_item_add_triangle_array((ci as CanvasItem).get_canvas_item(), idx, points, colors)
	else:
		ci.call("add_triangles", idx, points, colors)


static func colored_polygon(ci: Object, points: PackedVector2Array, color: Color) -> void:
	polygon(ci, points, PackedColorArray([color]))


## Unsigned area computed relative to the first vertex (numerically stable for small shapes).
static func local_area(points: PackedVector2Array) -> float:
	var o := points[0]
	var a := 0.0
	for i in range(1, points.size() - 1):
		a += (points[i] - o).cross(points[i + 1] - o)
	return absf(a) * 0.5


## Triangle indices for `points`, computed after moving the polygon to the origin.
static func triangulate_local(points: PackedVector2Array) -> PackedInt32Array:
	var o := points[0]
	var local := PackedVector2Array()
	local.resize(points.size())
	for i in points.size():
		local[i] = points[i] - o
	return Geometry2D.triangulate_polygon(local)


static func vgrad(ci: Object, r: Rect2, top: Color, bottom: Color) -> void:
	polygon(ci, PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
			PackedColorArray([top, top, bottom, bottom]))


## The part of vgrad(r, top, bottom) between y_lo and y_hi, with the colours it would have had,
## so a gradient can be clipped to its visible band without changing how it looks.
static func vgrad_band(ci: Object, r: Rect2, top: Color, bottom: Color, y_lo: float, y_hi: float) -> void:
	var a := maxf(r.position.y, y_lo)
	var b := minf(r.end.y, y_hi)
	if b <= a or r.size.y <= 0.0:
		return
	var ca := top.lerp(bottom, (a - r.position.y) / r.size.y)
	var cb := top.lerp(bottom, (b - r.position.y) / r.size.y)
	vgrad(ci, Rect2(r.position.x, a, r.size.x, b - a), ca, cb)


static func hgrad(ci: Object, r: Rect2, left: Color, right: Color) -> void:
	polygon(ci, PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
			PackedColorArray([left, right, right, left]))


## Rounded, optionally bordered box (uses a shared StyleBoxFlat per call).
static func box(ci: Object, r: Rect2, fill: Color, radius: float = 2.0, border: Color = Color.TRANSPARENT, border_w: int = 0) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_corner_radius_all(int(radius))
	sb.corner_detail = 4
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 0.6
	if border_w > 0:
		sb.border_color = border
		sb.set_border_width_all(border_w)
	ci.draw_style_box(sb, r)


## Downward cone of light from a ceiling fixture.
static func light_cone(ci: Object, top_center: Vector2, top_w: float, bottom_w: float, height: float, color: Color) -> void:
	var clear := Color(color, 0.0)
	polygon(ci, PackedVector2Array([
		top_center + Vector2(-top_w * 0.5, 0), top_center + Vector2(top_w * 0.5, 0),
		top_center + Vector2(bottom_w * 0.5, height), top_center + Vector2(-bottom_w * 0.5, height)]),
		PackedColorArray([color, color, clear, clear]))


## Soft elliptical glow (radial falloff approximated by a triangle fan).
static func glow(ci: Object, center: Vector2, radius: Vector2, color: Color, segments: int = 20) -> void:
	var pts := PackedVector2Array([center])
	var cols := PackedColorArray([color])
	var clear := Color(color, 0.0)
	for i in segments + 1:
		var a := TAU * i / segments
		pts.append(center + Vector2(cos(a) * radius.x, sin(a) * radius.y))
		cols.append(clear)
	for i in segments:
		polygon(ci, PackedVector2Array([pts[0], pts[i + 1], pts[i + 2]]), PackedColorArray([cols[0], cols[i + 1], cols[i + 2]]))


static func leaf_cluster(ci: Object, base: Vector2, size: float, color: Color, rng: RandomNumberGenerator, sway: float = 0.0) -> void:
	var dark := color.darkened(0.25)
	var light := color.lightened(0.18)
	for i in 7:
		var off := Vector2(rng.randf_range(-0.55, 0.55) * size + sway * (i % 3), -rng.randf_range(0.2, 1.0) * size)
		var rad := size * rng.randf_range(0.28, 0.42)
		ci.draw_circle(base + off, rad, dark if i < 3 else (light if i == 6 else color), true, -1.0, true)


## Deterministic RNG seeded from integers (used for per-room visual variation).
static func rng_for(a: int, b: int = 0, c: int = 0) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([a, b, c])
	return rng


# --- M3: block lettering ---------------------------------------------------------------------

## An original 5 x 7 block alphabet (only the letters signs in the game use), drawn as filled
## rectangles so it works both directly and in an ArtMesh (which has no text drawing).
const BLOCK_GLYPHS := {
	"A": [".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
	"B": ["####.", "#...#", "#...#", "####.", "#...#", "#...#", "####."],
	"E": ["#####", "#....", "#....", "####.", "#....", "#....", "#####"],
	"H": ["#...#", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
	"N": ["#...#", "##..#", "##..#", "#.#.#", "#..##", "#..##", "#...#"],
	"O": [".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
	"R": ["####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"],
	"S": [".####", "#....", "#....", ".###.", "....#", "....#", "####."],
	"T": ["#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."],
	"W": ["#...#", "#...#", "#...#", "#.#.#", "#.#.#", "##.##", "#...#"],
	"-": [".....", ".....", ".....", ".###.", ".....", ".....", "....."],
	" ": [".....", ".....", ".....", ".....", ".....", ".....", "....."],
}


## The width of `text` in block letters `height` tall (one pixel column between letters).
static func block_text_width(text: String, height: float) -> float:
	var px := height / 7.0
	return maxf(text.length() * 6.0 - 1.0, 0.0) * px


## Draws `text` (unknown characters are skipped as spaces) in block letters `height` tall, its top
## left at `pos`. Each row's runs of set pixels become one rectangle.
static func block_text(ci: Object, pos: Vector2, text: String, height: float, color: Color) -> void:
	var px := height / 7.0
	var x0 := pos.x
	for ch in text.to_upper():
		var rows: Array = BLOCK_GLYPHS.get(ch, BLOCK_GLYPHS[" "])
		for ry in rows.size():
			var row: String = rows[ry]
			var cx := 0
			while cx < row.length():
				if row[cx] != "#":
					cx += 1
					continue
				var run := cx
				while run < row.length() and row[run] == "#":
					run += 1
				ci.draw_rect(Rect2(x0 + cx * px, pos.y + ry * px, (run - cx) * px, px), color)
				cx = run
		x0 += 6.0 * px
