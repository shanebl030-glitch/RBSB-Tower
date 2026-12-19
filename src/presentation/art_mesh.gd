## Records CanvasItem-style draw calls (rects, lines, polygons, circles, arcs, rounded boxes)
## into one vertex-coloured triangle mesh, so a complex static drawing becomes a single draw
## call. Draw order is preserved. Circles get a thin alpha feather so edges stay smooth.
##
## It implements the subset of the CanvasItem drawing API used by RoomArt/Paint, so the same
## artwork code can draw either directly or into a mesh.
class_name ArtMesh
extends RefCounted

const FEATHER := 0.6

var verts := PackedVector2Array()
var cols := PackedColorArray()


func tri(a: Vector2, b: Vector2, c: Vector2, ca: Color, cb: Color, cc: Color) -> void:
	verts.append(a)
	verts.append(b)
	verts.append(c)
	cols.append(ca)
	cols.append(cb)
	cols.append(cc)


func quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, color: Color) -> void:
	tri(a, b, c, color, color, color)
	tri(a, c, d, color, color, color)


func draw_rect(rect: Rect2, color: Color, filled: bool = true, width: float = -1.0, _aa: bool = false) -> void:
	var r := rect.abs()
	if filled:
		quad(r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), color)
		return
	var w := maxf(width, 1.0)
	var h := w * 0.5
	draw_rect(Rect2(r.position.x - h, r.position.y - h, r.size.x + w, w), color)
	draw_rect(Rect2(r.position.x - h, r.end.y - h, r.size.x + w, w), color)
	draw_rect(Rect2(r.position.x - h, r.position.y + h, w, r.size.y - w), color)
	draw_rect(Rect2(r.end.x - h, r.position.y + h, w, r.size.y - w), color)


func draw_line(from: Vector2, to: Vector2, color: Color, width: float = -1.0, antialiased: bool = false) -> void:
	var d := to - from
	if d.length_squared() < 0.000001:
		return
	var dir := d.normalized().orthogonal()
	var n := dir * (maxf(width, 1.0) * 0.5)
	quad(from + n, to + n, to - n, from - n, color)
	if antialiased:
		# Feathered edges fading to transparent, like the renderer's own antialiased lines.
		var clear := Color(color, 0.0)
		var f := dir * FEATHER
		tri(from + n, to + n, to + n + f, color, color, clear)
		tri(from + n, to + n + f, from + n + f, color, clear, clear)
		tri(from - n, to - n - f, to - n, color, clear, color)
		tri(from - n, from - n - f, to - n - f, color, clear, clear)


func draw_polyline(points: PackedVector2Array, color: Color, width: float = -1.0, antialiased: bool = false) -> void:
	for i in points.size() - 1:
		draw_line(points[i], points[i + 1], color, width, antialiased)


## Triangles already computed by Paint.polygon(). `colors` holds one colour or one per point.
func add_triangles(indices: PackedInt32Array, points: PackedVector2Array, colors: PackedColorArray) -> void:
	var single := colors.size() == 1
	for k in range(0, indices.size() - 2, 3):
		var a := indices[k]
		var b := indices[k + 1]
		var c := indices[k + 2]
		tri(points[a], points[b], points[c], colors[0 if single else a], colors[0 if single else b], colors[0 if single else c])


func draw_colored_polygon(points: PackedVector2Array, color: Color, _uvs: PackedVector2Array = PackedVector2Array(), _tex: Texture2D = null) -> void:
	var c := PackedColorArray()
	c.resize(points.size())
	c.fill(color)
	draw_polygon(points, c)


func draw_polygon(points: PackedVector2Array, colors: PackedColorArray, _uvs: PackedVector2Array = PackedVector2Array(), _tex: Texture2D = null) -> void:
	if points.size() < 3:
		return
	var single := colors.size() == 1
	var idx := Geometry2D.triangulate_polygon(points)
	if idx.is_empty():
		# Degenerate or self-intersecting: fall back to a fan (all our shapes are near-convex).
		for i in range(1, points.size() - 1):
			idx.append_array(PackedInt32Array([0, i, i + 1]))
	for k in range(0, idx.size(), 3):
		var a := idx[k]
		var b := idx[k + 1]
		var c := idx[k + 2]
		tri(points[a], points[b], points[c], colors[0 if single else a], colors[0 if single else b], colors[0 if single else c])


func draw_circle(center: Vector2, radius: float, color: Color, filled: bool = true, width: float = -1.0, _aa: bool = false) -> void:
	var seg := clampi(int(radius * 1.2) + 10, 12, 48)
	if not filled:
		draw_arc(center, radius, 0.0, TAU, seg, color, width)
		return
	var clear := Color(color, 0.0)
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var d0 := Vector2(cos(a0), sin(a0))
		var d1 := Vector2(cos(a1), sin(a1))
		tri(center, center + d0 * radius, center + d1 * radius, color, color, color)
		# Feathered rim for a smooth edge at any zoom.
		var o0 := center + d0 * (radius + FEATHER)
		var o1 := center + d1 * (radius + FEATHER)
		tri(center + d0 * radius, o0, o1, color, clear, clear)
		tri(center + d0 * radius, o1, center + d1 * radius, color, clear, color)


func draw_arc(center: Vector2, radius: float, start: float, end: float, point_count: int, color: Color, width: float = -1.0, _aa: bool = false) -> void:
	var pts := PackedVector2Array()
	for i in point_count:
		var a := lerpf(start, end, float(i) / maxf(1.0, point_count - 1))
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	draw_polyline(pts, color, width)


## Supports StyleBoxFlat (fill, uniform corner radius, uniform border).
func draw_style_box(sb: StyleBox, rect: Rect2) -> void:
	var flat := sb as StyleBoxFlat
	if flat == null:
		return
	var radius := minf(float(flat.corner_radius_top_left), minf(rect.size.x, rect.size.y) * 0.5)
	var bw := float(flat.border_width_left)
	if bw > 0.0:
		_rounded(rect, radius, flat.border_color)
		_rounded(rect.grow(-bw), maxf(0.0, radius - bw), flat.bg_color)
	else:
		_rounded(rect, radius, flat.bg_color)


func _rounded(r: Rect2, radius: float, color: Color) -> void:
	if radius <= 0.25:
		draw_rect(r, color)
		return
	var pts := PackedVector2Array()
	var corners: Array[Vector2] = [Vector2(r.end.x - radius, r.position.y + radius), Vector2(r.end.x - radius, r.end.y - radius),
		Vector2(r.position.x + radius, r.end.y - radius), Vector2(r.position.x + radius, r.position.y + radius)]
	var starts: Array[float] = [-PI * 0.5, 0.0, PI * 0.5, PI]
	for k in 4:
		for i in 5:
			var a := starts[k] + PI * 0.5 * i / 4.0
			pts.append(corners[k] + Vector2(cos(a), sin(a)) * radius)
	var c := center_of(pts)
	for i in pts.size():
		tri(c, pts[i], pts[(i + 1) % pts.size()], color, color, color)


static func center_of(pts: PackedVector2Array) -> Vector2:
	var s := Vector2.ZERO
	for p: Vector2 in pts:
		s += p
	return s / pts.size()


func vertex_count() -> int:
	return verts.size()


func build() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if verts.is_empty():
		return mesh
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
