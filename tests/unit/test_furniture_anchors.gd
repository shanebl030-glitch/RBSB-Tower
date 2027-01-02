## Interior depth stage 2 (docs/INTERIOR-DEPTH-STAGED-PROPOSAL.md): furniture contact anchors. Every seat, bed
## and desk has explicit anchors (FurnitureAnchors), taken from the same geometry the furniture is drawn with,
## and every place a person sits or lies at lands on one: hips on the seat surface (never floating, sinking no
## more than a cushion), feet on the floor line, a sleeper's head at the pillow end with the covers resting on
## the mattress, a desk sitter's knees under the desk top. Classic rooms, re-laid rooms (shafts through them)
## and compact layouts. Drawing only. Created By Shane BlackbuRn
extends TestCase

const S_OFFICE := Vector2(8 * WorldGrid.BAY_W, WorldGrid.FLOOR_H)
const S_CAFE := Vector2(6 * WorldGrid.BAY_W, WorldGrid.FLOOR_H)
const S_FLAT := Vector2(12 * WorldGrid.BAY_W, WorldGrid.FLOOR_H)
const S_MANAGER := Vector2(6 * WorldGrid.BAY_W, WorldGrid.FLOOR_H)
const SEEDS := [11, 2024, 90210, -7, 314159]


## Every furnished variant of a type: the classic drawing (several seeds) and the layouts with one or two lift
## shafts (3 bays) at every bay position that leaves a layout.
func _variants(type_id: String, s: Vector2) -> Array:
	var out: Array = []
	for seed_value: int in SEEDS:
		out.append([null, seed_value])
	var lift := 3.0 * WorldGrid.BAY_W
	var bays := int(s.x / WorldGrid.BAY_W)
	for b in range(0, bays - 2):
		var one: Array[Vector2] = [Vector2(b * WorldGrid.BAY_W, b * WorldGrid.BAY_W + lift)]
		var l := RoomLayout.build(type_id, s, one, -1.0)
		if l != null:
			out.append([l, 7 + b])
		for b2 in range(b + 4, bays - 2):
			var two: Array[Vector2] = [one[0], Vector2(b2 * WorldGrid.BAY_W, b2 * WorldGrid.BAY_W + lift)]
			var l2 := RoomLayout.build(type_id, s, two, -1.0)
			if l2 != null:
				out.append([l2, 13 + b * 31 + b2])
	return out


func _name(type_id: String, v: Array) -> String:
	var l: RoomLayout = v[0]
	if l == null:
		return "%s classic (seed %d)" % [type_id, v[1]]
	return "%s re-laid %s%s" % [type_id, str(l.cover), " compact" if l.compact else ""]


func test_the_variants_cover_classic_relaid_and_compact_rooms() -> void:
	# (A café's compact layout is a standing ledge with no seats, and a 6-bay café never needs it here.)
	for t: Array in [["office", S_OFFICE], ["cafe", S_CAFE], ["apartment", S_FLAT]]:
		var relaid := 0
		var compact := 0
		for v: Array in _variants(t[0], t[1]):
			if v[0] != null:
				relaid += 1
				if (v[0] as RoomLayout).compact:
					compact += 1
		check(relaid >= 4, "%s: re-laid variants (%d)" % [t[0], relaid])
		if t[0] != "cafe":
			check(compact >= 1, "%s: at least one compact layout (%d)" % [t[0], compact])


func test_every_seat_in_an_office_lands_on_its_chair_with_knees_under_the_desk() -> void:
	for v: Array in _variants("office", S_OFFICE):
		var anchors := FurnitureAnchors.for_room("office", S_OFFICE, v[1], v[0])
		for spot in 6:
			var pl := RoomActivity.place(RoomActivity.DESK, spot, "office", S_OFFICE, v[1], v[0])
			var why := FurnitureAnchors.check_sit(anchors, pl[0], pl[1], pl[2])
			check(why.is_empty(), "%s desk %d sits on its chair: %s" % [_name("office", v), spot, why])
			var knees := FurnitureAnchors.check_desk(anchors, pl[0], pl[1], pl[2])
			check(knees.is_empty(), "%s desk %d: knees under the desk: %s" % [_name("office", v), spot, knees])


func test_every_cafe_seat_lands_on_a_chair_or_stool() -> void:
	for v: Array in _variants("cafe", S_CAFE):
		var anchors := FurnitureAnchors.for_room("cafe", S_CAFE, v[1], v[0])
		var l: RoomLayout = v[0]
		for spot in RoomSpots.CAFE_SEATS:
			var pl := RoomActivity.place(-1, spot, "cafe", S_CAFE, v[1], l)
			if float(pl[2]) <= 0.0:
				check(l != null and l.compact, "%s seat %d: only the compact ledge has standing places" % [_name("cafe", v), spot])
				continue
			var why := FurnitureAnchors.check_sit(anchors, pl[0], pl[1], pl[2])
			check(why.is_empty(), "%s seat %d: %s" % [_name("cafe", v), spot, why])


