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
