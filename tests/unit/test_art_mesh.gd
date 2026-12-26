extends TestCase


func test_primitives_produce_matching_vertex_and_colour_counts() -> void:
	var m := ArtMesh.new()
	m.draw_rect(Rect2(0, 0, 10, 10), Color.RED)
	check_eq(m.vertex_count(), 6, "filled rect = 2 triangles")
	m.draw_rect(Rect2(0, 0, 10, 10), Color.RED, false, 2.0)
	check_eq(m.vertex_count(), 6 + 24, "outlined rect = 4 bars")
	m.draw_line(Vector2.ZERO, Vector2(5, 5), Color.BLUE, 1.0)
	m.draw_line(Vector2.ONE, Vector2.ONE, Color.BLUE, 1.0) # zero length: ignored
	check_eq(m.vertex_count(), 36, "line = quad; zero-length line skipped")
	m.draw_circle(Vector2(5, 5), 4.0, Color.GREEN, true, -1.0, true)
	m.draw_colored_polygon(PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]), Color.WHITE)
	m.draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(2, 3)]), PackedColorArray([Color.RED, Color.GREEN, Color.BLUE]))
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(3)
	sb.border_color = Color.BLACK
	sb.set_border_width_all(1)
	m.draw_style_box(sb, Rect2(0, 0, 20, 10))
	check_eq(m.verts.size(), m.cols.size(), "one colour per vertex")
	check_eq(m.verts.size() % 3, 0, "whole triangles only")
	var mesh := m.build()
	check_eq(mesh.get_surface_count(), 1, "single surface = single draw call")


func test_every_room_type_draws_inside_its_storey() -> void:
	var rules := shipped_rules()
	for id: String in rules.type_ids():
		var t := rules.get_type(id)
		var width := t.width_bays # widths are fixed per room type
		for height: int in _heights_for(t):
			var m := ArtMesh.new()
			var size := Vector2(width * WorldGrid.BAY_W, height * WorldGrid.FLOOR_H)
			RoomArt.draw_static(m, id, size, Paint.rng_for(width, 3))
			check(m.vertex_count() > 100 * height, "%s over %d storey(s) produced artwork (%d vertices)" % [id, height, m.vertex_count()])
			var bounds := Rect2(Vector2(-2, -2), size + Vector2(4, 4))
			var outside := 0
			for v: Vector2 in m.verts:
				if not bounds.has_point(v):
					outside += 1
			check_eq(outside, 0, "%s over %d storey(s) stays inside its span" % [id, height])


## Heights to draw a type at: rooms are one storey; transport is drawn at its minimum, a few
## typical heights and its maximum.
func _heights_for(t: RoomType) -> Array[int]:
	var out: Array[int] = []
	for h: int in [t.min_height, 3, 7, t.max_height]:
		if t.allows_height(h) and not out.has(h):
			out.append(h)
	return out


func test_artwork_is_deterministic_per_seed() -> void:
	var a := ArtMesh.new()
	var b := ArtMesh.new()
	RoomArt.draw_static(a, "office", Vector2(256, 96), Paint.rng_for(42))
	RoomArt.draw_static(b, "office", Vector2(256, 96), Paint.rng_for(42))
	check_eq(a.verts, b.verts, "same seed, same geometry")
	check_eq(a.cols, b.cols, "same seed, same colours")


func test_animated_layers_stay_inside_their_storey() -> void:
	var rules := shipped_rules()
	for id: String in rules.type_ids():
		var size := Vector2(rules.get_type(id).width_bays * WorldGrid.BAY_W, WorldGrid.FLOOR_H)
		var bounds := Rect2(Vector2(-2, -2), size + Vector2(4, 4))
		for t: float in [0.0, 1.3, 2.7, 5.1, 9.9, 33.3]:
			var m := ArtMesh.new()
			RoomArt.draw_animated(m, id, size, 1234, t)
			var outside := 0
			for v: Vector2 in m.verts:
				if not bounds.has_point(v):
					outside += 1
			check_eq(outside, 0, "%s animation at t=%.1f stays inside its storey" % [id, t])


## Records every polygon submitted by the artwork and counts ones the renderer would refuse.
## Records every polygon submitted by Paint and counts those the engine's own draw_polygon()
## would have rejected (it triangulates with Geometry2D.triangulate_polygon on raw coordinates).
class PolygonAudit extends ArtMesh:
	var bad: int = 0
	var checked: int = 0

	func add_triangles(indices: PackedInt32Array, points: PackedVector2Array, colors: PackedColorArray) -> void:
		checked += 1
		if Geometry2D.triangulate_polygon(points).is_empty():
			bad += 1
		super(indices, points, colors)

	func draw_colored_polygon(points: PackedVector2Array, color: Color, uvs: PackedVector2Array = PackedVector2Array(), tex: Texture2D = null) -> void:
		checked += 1
		if Geometry2D.triangulate_polygon(points).is_empty():
			bad += 1
		super(points, color, uvs, tex)

	func draw_polygon(points: PackedVector2Array, colors: PackedColorArray, uvs: PackedVector2Array = PackedVector2Array(), tex: Texture2D = null) -> void:
		checked += 1
		if Geometry2D.triangulate_polygon(points).is_empty():
			bad += 1
		super(points, colors, uvs, tex)


