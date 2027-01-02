## Interior depth stage 3, private dev-build integration (James 8302881646, plan 8303018733): the shared depth
## geometry the game now draws its 2.5D interiors with. These checks keep it honest:
## - the projection is the one reviewed in the preview (tools/stage3_preview.gd), parallel, A and B;
## - every seated or lying place has a depth row, and the row puts the person in the right slice of the room;
## - the room art draws a seat exactly where each sitter sits, in every layout the game makes (classic,
##   re-laid round a shaft, compact), mirrored bench pairs included, with desk things on the sitter's side;
## - furniture lands in the slice that gives the right occlusion (a desk edge in front of the back-row worker,
##   behind the front row; the table edge in front of the knees; the executive desk's panel over his legs);
## - the layers stay inside the room and never draw over a shaft crossing it;
## - the café counter customers sit on their stools with their feet on the footrest (the refinement asked for);
## - the Interiors setting round-trips, with Classic the default outside the private build.
## Drawing only: nothing here touches the simulation. Created By Shane BlackbuRn
extends TestCase

const PREVIEW := "res://tools/stage3_preview.gd"
const H := WorldGrid.FLOOR_H
const BAY := WorldGrid.BAY_W


static func _size(type_id: String) -> Vector2:
	match type_id:
		"office":
			return Vector2(8 * BAY, H)
		"apartment":
			return Vector2(12 * BAY, H)
	return Vector2(6 * BAY, H)


## Every layout the game can give each type: [label, type, size, seed, RoomLayout or null].
func _configs() -> Array:
	var out: Array = []
	for seed_value: int in [4242, 17]: # both sides for the office meeting room (the seed picks it)
		out.append(["office classic %d" % seed_value, "office", _size("office"), seed_value, null])
	var relaid_office := RoomLayout.build("office", _size("office"), [Vector2(96, 128)] as Array[Vector2], 112.0)
	check(relaid_office != null and not relaid_office.compact, "fixture: a re-laid office")
	out.append(["office re-laid", "office", _size("office"), 4242, relaid_office])
	var compact_office := RoomLayout.build("office", _size("office"), [Vector2(64, 200)] as Array[Vector2], 132.0)
	check(compact_office != null and compact_office.compact, "fixture: a compact office (bench pairs)")
	out.append(["office compact", "office", _size("office"), 4242, compact_office])
	out.append(["cafe classic", "cafe", _size("cafe"), 6161, null])
	var relaid_cafe := RoomLayout.build("cafe", _size("cafe"), [Vector2(64, 96)] as Array[Vector2], 80.0)
	check(relaid_cafe != null and not relaid_cafe.compact and relaid_cafe.tables < RoomSpots.CAFE_SEATS / 2, "fixture: a re-laid café with stools")
	out.append(["cafe re-laid", "cafe", _size("cafe"), 6161, relaid_cafe])
	out.append(["apartment classic", "apartment", _size("apartment"), 5151, null])
	var relaid_flat := RoomLayout.build("apartment", _size("apartment"), [Vector2(128, 160)] as Array[Vector2], 144.0)
	check(relaid_flat != null and not relaid_flat.compact, "fixture: a re-laid flat")
	out.append(["apartment re-laid", "apartment", _size("apartment"), 5151, relaid_flat])
	var studio := RoomLayout.build("apartment", _size("apartment"), [Vector2(64, 320)] as Array[Vector2], 192.0)
	check(studio != null and studio.compact, "fixture: a compact studio")
	out.append(["apartment compact", "apartment", _size("apartment"), 5151, studio])
	out.append(["manager_office", "manager_office", _size("manager_office"), 7171, null])
	return out


## Every place someone sits or lies in a room: [act, spot, place (RoomActivity.place contract)].
static func _rest_places(type_id: String, s: Vector2, seed_value: int, lay: RoomLayout) -> Array:
	var out: Array = []
	match type_id:
		"office":
			for spot in 6:
				out.append([-1, spot, RoomActivity.place(RoomActivity.DESK, spot, type_id, s, seed_value, lay)])
		"cafe":
			for spot in RoomSpots.CAFE_SEATS + 4:
				out.append([-1, spot, RoomActivity.place(-1, spot, type_id, s, seed_value, lay)])
		"apartment":
			for act: int in [RoomActivity.TV, RoomActivity.SLEEP, RoomActivity.BEDROOM, RoomActivity.KITCHEN]:
				for spot in 3:
					out.append([act, spot, RoomActivity.place(act, spot, type_id, s, seed_value, lay)])
		"manager_office":
			var seat: Array = RoomArt.manager_seat(s)
			out.append([-1, 0, [Vector2(seat[0], RoomArt.FLOOR_Y), seat[1], RoomArt.OFFICE_SEAT_H, 1.0, RoomActivity.POSE_SIT,
					Vector2.ZERO, 0.0, false]])
	return out