func test_every_seated_and_lying_place_in_a_flat_lands_on_its_sofa_or_bed() -> void:
	for v: Array in _variants("apartment", S_FLAT):
		var anchors := FurnitureAnchors.for_room("apartment", S_FLAT, v[1], v[0])
		for act: int in [RoomActivity.TV, RoomActivity.BEDROOM, RoomActivity.SLEEP, RoomActivity.LOUNGE, RoomActivity.KITCHEN]:
			for spot in 3:
				var pl := RoomActivity.place(act, spot, "apartment", S_FLAT, v[1], v[0])
				var what := "%s %s place %d" % [_name("apartment", v), RoomActivity.NAMES[act], spot]
				match int(pl[4]):
					RoomActivity.POSE_SIT:
						var why := FurnitureAnchors.check_sit(anchors, pl[0], pl[1], pl[2])
						check(why.is_empty(), "%s sits on the furniture: %s" % [what, why])
					RoomActivity.POSE_LIE:
						var why := FurnitureAnchors.check_lie(anchors, pl[5], pl[6])
						check(why.is_empty(), "%s lies on the bed or sofa: %s" % [what, why])
					_:
						check(is_equal_approx((pl[0] as Vector2).y, RoomArt.FLOOR_Y), "%s stands on the floor line" % what)
		# The plain spots (residents not on an activity) too.
		for spot in 3:
			var sp := RoomArt.spot_place("apartment", S_FLAT, v[1], spot, v[0])
			if float(sp[2]) > 0.0:
				var why := FurnitureAnchors.check_sit(anchors, sp[0], sp[1], sp[2])
				check(why.is_empty(), "%s spot %d: %s" % [_name("apartment", v), spot, why])


func test_the_founder_sits_on_his_own_chair() -> void:
	var anchors := FurnitureAnchors.for_room("manager_office", S_MANAGER, 5, null)
	var seat := RoomArt.manager_seat(S_MANAGER)
	var why := FurnitureAnchors.check_sit(anchors, Vector2(seat[0], RoomArt.FLOOR_Y), seat[1], RoomArt.OFFICE_SEAT_H)
	check(why.is_empty(), "the founder's chair: %s" % why)
	var knees := FurnitureAnchors.check_desk(anchors, Vector2(seat[0], RoomArt.FLOOR_Y), seat[1], RoomArt.OFFICE_SEAT_H)
	check(knees.is_empty(), "his knees under his desk: %s" % knees)


## The anchors are the drawn furniture, not a second copy of the places: each anchor's surface is an edge of
## geometry the room art really draws there (its static drawing, recorded).
func test_every_anchor_is_a_surface_the_room_art_really_draws() -> void:
	var cases: Array = []
	for t: Array in [["office", S_OFFICE], ["cafe", S_CAFE], ["apartment", S_FLAT]]:
		for v: Array in _variants(t[0], t[1]):
			cases.append([t[0], t[1], v])
	cases.append(["manager_office", S_MANAGER, [null, 5]])
	var checked := 0
	for c: Array in cases:
		var v: Array = c[2]
		var rec := ArtMesh.new()
		RoomArt.draw_static(rec, c[0], c[1], Paint.rng_for(v[1]), 0, null, v[0])
		for a: FurnitureAnchors.Anchor in FurnitureAnchors.for_room(c[0], c[1], v[1], v[0]):
			checked += 1
			check(_drawn_edge(rec, a), "%s: the %s's surface at y %.1f over x %.1f-%.1f is drawn" % [
					_name(c[0], v), a.piece, a.top, a.x0, a.x1])
	check(checked > 200, "anchors checked against the art (%d)" % checked)


## Whether the recorded art has a horizontal top edge at the anchor's surface height within its span.
func _drawn_edge(rec: ArtMesh, a: FurnitureAnchors.Anchor) -> bool:
	var v := rec.verts
	var mid := (a.x0 + a.x1) * 0.5
	for i in range(0, v.size() - 2, 3):
		var lo := minf(v[i].y, minf(v[i + 1].y, v[i + 2].y))
		if absf(lo - a.top) > 0.51:
			continue
		var x0 := minf(v[i].x, minf(v[i + 1].x, v[i + 2].x))
		var x1 := maxf(v[i].x, maxf(v[i + 1].x, v[i + 2].x))
		if x0 <= mid + 0.5 and x1 >= mid - 0.5:
			return true
	return false


## The checks themselves can fail: floating, sinking, the wrong way round, off the seat, feet off the floor.
func test_the_checks_catch_each_kind_of_bad_contact() -> void:
	var a := FurnitureAnchors.Anchor.new()
	a.kind = FurnitureAnchors.SEAT
	a.piece = "test chair"
	a.x0 = 100.0
	a.x1 = 112.0
	a.top = RoomArt.FLOOR_Y - 13.0
	a.foot_y = RoomArt.FLOOR_Y
	a.facing = -1.0
	var anchors: Array[FurnitureAnchors.Anchor] = [a]
	var feet := Vector2(106, RoomArt.FLOOR_Y)
	check(FurnitureAnchors.check_sit(anchors, feet, -1.0, 12.0).is_empty(), "on the seat, 1 px into it: fine")
	check(FurnitureAnchors.check_sit(anchors, feet, -1.0, 15.0).contains("float"), "2 px above it: floating")
	check(FurnitureAnchors.check_sit(anchors, feet, -1.0, 8.0).contains("sink"), "5 px into a hard seat: sinking")
	check(FurnitureAnchors.check_sit(anchors, feet, 1.0, 12.0).contains("facing"), "the wrong way round")
	check(FurnitureAnchors.check_sit(anchors, Vector2(130, RoomArt.FLOOR_Y), -1.0, 12.0).contains("no seat"), "beside the chair")
	check(FurnitureAnchors.check_sit(anchors, Vector2(106, RoomArt.FLOOR_Y - 4), -1.0, 8.0).contains("floor"), "feet off the floor")
