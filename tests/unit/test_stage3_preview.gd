## Interior depth stage 3 LOOK PREVIEW tool (tools/stage3_preview.gd): a drawing-only proposal for review, not
## used by the game. These checks keep the preview honest: the projection is parallel (no perspective, no scale
## by depth), every person in it stands at the x position the game gives that place (only the depth row is
## new), rows stay inside the room's depth with the back row clearly behind the front row, and the tool script
## itself loads. Created By Shane BlackbuRn
extends TestCase

const TOOL := "res://tools/stage3_preview.gd"
const TYPES := ["office", "cafe", "apartment", "manager_office"]


func _panel(night: bool) -> Node2D:
	var tool: GDScript = load(TOOL)
	var p: Node2D = tool.DepthPanel.new()
	p.set("night", night)
	return p


func test_the_tool_script_loads() -> void:
	var tool: GDScript = load(TOOL)
	check(tool != null and tool.can_instantiate(), "tools/stage3_preview.gd parses and loads")


func test_the_projection_is_parallel_with_no_scaling_by_depth() -> void:
	var p := _panel(false)
	for shear: float in [0.0, 0.3]:
		p.set("shear", shear)
		for z: float in [0.0, 5.0, 14.0, 24.0]:
			var a: Vector2 = p.call("P", 10.0, 0.0, z)
			var b: Vector2 = p.call("P", 40.0, 30.0, z)
			check((b - a).is_equal_approx(Vector2(30.0, -30.0)), "a 30 x 30 span draws the same size at depth %.0f (shear %.1f): got %s" % [z, shear, b - a])
	p.free()


func test_every_preview_person_keeps_the_game_x_of_their_place() -> void:
	for night: bool in [false, true]:
		var p := _panel(night)
		for t: String in TYPES:
			var w := float(p.call("_width", t))
			var depth: Array = p.call("_people", t, w, false)
			var flat: Array = p.call("_people", t, w, true)
			check(depth.size() > 0, "%s (%s) has occupants in the preview" % [t, "night" if night else "day"])
			check_eq(depth.size(), flat.size(), "%s: before and after show the same people" % t)
			for i in mini(depth.size(), flat.size()):
				check_eq(float(depth[i]["x"]), float(flat[i]["x"]), "%s person %d: same x before and after" % [t, i])
		p.free()


func test_preview_places_come_from_the_game_geometry() -> void:
	var p := _panel(false)
	var s_office := Vector2(8 * WorldGrid.BAY_W, WorldGrid.FLOOR_H)
	var office: Array = p.call("_people", "office", s_office.x, false)
	var seed_value := int(p.call("_seed", "office"))
	for i in 6:
		var sp := RoomArt.spot_place("office", s_office, seed_value, i)
		check_eq(float(office[i]["x"]), (sp[0] as Vector2).x, "office desk worker %d sits at the game's desk place" % i)
	var s_cafe := Vector2(6 * WorldGrid.BAY_W, WorldGrid.FLOOR_H)
	var seats := RoomArt.cafe_seats(s_cafe)
	var cafe: Array = p.call("_people", "cafe", s_cafe.x, false)
	var seat_ids := [0, 1, 3, 4, 6]
	for k in seat_ids.size():
		check_eq(float(cafe[k]["x"]), float(seats[seat_ids[k]][0]), "café sitter %d is on the game's seat %d" % [k, seat_ids[k]])
	var s_mgr := Vector2(6 * WorldGrid.BAY_W, WorldGrid.FLOOR_H)
	var mgr: Array = p.call("_people", "manager_office", s_mgr.x, false)
	check_eq(float(mgr[0]["x"]), float(RoomArt.manager_seat(s_mgr)[0]), "the founder sits at the game's manager seat")
	p.free()


func test_rows_stay_in_the_room_and_the_back_row_is_behind_the_front_row() -> void:
	var p := _panel(false)
	var zb := float(p.get("ZB"))
	var front := float(p.get("FRONT_Z"))
	var back := float(p.get("BACK_Z"))
	check(back - front >= 8.0, "the back row is clearly behind the front row (%.0f vs %.0f)" % [back, front])
	for night: bool in [false, true]:
		p.set("night", night)
		for t: String in TYPES:
			for person: Dictionary in p.call("_people", t, float(p.call("_width", t)), false):
				var z := float(person["z"])
				check(z >= 0.0 and z < zb, "%s: a person stands inside the room's depth (z %.1f)" % [t, z])
	var s_office := Vector2(8 * WorldGrid.BAY_W, WorldGrid.FLOOR_H)
	var span := RoomArt._office_open_span(s_office, int(p.call("_seed", "office")))
	var desks := RoomArt.office_desks(span.x, span.y)
	p.set("night", false)
	var office: Array = p.call("_people", "office", s_office.x, false)
	for i in 6:
		var expect := back if float(desks[i][1]) > 0.0 else front
		check_eq(float(office[i]["z"]), expect, "office desk %d is drawn in its game row" % i)
	p.free()