# --- projection and styles --------------------------------------------------------------------------------

func test_the_projection_is_the_one_reviewed_in_the_preview() -> void:
	var tool: GDScript = load(PREVIEW)
	var p: Node2D = tool.DepthPanel.new()
	for style: String in [InteriorDepth.STYLE_A, InteriorDepth.STYLE_B]:
		var shear := InteriorDepth.shear(style)
		p.set("shear", shear)
		for pt: Vector3 in [Vector3(0, 0, 0), Vector3(40, 12, 5), Vector3(200, 30, 14), Vector3(7.5, 70, 24)]:
			var want: Vector2 = p.call("P", pt.x, pt.y, pt.z)
			check(InteriorDepth.project(pt.x, pt.y, pt.z, shear).is_equal_approx(want), "%s %s projects as in the preview (%s)" % [style, pt, want])
	p.free()
	check_eq(InteriorDepth.shear(InteriorDepth.STYLE_A), 0.0, "A: tops only, no side faces (no shear)")
	check_eq(InteriorDepth.shear(InteriorDepth.STYLE_B), 0.3, "B: side faces (the reviewed shear)")


func test_styles_classic_is_the_rollback() -> void:
	check(not InteriorDepth.is_depth(InteriorDepth.STYLE_CLASSIC), "Classic draws today's interiors")
	check(InteriorDepth.is_depth(InteriorDepth.STYLE_A) and InteriorDepth.is_depth(InteriorDepth.STYLE_B), "A and B are depth styles")
	check(not InteriorDepth.is_depth("nonsense"), "an unknown style is Classic")
	check_eq(InteriorDepth.STYLES.size(), 3, "three choices")
	check_eq(InteriorDepth.STYLES[0], InteriorDepth.STYLE_CLASSIC, "Classic first")


# --- rows and slices ---------------------------------------------------------------------------------------

func test_every_place_has_the_depth_row_of_its_furniture() -> void:
	var s := _size("office")
	for spot in 6:
		var pl := RoomActivity.place(RoomActivity.DESK, spot, "office", s, 4242, null)
		check_eq(InteriorDepth.place_z("office", RoomActivity.DESK, spot, pl, null, s), InteriorDepth.BACK_Z if spot >= 3 else InteriorDepth.FRONT_Z,
				"office desk %d: %s row" % [spot, "back" if spot >= 3 else "front"])
	var visit := RoomActivity.place(RoomActivity.VISIT, 0, "office", s, 4242, null)
	check_eq(InteriorDepth.place_z("office", RoomActivity.VISIT, 0, visit, null, s), InteriorDepth.WALK_Z, "a standing visitor stays on the walk line")
	var cs := _size("cafe")
	var tables := maxi(1, int((cs.x * 0.5) / 44.0))
	for spot in RoomSpots.CAFE_SEATS + 2:
		var pl := RoomActivity.place(-1, spot, "cafe", cs, 6161, null)
		var want := InteriorDepth.FRONT_Z if spot < 2 * tables else (InteriorDepth.STOOL_Z if spot < RoomSpots.CAFE_SEATS else InteriorDepth.WALK_Z)
		check_eq(InteriorDepth.place_z("cafe", -1, spot, pl, null, cs), want, "café place %d" % spot)
	var fs := _size("apartment")
	var want_flat := {RoomActivity.TV: [InteriorDepth.SOFA_Z, InteriorDepth.SOFA_Z, InteriorDepth.SOFA_Z],
			RoomActivity.SLEEP: [InteriorDepth.BED_FRONT_Z, InteriorDepth.BED_BACK_Z, InteriorDepth.SOFA_Z],
			RoomActivity.KITCHEN: [InteriorDepth.WALK_Z, InteriorDepth.WALK_Z, InteriorDepth.WALK_Z]}
	for act: int in want_flat:
		for spot in 2 if act == RoomActivity.TV else 3:
			var pl := RoomActivity.place(act, spot, "apartment", fs, 5151, null)
			check_eq(InteriorDepth.place_z("apartment", act, spot, pl, null, fs), float(want_flat[act][spot]), "flat act %d place %d" % [act, spot])
	var edge := RoomActivity.place(RoomActivity.BEDROOM, 1, "apartment", fs, 5151, null)
	check_eq(int(edge[4]), RoomActivity.POSE_SIT, "fixture: bedroom place 1 sits on the bed's edge")
	check_eq(InteriorDepth.place_z("apartment", RoomActivity.BEDROOM, 1, edge, null, fs), InteriorDepth.BED_SIT_Z, "sitting on the bed's front edge")
	var ms := _size("manager_office")
	var seat: Array = RoomArt.manager_seat(ms)
	var mp := [Vector2(seat[0], RoomArt.FLOOR_Y), seat[1], RoomArt.OFFICE_SEAT_H, 1.0, RoomActivity.POSE_SIT, Vector2.ZERO, 0.0, false]
	check_eq(InteriorDepth.place_z("manager_office", -1, 0, mp, null, ms), InteriorDepth.MANAGER_Z, "Shano behind his desk")


