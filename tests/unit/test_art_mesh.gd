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
		for width: int in [rules.get_type(id).width_bays]: # widths are fixed per room type
			var m := ArtMesh.new()
			var size := Vector2(width * WorldGrid.BAY_W, WorldGrid.FLOOR_H)
			RoomArt.draw_static(m, id, size, Paint.rng_for(width, 3))
			check(m.vertex_count() > 100, "%s at %d bays produced artwork (%d vertices)" % [id, width, m.vertex_count()])
			var bounds := Rect2(Vector2(-2, -2), size + Vector2(4, 4))
			var outside := 0
			for v: Vector2 in m.verts:
				if not bounds.has_point(v):
					outside += 1
			check_eq(outside, 0, "%s at %d bays stays inside its storey" % [id, width])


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