# --- Interaction corrections (James 8300173381 / 8301257492) -------------------------------------------------

## Records the hands: draw_circle calls of radius 1.5 (the Classic figure's hands).
class HandRecorder extends ArtMesh:
	var hands: Array[Vector2] = []

	func draw_circle(center: Vector2, radius: float, color: Color, filled: bool = true, width: float = -1.0, _aa: bool = false) -> void:
		if is_equal_approx(radius, 1.5):
			hands.append(center)
		super(center, radius, color, filled, width, _aa)


func test_the_hand_height_option_leaves_the_game_drawing_unchanged_by_default() -> void:
	var look := PeopleArt.look_for(41, Person.Kind.WORKER)
	var a := ArtMesh.new()
	var b := ArtMesh.new()
	PeopleArt.draw_person(a, Vector2(50, 88), -1.0, look, 0.0, false, true, 1.0, 1.0, RoomArt.OFFICE_SEAT_H, 0.7)
	PeopleArt.draw_person(b, Vector2(50, 88), -1.0, look, 0.0, false, true, 1.0, 1.0, RoomArt.OFFICE_SEAT_H, 0.7, 0.0)
	check_eq(a.verts, b.verts, "no hand lift draws exactly today's seated typist")


func test_hand_lift_raises_the_typing_hands_onto_the_desk_top() -> void:
	var look := PeopleArt.look_for(41, Person.Kind.WORKER)
	var foot := Vector2(50, 88)
	var lift := float(load(TOOL).DepthPanel.typing_hand_lift(look, RoomArt.OFFICE_SEAT_H, FurnitureAnchors.OFFICE_DESK_TOP))
	var r := HandRecorder.new()
	PeopleArt.draw_person(r, foot, -1.0, look, 0.0, false, true, 1.0, 1.0, RoomArt.OFFICE_SEAT_H, 0.0, lift)
	check(r.hands.size() == 1, "one near hand drawn (%d)" % r.hands.size())
	if r.hands.size() == 1:
		var above := foot.y - r.hands[0].y
		check(above >= FurnitureAnchors.OFFICE_DESK_TOP - 0.5 and above <= FurnitureAnchors.OFFICE_DESK_TOP + 3.0,
				"the typing hand rests on the desk top (%.1f px above the floor, desk top %.1f)" % [above, FurnitureAnchors.OFFICE_DESK_TOP])
		check(r.hands[0].x < foot.x - 6.0, "the hand reaches forward, towards the facing side")


func test_monitor_and_keyboard_follow_each_sitters_facing() -> void:
	var panel: GDScript = load(TOOL).DepthPanel
	for f: float in [-1.0, 1.0]:
		var chair_x := 100.0
		var props: Dictionary = panel.desk_props(chair_x, f)
		var mon: float = props["monitor_x"]
		var kb: float = props["keyboard_x"]
		check(signf(mon - chair_x) == f and signf(kb - chair_x) == f, "facing %+.0f: monitor and keyboard are in front of the sitter" % f)
		check(absf(kb - chair_x) < absf(mon - chair_x), "facing %+.0f: the keyboard is between the sitter and the monitor" % f)
		check(absf(kb - (chair_x + f * 9.0)) <= 2.0, "facing %+.0f: the keyboard is under the typing hands" % f)
		var n: Vector2 = props["screen_normal"]
		check(signf(n.x) == -f, "facing %+.0f: the screen faces back towards the sitter" % f)
		check(n.y < 0.0, "facing %+.0f: the screen is turned part way to the viewer, so it reads" % f)
	# The game's office desks: each worker's monitor stays on their own desk top.
	var s := Vector2(8 * WorldGrid.BAY_W, WorldGrid.FLOOR_H)
	var span := RoomArt._office_open_span(s, 4242)
	for d: Array in RoomArt.office_desks(span.x, span.y):
		var dx: float = d[0]
		var props2: Dictionary = panel.desk_props(dx + 9.0, -1.0)
		var m: float = props2["monitor_x"]
		check(m - 3.5 >= dx - 15.0 and m + 3.5 <= dx + 15.0, "desk at %.0f: its monitor stands on its own top" % dx)


func test_sleepers_rest_their_heads_on_the_pillows() -> void:
	var p := _panel(true)
	var pillows: Array = p.call("bed_pillows")
	var people: Array = p.call("_people", "apartment", float(p.call("_width", "apartment")), false)
	var in_bed := 0
	for person: Dictionary in people:
		# The bedroom is past the kitchen partition (8 bays); the sofa's seat top equals the bed's, so go by room.
		if person["pose"] != "lie" or float(person["x"]) < 8.0 * WorldGrid.BAY_W:
			continue
		in_bed += 1
		var on := false
		for pl: Rect2 in pillows: # x along the room, y = depth z
			on = on or pl.has_point(Vector2(float(person["x"]), float(person["z"])))
		check(on, "a sleeper's head (x %.0f, z %.1f) is on a pillow" % [float(person["x"]), float(person["z"])])
	check_eq(in_bed, 2, "two sleepers in the bed")
	p.free()