func test_slices_keep_each_room_row_apart() -> void:
	check_eq(InteriorDepth.slice_of("office", InteriorDepth.BACK_Z), InteriorDepth.SLICE_BACK, "office back row")
	check_eq(InteriorDepth.slice_of("office", InteriorDepth.FRONT_Z), InteriorDepth.SLICE_FRONT, "office front row")
	check_eq(InteriorDepth.slice_of("office", InteriorDepth.WALK_Z), InteriorDepth.SLICE_WALK, "walkers and standers frontmost")
	check_eq(InteriorDepth.slice_of("cafe", InteriorDepth.STOOL_Z), InteriorDepth.SLICE_BACK, "counter stools behind the tables")
	check_eq(InteriorDepth.slice_of("cafe", InteriorDepth.FRONT_Z), InteriorDepth.SLICE_FRONT, "table seats")
	check_eq(InteriorDepth.slice_of("apartment", InteriorDepth.BED_BACK_Z), InteriorDepth.SLICE_BACK, "the partner behind")
	check_eq(InteriorDepth.slice_of("apartment", InteriorDepth.SOFA_Z), InteriorDepth.SLICE_BACK, "the sofa")
	check_eq(InteriorDepth.slice_of("apartment", InteriorDepth.BED_FRONT_Z), InteriorDepth.SLICE_FRONT, "the front sleeper")
	check_eq(InteriorDepth.slice_of("apartment", InteriorDepth.BED_SIT_Z), InteriorDepth.SLICE_FRONT, "the bed's edge")
	check_eq(InteriorDepth.slice_of("manager_office", InteriorDepth.MANAGER_Z), InteriorDepth.SLICE_BACK, "Shano (his desk panel is drawn over him)")


