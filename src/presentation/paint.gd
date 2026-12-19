## Small drawing helpers shared by the procedural artwork. All art in RBSB-Tower is drawn
## from vector primitives at runtime (no bitmap assets), so it stays sharp at any zoom or
## resolution and is entirely original.
class_name Paint
extends RefCounted


## Shapes thinner than this are skipped: the renderer cannot triangulate zero-area polygons.
const MIN_EXTENT := 0.01


static func vgrad(ci: Object, r: Rect2, top: Color, bottom: Color) -> void:
	if r.size.x < MIN_EXTENT or r.size.y < MIN_EXTENT:
		return
	ci.draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
			PackedColorArray([top, top, bottom, bottom]))


static func hgrad(ci: Object, r: Rect2, left: Color, right: Color) -> void:
	if r.size.x < MIN_EXTENT or r.size.y < MIN_EXTENT:
		return
	ci.draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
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
	if height < MIN_EXTENT or maxf(top_w, bottom_w) < MIN_EXTENT:
		return
	var clear := Color(color, 0.0)
	ci.draw_polygon(PackedVector2Array([
		top_center + Vector2(-top_w * 0.5, 0), top_center + Vector2(top_w * 0.5, 0),
		top_center + Vector2(bottom_w * 0.5, height), top_center + Vector2(-bottom_w * 0.5, height)]),
		PackedColorArray([color, color, clear, clear]))


## Soft elliptical glow (radial falloff approximated by a triangle fan).
static func glow(ci: Object, center: Vector2, radius: Vector2, color: Color, segments: int = 20) -> void:
	if radius.x < MIN_EXTENT or radius.y < MIN_EXTENT:
		return
	var pts := PackedVector2Array([center])
	var cols := PackedColorArray([color])
	var clear := Color(color, 0.0)
	for i in segments + 1:
		var a := TAU * i / segments
		pts.append(center + Vector2(cos(a) * radius.x, sin(a) * radius.y))
		cols.append(clear)
	for i in segments:
		ci.draw_polygon(PackedVector2Array([pts[0], pts[i + 1], pts[i + 2]]), PackedColorArray([cols[0], cols[i + 1], cols[i + 2]]))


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
