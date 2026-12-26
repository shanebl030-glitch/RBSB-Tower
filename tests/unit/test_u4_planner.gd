## U4b preview and inspector facts (docs/RETROFIT-PROPOSAL.md §4.3, §7): which rooms a shaft
## passes through (they stay open), the tallest legal span from a chosen start, and the nearest
## columns either side where the dragged span fits. Read-only queries on the tower.
## Created By Shane BlackbuRn
extends TestCase

var rules: GameRules
var state: TowerState


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	state = TowerState.new(rules)
	# Lobbies 0-35; offices on floors 1-4 at 0, 8, 16, 24; a lift at 0 (bays 0-2) floors G-4.
	for b in range(0, 36, 6):
		check(state.build("lobby", b, 0).is_ok(), "lobby %d" % b)
	for f in range(1, 5):
		for b in [0, 8, 16, 24]:
			check(state.build("office", b, f).is_ok(), "office %d/%d" % [b, f])
	check(state.build("lift", 0, 0, 5).is_ok(), "edge lift")


func test_rooms_passed_through_are_listed_by_floor_and_lobbies_left_out() -> void:
	var rooms := LiftPlanner.crossed_rooms(state, 10, 0, 3, 5)
	check_eq(rooms.size(), 4, "the offices at bays 8-15 on floors 1-4")
	for i in rooms.size():
		check_eq(rooms[i].floor_index, i + 1, "by floor")
		check_eq(rooms[i].type_id, "office", "offices only (the lobby is not counted)")
	check_eq(LiftPlanner.passes_text(state, rooms), "Passes through: Office Suite ×4 (floors 1–4). They stay open.", "summary")
	check_eq(LiftPlanner.passes_text(state, [] as Array[RoomInstance]), "", "nothing passed: no line")
	# Spanning two offices on one floor counts both.
	check_eq(LiftPlanner.crossed_rooms(state, 14, 1, 3, 1).size(), 2, "bays 14-16 cross two offices on floor 1")


func test_the_shafts_crossing_a_room() -> void:
	check(state.build("lift", 10, 0, 5).is_ok(), "a lift through the middle offices")
	var office := state.base_at(8, 2)
	var shafts := LiftPlanner.shafts_crossing(state, office)
	check_eq(shafts.size(), 1, "one shaft")
	check_eq(shafts[0].bay, 10, "the new lift")
	check(LiftPlanner.shafts_crossing(state, state.base_at(24, 2)).is_empty(), "the far office: none")


func test_reach_is_the_tallest_legal_span_from_the_start() -> void:
	# Stairs from floor 5 at bays 12-13 (on the offices) stop a shaft at bays 11-13 at floor 4.
	check(state.build("stairs", 12, 5, 2).is_ok(), "stairs floors 5-6")
	var reach := LiftPlanner.reach(state, 11, 1)
	check_eq(reach.y, 4, "from floor 1 the shaft can rise to floor 4, below the stairs")
	check(reach.x <= 1 and reach.x >= rules.lowest_floor(), "and reaches down at least to its start")
	check(state.check_build("lift", 11, reach.x, reach.y - reach.x + 1).is_ok(), "the reach itself is legal")
	check(not state.check_build("lift", 11, reach.x, reach.y - reach.x + 2).is_ok(), "one more floor is not")
	check(LiftPlanner.reach(state, 20, 1).y > 4, "a free column reaches past the offices")
	check_eq(LiftPlanner.reach(state, 12, 5), Vector2i(-1, -1), "a start on the stairs reaches nothing")


func test_nearest_columns_either_side_where_the_span_fits() -> void:
	# A span G-4 at bay 2 is too close to the edge lift (bays 0-2 overlap). The nearest legal
	# left bays: none on the left; on the right, bay 6 (3 clear bays: 3, 4, 5).
	var near := LiftPlanner.nearest_columns(state, 2, 0, 5)
	check_eq(near, Vector2i(-1, 6), "nearest fitting columns")
	check(state.check_build("lift", 6, 0, 5).is_ok(), "bay 6 really fits")
	check(not state.check_build("lift", 5, 0, 5).is_ok(), "bay 5 does not")
	check_eq(LiftPlanner.columns_text(near, 0, 5), "Nearest columns that fit G–4: bay 6", "text")
	check_eq(LiftPlanner.columns_text(Vector2i(22, 28), 0, 5), "Nearest columns that fit G–4: bays 22 and 28", "both sides")
	check_eq(LiftPlanner.columns_text(Vector2i(-1, -1), 0, 5), "No column on this plot fits G–4", "none")