func test_furniture_lands_in_the_slice_that_gives_the_right_occlusion() -> void:
	# Named pieces the art records while drawing: [type, piece name, the layer it must be in].
	var office := DepthRoomArt.trace("office", _size("office"), 4242, null, InteriorDepth.SHEAR_B)
	_expect_layer(office, "desk back", InteriorDepth.LAYER_BACK, "a back-row desk and chair: behind its worker")
	_expect_layer(office, "desk edge back", InteriorDepth.LAYER_MID, "a back-row desk edge: over its worker's legs, under the front row")
	_expect_layer(office, "desk front", InteriorDepth.LAYER_MID, "a front-row desk and chair: behind its worker, over the back row")
	_expect_layer(office, "desk edge front", InteriorDepth.LAYER_FRONT, "a front-row desk edge: over its worker's legs")
	var cafe := DepthRoomArt.trace("cafe", _size("cafe"), 6161, null, InteriorDepth.SHEAR_B)
	_expect_layer(cafe, "counter", InteriorDepth.LAYER_BACK, "the counter: behind the stool customers")
	_expect_layer(cafe, "stool", InteriorDepth.LAYER_BACK, "a stool: under its customer")
	_expect_layer(cafe, "table top", InteriorDepth.LAYER_MID, "a table top: under the hands resting on it")
	_expect_layer(cafe, "table edge", InteriorDepth.LAYER_FRONT, "a table's front edge: over the knees")
	var flat := DepthRoomArt.trace("apartment", _size("apartment"), 5151, null, InteriorDepth.SHEAR_B)
	_expect_layer(flat, "bed", InteriorDepth.LAYER_BACK, "the bed: under both sleepers")
	_expect_layer(flat, "sofa", InteriorDepth.LAYER_BACK, "the sofa: under its sitters")
	_expect_layer(flat, "duvet front", InteriorDepth.LAYER_MID, "the made duvet's front half: over the partner, under the front sleeper")
	var mo := DepthRoomArt.trace("manager_office", _size("manager_office"), 7171, null, InteriorDepth.SHEAR_B)
	_expect_layer(mo, "manager chair", InteriorDepth.LAYER_BACK, "his chair and desk top: behind him")
	_expect_layer(mo, "manager panel", InteriorDepth.LAYER_MID, "his desk's front panel and name plate: over his legs")


func _expect_layer(tr: Array, piece: String, layer: int, what: String) -> void:
	var seen := 0
	for e: Array in tr:
		if e[0] == piece:
			seen += 1
			check_eq(int(e[2]), layer, "%s (z %.1f)" % [what, float(e[1])])
	check(seen > 0, "drawn: %s" % piece)


# --- seats where the sitters sit ---------------------------------------------------------------------------

func test_every_seat_is_drawn_where_its_sitter_sits_in_every_layout() -> void:
	for c: Array in _configs():
		var label: String = c[0]
		var type_id: String = c[1]
		var s: Vector2 = c[2]
		var lay: RoomLayout = c[4]
		var anchors := DepthRoomArt.seat_anchors(type_id, s, int(c[3]), lay)
		var sitters := 0
		for e: Array in _rest_places(type_id, s, int(c[3]), lay):
			var pl: Array = e[2]
			if int(pl[4]) != RoomActivity.POSE_SIT:
				continue
			sitters += 1
			var z := InteriorDepth.place_z(type_id, int(e[0]), int(e[1]), pl, lay, s)
			var x := (pl[0] as Vector2).x
			var hit: Dictionary = {}
			for a: Dictionary in anchors:
				if absf(float(a["x"]) - x) < 0.01 and absf(float(a["z"]) - z) < 0.01:
					hit = a
					break
			check(not hit.is_empty(), "%s: act %d place %d (x %.1f, z %.1f) has its seat drawn there" % [label, e[0], e[1], x, z])
			if hit.is_empty():
				continue
			var seat_h := float(pl[2])
			var top := float(hit["seat_top"])
			check(top >= seat_h - 0.01 and top <= seat_h + FurnitureAnchors.SOFT_SINK + 0.01, "%s place %d: hips (%.1f) on the seat top (%.1f)" % [label, e[1], seat_h, top])
			if float(hit["facing"]) != 0.0:
				check_eq(float(hit["facing"]), float(pl[1]), "%s place %d: the seat faces the way its sitter does" % [label, e[1]])
		check(sitters > 0 or label == "cafe compact", "%s has sitters to check" % label)