## A visible (1 px²) triangle at large world coordinates that Godot 4.7.2's triangulator
## rejects because of float32 rounding (about 65% of such shapes near 20,000 px fail), found
## deterministically.
static func _precision_sensitive_triangle() -> PackedVector2Array:
	for i in 4000:
		var o := Vector2(20000.0 + i * 0.731, 12000.0 + i * 0.377)
		var p := PackedVector2Array([o, o + Vector2(-20.0, 0.0), o + Vector2(0.0, -0.1)])
		if Geometry2D.triangulate_polygon(p).is_empty():
			return p
	return PackedVector2Array()


func test_clipping_never_emits_degenerate_polygons() -> void:
	# The headless renderer does not triangulate, so audit the geometry itself. Sweep the lobby
	# floor sheen through 2000 positions, including frames where it only grazes the room edge.
	var audit := PolygonAudit.new()
	for i in 2000:
		RoomArt.draw_animated(audit, "lobby", Vector2(192, 96), 0, i / 2000.0 / 0.12)
	check(audit.checked > 1000, "polygons were audited (%d)" % audit.checked)
	check_eq(audit.bad, 0, "no untriangulatable polygons submitted")
	var static_audit := PolygonAudit.new()
	var rules := shipped_rules()
	for id: String in rules.type_ids():
		for height: int in _heights_for(rules.get_type(id)):
			for seed_value in 50:
				RoomArt.draw_static(static_audit, id, Vector2(rules.get_type(id).width_bays * WorldGrid.BAY_W, height * 96), Paint.rng_for(seed_value))
	check_eq(static_audit.bad, 0, "static artwork submits no untriangulatable polygons")


func test_floor_sheen_fine_sweep_submits_only_triangulable_polygons() -> void:
	# Regression for the intermittent "Invalid polygon data, triangulation failed" engine error.
	# Root cause: Godot's triangulator computes winding from absolute float32 coordinates, so a
	# tiny clipped sliver away from the origin can be rejected. The lobby sheen produced such
	# slivers at its right edge for 84 of 444,000 positions, so sweep it at 0.0005 px steps.
	var audit := PolygonAudit.new()
	var size := Vector2(shipped_rules().get_type("lobby").width_bays * WorldGrid.BAY_W, 96)
	var sx := -60.0
	while sx < size.x + 60.0:
		RoomArt.floor_sheen(audit, size, sx)
		sx += 0.0005
	check(audit.checked > 400000, "sheen polygons were audited (%d)" % audit.checked)
	check_eq(audit.bad, 0, "no polygon the renderer would reject was submitted")


func test_engine_triangulator_is_precision_sensitive() -> void:
	# Characterises the engine behaviour behind the old error. If a future Godot fixes it this
	# test fails, as a reminder to re-evaluate Paint.polygon().
	var sliver := PackedVector2Array([Vector2(190.0, 88.0), Vector2(189.928, 88.0), Vector2(190.0, 87.97299)])
	check(Geometry2D.triangulate_polygon(sliver).is_empty(), "engine rejects the sliver the lobby sheen produced")
	check(not Paint.triangulate_local(sliver).is_empty(), "the same triangle triangulates relative to its first vertex")
	var visible := _precision_sensitive_triangle()
	check(not visible.is_empty(), "a visible (1 px²) triangle at large coordinates is rejected too")


func test_paint_polygon_draws_precision_sensitive_shapes() -> void:
	var visible := _precision_sensitive_triangle()
	check(Paint.local_area(visible) > Paint.MIN_VISIBLE_AREA, "test shape is large enough to be drawn")
	var audit := PolygonAudit.new()
	Paint.colored_polygon(audit, visible, Color.WHITE)
	check_eq(audit.verts.size(), 3, "it is drawn as one triangle, not dropped")
	# On a real CanvasItem: the runner fails this test if the engine logs any error.
	var node := Node2D.new()
	node.draw.connect(func() -> void: Paint.colored_polygon(node, visible, Color.WHITE))
	tree.root.add_child(node)
	node.queue_redraw()
	await wait_frames(2)
	node.queue_free()


