extends TestCase

var rules: GameRules
var state: TowerState
var history: ConstructionHistory


func before_each() -> void:
	rules = shipped_rules()
	state = TowerState.new(rules)
	history = ConstructionHistory.new()


## Layout + money snapshot. The room-id counter is excluded on purpose: ids are never reused,
## so undoing a build intentionally does not roll the counter back.
func _snap() -> String:
	var d := SaveCodec.state_to_dict(state)
	d.erase("next_room_id")
	return JSON.stringify(d, "", true)


func test_undo_redo_build_is_exact() -> void:
	var empty := _snap()
	check(history.build(state, "lobby", 0, 0).is_ok(), "build")
	var after_build := _snap()
	check(history.undo(state).is_ok(), "undo")
	check_eq(_snap(), empty, "undo restores layout and money")
	check_eq(state.balance, rules.starting_balance, "full cost returned")
	check_eq(state.total_spent, 0, "spending record reversed")
	check(history.redo(state).is_ok(), "redo")
	check_eq(_snap(), after_build, "redo reproduces the build exactly")


func test_undo_redo_demolish_is_exact() -> void:
	var room := history.build(state, "cafe", 0, 0).room
	var built := _snap()
	history.demolish(state, room.id)
	var demolished := _snap()
	check(history.undo(state).is_ok(), "undo demolish")
	check_eq(_snap(), built, "room and money restored")
	check(state.get_room(room.id) != null, "same room id restored")
	check(history.redo(state).is_ok(), "redo demolish")
	check_eq(_snap(), demolished, "redo matches")


func test_long_sequence_round_trip() -> void:
	var snaps: Array[String] = [_snap()]
	history.build(state, "lobby", 0, 0)
	snaps.append(_snap())
	history.build(state, "lobby", 6, 0)
	snaps.append(_snap())
	var office := history.build(state, "office", 2, 1).room
	snaps.append(_snap())
	history.demolish(state, office.id)
	snaps.append(_snap())
	history.build(state, "apartment", 0, 1)
	snaps.append(_snap())
	for i in range(snaps.size() - 1, 0, -1):
		check_eq(_snap(), snaps[i], "state before undo %d" % i)
		check(history.undo(state).is_ok(), "undo %d" % i)
	check_eq(state.room_count(), 0, "everything undone")
	check_eq(state.balance, rules.starting_balance, "money restored")
	check(not history.can_undo(), "undo stack empty")
	check_eq(history.undo(state).code, ActionResult.Code.NOTHING_TO_UNDO, "nothing more to undo")
	for i in range(1, snaps.size()):
		check(history.redo(state).is_ok(), "redo %d" % i)
		check_eq(_snap(), snaps[i], "state after redo %d" % i)
	check_eq(history.redo(state).code, ActionResult.Code.NOTHING_TO_REDO, "nothing more to redo")
	check(state.verify_integrity().is_empty(), "integrity")


func test_new_action_clears_redo() -> void:
	history.build(state, "lobby", 0, 0)
	history.undo(state)
	check(history.can_redo(), "redo available")
	history.build(state, "cafe", 20, 0)
	check(not history.can_redo(), "redo cleared by new action")


func test_failed_actions_are_not_recorded() -> void:
	history.build(state, "office", 0, 0)
	check(not history.can_undo(), "rejected build not recorded")
	history.demolish(state, 42)
	check(not history.can_undo(), "rejected demolish not recorded")


func test_redo_build_refuses_when_unaffordable() -> void:
	var r := GameRules.new()
	r.parse_dict({"schema_version": 1, "plot": {"width_bays": 12, "floors": 3},
		"economy": {"starting_balance": 100, "demolition_refund_percent": 0},
		"rooms": [{"id": "a", "name": "A", "category": "C", "width_bays": 4, "cost": 100,
			"min_floor": 0, "max_floor": 2, "description": "d"}]})
	var s := TowerState.new(r)
	var h := ConstructionHistory.new()
	h.build(s, "a", 0, 0)
	h.undo(s)
	# Spend the money outside history so redo can no longer be afforded.
	s.build("a", 8, 0)
	var before := JSON.stringify(SaveCodec.state_to_dict(s), "", true)
	var res := h.redo(s)
	check_eq(res.code, ActionResult.Code.INSUFFICIENT_FUNDS, "redo validated against funds")
	check_eq(JSON.stringify(SaveCodec.state_to_dict(s), "", true), before, "state unchanged")
	check(h.can_redo(), "entry kept for a later attempt")


func test_history_is_bounded() -> void:
	# Full refunds so the loop can run indefinitely without running out of money.
	var r := GameRules.new()
	r.parse_dict({"schema_version": 1, "plot": {"width_bays": 12, "floors": 3},
		"economy": {"starting_balance": 100, "demolition_refund_percent": 100},
		"rooms": [{"id": "a", "name": "A", "category": "C", "width_bays": 4, "cost": 100,
			"min_floor": 0, "max_floor": 2, "description": "d"}]})
	state = TowerState.new(r)
	for i in ConstructionHistory.MAX_ENTRIES + 20:
		var built := history.build(state, "a", 0, 0)
		if not check(built.is_ok(), "build %d" % i):
			return
		history.demolish(state, built.room.id)
	check_eq(history.undo_count(), ConstructionHistory.MAX_ENTRIES, "capped")
	var undone := 0
	while history.undo(state).is_ok():
		undone += 1
	check_eq(undone, ConstructionHistory.MAX_ENTRIES, "all retained entries undo cleanly")
	check(state.verify_integrity().is_empty(), "integrity")