func test_desk_things_are_on_each_sitters_side_mirrored_pairs_included() -> void:
	for c: Array in _configs():
		if c[1] != "office" and c[1] != "manager_office":
			continue
		var anchors := DepthRoomArt.seat_anchors(c[1], c[2], int(c[3]), c[4])
		var prev: Dictionary = {}
		for a: Dictionary in anchors:
			var f := float(a["facing"])
			var kx := float(a["keyboard_x"]) - float(a["x"])
			var mx := float(a["monitor_x"]) - float(a["x"])
			check(kx * f > 0.0 and mx * f > kx * f, "%s seat x %.1f: keyboard then monitor ahead of the sitter (facing %+.0f)" % [c[0], a["x"], f])
			if c[0] == "office compact":
				# A crowded bench (RoomLayout's honest compact layout): the keyboard as far ahead as the pair's
				# shared space allows, never further than the typing hands reach.
				check(kx * f <= 9.0 + 0.001, "%s: the keyboard no further than the typing hands (%.1f)" % [c[0], kx * f])
			else:
				check(is_equal_approx(kx, 9.0 * f), "%s: the keyboard under the typing hands (9 px ahead)" % c[0])
			# Bench pairs face each other: their screens stand between them, back to back at most, never crossed.
			if not prev.is_empty() and float(prev["facing"]) > 0.0 and f < 0.0 and is_equal_approx(float(prev["z"]), float(a["z"])):
				check(float(prev["monitor_x"]) <= float(a["monitor_x"]) + 0.001, "%s: the facing pair's monitors do not cross (%.1f <= %.1f)" % [c[0], prev["monitor_x"], a["monitor_x"]])
			prev = a
		if c[0] == "office compact":
			var faces := {}
			for a: Dictionary in anchors:
				faces[float(a["facing"])] = true
			check(faces.has(1.0) and faces.has(-1.0), "the compact bench has sitters facing both ways (mirrored)")


func test_bed_sleepers_lie_on_their_pillows_under_their_half_of_the_duvet() -> void:
	for c: Array in _configs():
		if c[1] != "apartment":
			continue
		var s: Vector2 = c[2]
		var lay: RoomLayout = c[4]
		for spot in 3:
			var pl := RoomActivity.place(RoomActivity.SLEEP, spot, "apartment", s, int(c[3]), lay)
			var d := DepthRoomArt.duvet(s, lay, spot)
			var bed := spot < 2 and (lay == null or not lay.compact)
			check_eq(d.is_empty(), not bed, "%s sleeper %d: a shared-bed duvet only in a bed" % [c[0], spot])
			if d.is_empty():
				continue
			var head := (pl[5] as Vector2).x
			var pillow: Vector2 = d["pillow"]
			check(head >= pillow.x - 0.01 and head <= pillow.y + 0.01, "%s sleeper %d: head x %.1f on the pillow %s" % [c[0], spot, head, pillow])
			var lane: Vector2 = d["lane"]
			var z := InteriorDepth.place_z("apartment", RoomActivity.SLEEP, spot, pl, lay, s)
			check(z > lane.x and z < lane.y, "%s sleeper %d: lies inside their half of the bed (z %.2f in %s)" % [c[0], spot, z, lane])
			check(float(d["x1"]) > head, "%s sleeper %d: the duvet runs to the bed's foot" % [c[0], spot])


# --- the layers ---------------------------------------------------------------------------------------------

func test_layers_draw_inside_the_room_and_never_over_a_crossing_shaft() -> void:
	var light := RoomLighting.LightState.new()
	light.lit = true
	light.screens = 63
	for c: Array in _configs():
		var s: Vector2 = c[2]
		var lay: RoomLayout = c[4]
		for shear: float in [0.0, InteriorDepth.SHEAR_B]:
			var layers := DepthRoomArt.build(c[1], s, int(c[3]), lay, light, shear)
			check_eq(layers.size(), 3, "%s: back, middle and front layers" % c[0])
			check((layers[0] as ArtMesh).vertex_count() > 300, "%s shear %.1f: the back layer has the room" % [c[0], shear])
			if c[1] == "office" or c[1] == "cafe":
				check((layers[1] as ArtMesh).vertex_count() > 0, "%s: the middle layer has furniture" % c[0])
			# Every layer stays in the room. The back layer is drawn below the shafts band (the shaft covers it, as
			# it covers today's re-laid art); the middle and front layers are drawn above it, so they keep off it.
			var cover: Array[Vector2] = lay.cover if lay != null else ([] as Array[Vector2])
			var outside := 0
			var over := 0
			for k in 3:
				for v: Vector2 in (layers[k] as ArtMesh).verts:
					if v.x < -0.05 or v.x > s.x + 0.05 or v.y < -0.05 or v.y > s.y + 0.05:
						outside += 1
					if k == InteriorDepth.LAYER_BACK:
						continue
					for cv: Vector2 in cover:
						if v.x > cv.x + 0.05 and v.x < cv.y - 0.05:
							over += 1
			check_eq(outside, 0, "%s shear %.1f: no vertex outside the room" % [c[0], shear])
			check_eq(over, 0, "%s shear %.1f: nothing in the middle or front layer over a shaft" % [c[0], shear])