func test_paint_polygon_skips_invisible_slivers_and_reports_self_intersection() -> void:
	var audit := PolygonAudit.new()
	Paint.colored_polygon(audit, PackedVector2Array([Vector2(190.0, 88.0), Vector2(189.928, 88.0), Vector2(190.0, 87.97299)]), Color.WHITE)
	check_eq(audit.checked, 0, "a sliver of 0.001 px² is not submitted")
	expected_engine_errors = ["self-intersecting polygon not drawn"]
	Paint.colored_polygon(audit, PackedVector2Array([Vector2(0, 0), Vector2(10, 10), Vector2(10, 0), Vector2(0, 10)]), Color.WHITE)
	check_eq(audit.checked, 0, "a bow-tie outline is not drawn")


func test_all_polygons_go_through_paint() -> void:
	# Polygons submitted any other way would be re-triangulated by the engine on raw coordinates.
	var offenders: Array[String] = []
	var dirs := ["res://src"]
	while not dirs.is_empty():
		var dir: String = dirs.pop_back()
		var d := DirAccess.open(dir)
		for sub: String in d.get_directories():
			dirs.append(dir.path_join(sub))
		for f: String in d.get_files():
			var path := dir.path_join(f)
			if not f.ends_with(".gd") or path.ends_with("/paint.gd") or path.ends_with("/art_mesh.gd"):
				continue
			var lines := FileAccess.get_file_as_string(path).split("\n")
			for i in lines.size():
				if lines[i].contains("draw_polygon(") or lines[i].contains("draw_colored_polygon(") or lines[i].contains("canvas_item_add_polygon("):
					offenders.append("%s:%d" % [path, i + 1])
	check(offenders.is_empty(), "no direct polygon submissions outside Paint: %s" % [offenders])


func test_gradient_band_matches_full_gradient() -> void:
	var full := ArtMesh.new()
	Paint.vgrad(full, Rect2(0, 0, 10, 100), Color.BLACK, Color.WHITE)
	var band := ArtMesh.new()
	Paint.vgrad_band(band, Rect2(0, 0, 10, 100), Color.BLACK, Color.WHITE, 25.0, 75.0)
	check_eq(band.verts.size(), 6, "band drawn as one quad")
	var ys: Array[float] = []
	for v: Vector2 in band.verts:
		ys.append(v.y)
	check(ys.min() == 25.0 and ys.max() == 75.0, "band clipped to 25..75")
	for i in band.verts.size():
		var expected := Color.BLACK.lerp(Color.WHITE, band.verts[i].y / 100.0)
		check(band.cols[i].is_equal_approx(expected), "colour at y=%s matches the full gradient" % band.verts[i].y)
	var empty := ArtMesh.new()
	Paint.vgrad_band(empty, Rect2(0, 0, 10, 100), Color.BLACK, Color.WHITE, 120.0, 200.0)
	check_eq(empty.verts.size(), 0, "band outside the rect draws nothing")


func test_antialiased_lines_get_feathered_edges() -> void:
	var plain := ArtMesh.new()
	plain.draw_line(Vector2(0, 0), Vector2(10, 0), Color.WHITE, 2.0)
	check_eq(plain.verts.size(), 6, "plain line is one quad")
	var aa := ArtMesh.new()
	aa.draw_line(Vector2(0, 0), Vector2(10, 0), Color.WHITE, 2.0, true)
	check_eq(aa.verts.size(), 18, "antialiased line adds two feather strips")
	var max_y := 0.0
	for i in aa.verts.size():
		if absf(aa.verts[i].y) > 1.0 + 0.001:
			check(is_zero_approx(aa.cols[i].a), "feather vertices are transparent")
		max_y = maxf(max_y, absf(aa.verts[i].y))
	check(is_equal_approx(max_y, 1.0 + ArtMesh.FEATHER), "feather extends FEATHER beyond the line edge")


func test_paint_helpers_skip_zero_area_shapes() -> void:
	var audit := PolygonAudit.new()
	Paint.vgrad(audit, Rect2(0, 10, 100, 0), Color.RED, Color.BLUE)
	Paint.hgrad(audit, Rect2(0, 10, 0, 100), Color.RED, Color.BLUE)
	Paint.glow(audit, Vector2.ZERO, Vector2(0, 5), Color.WHITE)
	Paint.light_cone(audit, Vector2.ZERO, 10, 20, 0.0, Color.WHITE)
	check_eq(audit.checked, 0, "zero-area shapes are not submitted")
	Paint.vgrad(audit, Rect2(0, 0, 10, 10), Color.RED, Color.BLUE)
	check_eq(audit.checked, 1, "normal shapes are drawn")
	check_eq(audit.bad, 0, "and are valid")