func test_classic_and_depth_a_have_no_side_faces_but_b_does() -> void:
	var a := DepthRoomArt.trace("office", _size("office"), 4242, null, 0.0)
	var b := DepthRoomArt.trace("office", _size("office"), 4242, null, InteriorDepth.SHEAR_B)
	var sides_a := 0
	var sides_b := 0
	for e: Array in a:
		sides_a += 1 if e[0] == "side face" else 0
	for e: Array in b:
		sides_b += 1 if e[0] == "side face" else 0
	check_eq(sides_a, 0, "A draws tops only")
	check(sides_b > 20, "B draws side faces (%d)" % sides_b)


func test_windows_are_on_the_back_wall_inside_the_room() -> void:
	for c: Array in _configs():
		var s: Vector2 = c[2]
		for shear: float in [0.0, InteriorDepth.SHEAR_B]:
			var ws := DepthRoomArt.windows(c[1], s, int(c[3]), c[4], shear)
			if c[0] == "apartment compact":
				check(ws.is_empty(), "the compact studio has no window (as today)")
				continue
			check(not ws.is_empty(), "%s has back-wall windows" % c[0])
			for w: Rect2 in ws:
				check(Rect2(0, RoomArt.CEIL, s.x, RoomArt.FLOOR_Y - RoomArt.CEIL).encloses(w), "%s: window %s inside the room's wall" % [c[0], w])
				var back_floor := InteriorDepth.project(0, 0, InteriorDepth.ZB, shear).y
				check(w.end.y < back_floor - 10.0, "%s: the window is above the back wall's floor line" % c[0])


func test_light_state_reaches_the_screens() -> void:
	var off := RoomLighting.LightState.new()
	var on := RoomLighting.LightState.new()
	on.lit = true
	on.screens = 63
	var dark := DepthRoomArt.build("office", _size("office"), 4242, null, off, InteriorDepth.SHEAR_B)
	var lit := DepthRoomArt.build("office", _size("office"), 4242, null, on, InteriorDepth.SHEAR_B)
	var lit_screen := DepthRoomArt.SCREEN_ON
	var n_dark := 0
	var n_lit := 0
	for k in 3:
		n_dark += (dark[k] as ArtMesh).cols.count(lit_screen)
		n_lit += (lit[k] as ArtMesh).cols.count(lit_screen)
	check_eq(n_dark, 0, "screens dark when nobody works")
	check(n_lit >= 6 * 3, "six lit screens when all six work (%d vertices)" % n_lit)
	check_eq(DepthRoomArt.light_key(off), DepthRoomArt.light_key(RoomLighting.LightState.new()), "the same light, the same key")
	check(DepthRoomArt.light_key(off) != DepthRoomArt.light_key(on), "a change of light rebuilds the layers")


# --- people ---------------------------------------------------------------------------------------------------

func test_typing_hands_rest_on_the_desk_top() -> void:
	for id in 30:
		var look := PeopleArt.look_for(id, Person.Kind.WORKER)
		var lift := InteriorDepth.typing_hand_lift(look, RoomArt.OFFICE_SEAT_H, FurnitureAnchors.OFFICE_DESK_TOP)
		var hip := minf(RoomArt.OFFICE_SEAT_H, look.height * 0.47)
		check(is_equal_approx(hip + 0.4 + lift, FurnitureAnchors.OFFICE_DESK_TOP + 1.0), "person %d: hands 1 px over the desk top" % id)


func test_stool_customers_sit_on_the_seat_with_feet_on_the_footrest() -> void:
	for id in 12:
		var look := PeopleArt.look_for(id, Person.Kind.VISITOR)
		var rec := ArtMesh.new()
		var foot := Vector2(50, 80)
		PeopleArt.draw_back_sitter(rec, foot, look, RoomArt.STOOL_SEAT_H, FurnitureAnchors.COUNTER_TOP, 1.0)
		var shoes := _ys(rec, look.shoes)
		check(shoes.y > -INF, "person %d: shoes drawn" % id)
		if shoes.y == -INF:
			continue
		check(is_equal_approx(shoes.y, foot.y - FurnitureAnchors.STOOL_FOOTREST), "person %d: soles on the footrest (%.2f)" % [id, shoes.y])
		var seat := _ys(rec, look.bottom)
		check(is_equal_approx(seat.y, foot.y - RoomArt.STOOL_SEAT_H + 1.5), "person %d: the seat of the trousers rests on the stool top" % id)
		# The calves part: the stool's post shows between them.
		var calf := look.bottom.darkened(0.12)
		var left := -INF
		var right := INF
		var n := 0
		for i in rec.verts.size():
			if rec.cols[i] != calf:
				continue
			n += 1
			if rec.verts[i].x < foot.x:
				left = maxf(left, rec.verts[i].x)
			else:
				right = minf(right, rec.verts[i].x)
		check(n >= 8 and left > -INF and right < INF, "person %d: both calves drawn" % id)
		check(right - left >= 2.0 * FurnitureAnchors.STOOL_POST_HALF, "person %d: the post shows between the calves (%.2f px)" % [id, right - left])


## The [min y, max y] of the vertices drawn in colour `col` ((INF, -INF) when none).
static func _ys(rec: ArtMesh, col: Color) -> Vector2:
	var lo := INF
	var hi := -INF
	for i in rec.verts.size():
		if rec.cols[i] == col:
			lo = minf(lo, rec.verts[i].y)
			hi = maxf(hi, rec.verts[i].y)
	return Vector2(lo, hi)


# --- the setting ---------------------------------------------------------------------------------------------

func test_the_interiors_setting_round_trips_and_defaults_to_classic() -> void:
	var path := TestCase.scratch("interior_settings.cfg")
	DirAccess.remove_absolute(path)
	var st := SettingsStore.new()
	st.path = path
	st.load_settings()
	check_eq(st.interior_style, InteriorDepth.STYLE_CLASSIC, "no file: Classic")
	st.default_interior_style = InteriorDepth.STYLE_B
	st.load_settings()
	check_eq(st.interior_style, InteriorDepth.STYLE_B, "no choice yet: the build's default")
	st.choose_interior_style(InteriorDepth.STYLE_A)
	check_eq(st.save_settings(), OK, "saved")
	var again := SettingsStore.new()
	again.path = path
	again.default_interior_style = InteriorDepth.STYLE_B
	again.load_settings()
	check_eq(again.interior_style, InteriorDepth.STYLE_A, "the player's pick is kept over the default")
	again.choose_interior_style("sideways")
	check_eq(again.interior_style, InteriorDepth.STYLE_A, "an unknown style is refused")
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "interior_style", "sideways")
	cfg.set_value("graphics", "interior_style_chosen", true)
	cfg.save(path)
	var bad := SettingsStore.new()
	bad.path = path
	bad.load_settings()
	check_eq(bad.interior_style, InteriorDepth.STYLE_CLASSIC, "a bad stored value falls back to the default")
	check_eq(GameController.default_interior_style(false, true), InteriorDepth.STYLE_B, "the private dev build starts on B")
	check_eq(GameController.default_interior_style(false, false), InteriorDepth.STYLE_CLASSIC, "any other build starts Classic")
	check_eq(GameController.default_interior_style(true, true), InteriorDepth.STYLE_CLASSIC, "editor and test runs start Classic")
	DirAccess.remove_absolute(path)


## Each flat keeps its own Classic colours in 2.5D: the same wall and sofa palette, chosen from its seed as
## RoomArt does (the owner's towers keep their variety of flats).
func test_each_flat_keeps_its_classic_palette() -> void:
	var seen := {}
	for sd in range(1, 40):
		var idx := RoomArt.apartment_palette_index(sd)
		seen[idx] = true
		var pal: Array = RoomArt.APARTMENT_PALETTES[idx]
		var layers := DepthRoomArt.build("apartment", Vector2(12 * WorldGrid.BAY_W, WorldGrid.FLOOR_H), sd, null, null, 0.3)
		var found := false
		for k in 3:
			for c: Color in (layers[k] as ArtMesh).cols:
				if c.is_equal_approx(pal[2]):
					found = true
					break
		check(found, "seed %d: the flat's sofa is its Classic colour %s" % [sd, pal[2].to_html()])
		if sd > 6:
			break
	check(seen.size() >= 2, "the seeds tried cover more than one palette (%d)" % seen.size())
