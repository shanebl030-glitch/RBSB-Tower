extends TestCase

var rules: GameRules
var state: TowerState


func before_each() -> void:
	rules = shipped_rules()
	state = TowerState.new(rules)


func _snapshot() -> String:
	return JSON.stringify(SaveCodec.state_to_dict(state), "", true)


func _expect_rejected(type_id: String, bay: int, floor_index: int, code: ActionResult.Code, label: String) -> void:
	var before := _snapshot()
	var before_revision := state.revision
	var check_result := state.check_build(type_id, bay, floor_index)
	var result := state.build(type_id, bay, floor_index)
	check_eq(check_result.code, code, "%s: check code" % label)
	check_eq(result.code, code, "%s: build code" % label)
	check_eq(result.money_delta, 0, "%s: no money delta" % label)
	check_eq(_snapshot(), before, "%s: state unchanged" % label)
	check_eq(state.revision, before_revision, "%s: revision unchanged" % label)
	check(not result.message.is_empty(), "%s: has explanatory message" % label)


func test_new_state_uses_starting_balance() -> void:
	check_eq(state.balance, rules.starting_balance, "starting balance")
	check_eq(state.room_count(), 0, "no rooms")
	check(state.verify_integrity().is_empty(), "integrity")


func test_build_lobby_spends_cost() -> void:
	var result := state.build("lobby", 0, 0)
	check(result.is_ok(), "lobby built: %s" % result.message)
	check_eq(state.balance, rules.starting_balance - 25000, "balance reduced")
	check_eq(state.total_spent, 25000, "spending recorded")
	check_eq(result.money_delta, -25000, "delta reported")
	check_eq(state.room_count(), 1, "one room")
	check(state.is_occupied(5, 0) and not state.is_occupied(6, 0), "footprint is 6 bays")
	check(state.verify_integrity().is_empty(), "integrity")


func test_rejects_unknown_type() -> void:
	_expect_rejected("castle", 0, 0, ActionResult.Code.UNKNOWN_TYPE, "unknown type")


func test_rejects_out_of_bounds() -> void:
	_expect_rejected("lobby", -1, 0, ActionResult.Code.OUT_OF_BOUNDS, "negative bay")
	_expect_rejected("lobby", rules.plot_width - 5, 0, ActionResult.Code.OUT_OF_BOUNDS, "past right edge")
	_expect_rejected("cafe", 0, -rules.basement_floors - 1, ActionResult.Code.OUT_OF_BOUNDS, "below deepest basement")
	_expect_rejected("cafe", 0, rules.floor_count, ActionResult.Code.OUT_OF_BOUNDS, "above top floor")


func test_rejects_disallowed_floor() -> void:
	_expect_rejected("office", 0, 0, ActionResult.Code.FLOOR_NOT_ALLOWED, "office on ground")
	_expect_rejected("apartment", 0, 0, ActionResult.Code.FLOOR_NOT_ALLOWED, "apartment on ground")
	state.build("lobby", 0, 0)
	_expect_rejected("lobby", 0, 1, ActionResult.Code.FLOOR_NOT_ALLOWED, "lobby upstairs")


func test_rejects_overlap() -> void:
	state.build("lobby", 10, 0)
	_expect_rejected("lobby", 10, 0, ActionResult.Code.OVERLAP, "exact overlap")
	_expect_rejected("cafe", 15, 0, ActionResult.Code.OVERLAP, "partial overlap right")
	_expect_rejected("cafe", 5, 0, ActionResult.Code.OVERLAP, "partial overlap left")
	check(state.build("cafe", 16, 0).is_ok(), "adjacent placement allowed")
	check(state.build("cafe", 4, 0).is_ok(), "adjacent on the left allowed")


func test_rejects_unsupported() -> void:
	_expect_rejected("office", 0, 1, ActionResult.Code.UNSUPPORTED, "office on nothing")
	state.build("lobby", 0, 0)
	_expect_rejected("office", 0, 1, ActionResult.Code.UNSUPPORTED, "office overhanging 6-bay lobby")
	_expect_rejected("cafe", 0, 2, ActionResult.Code.UNSUPPORTED, "floating two floors up")
	state.build("lobby", 6, 0)
	check(state.build("office", 2, 1).is_ok(), "office spanning two lobbies is supported")
	_expect_rejected("cafe", 9, 1, ActionResult.Code.OVERLAP, "overlap checked before support")
	_expect_rejected("cafe", 10, 1, ActionResult.Code.UNSUPPORTED, "cafe hanging past the lobbies")


func test_rejects_insufficient_funds_and_never_goes_negative() -> void:
	# Fill the ground with lobbies, then spend until money runs out.
	var bay := 0
	while bay + 6 <= rules.plot_width:
		check(state.build("lobby", bay, 0).is_ok(), "lobby at %d" % bay)
		bay += 6
	var floor_index := 1
	var built := 0
	while true:
		var placed := false
		for b in range(0, rules.plot_width - 11, 12):
			if state.check_build("apartment", b, floor_index).is_ok():
				state.build("apartment", b, floor_index)
				built += 1
				placed = true
		if not placed:
			break
		floor_index += 1
	check(built > 0, "some apartments built")
	check(state.balance >= 0, "balance never negative")
	check(state.balance < rules.get_type("apartment").cost, "ran out of money for apartments")
	# Find a supported free spot and confirm the funds rule triggers there.
	var spot := Vector2i(-1, -1)
	for f in range(1, rules.floor_count):
		for b in range(0, rules.plot_width - 11):
			if state._check_geometry("apartment", b, f).is_ok():
				spot = Vector2i(b, f)
				break
		if spot.x >= 0:
			break
	check(spot.x >= 0, "found a geometrically valid spot")
	_expect_rejected("apartment", spot.x, spot.y, ActionResult.Code.INSUFFICIENT_FUNDS, "insufficient funds")
	check(state.verify_integrity().is_empty(), "integrity after spending spree")


func test_exact_balance_is_allowed() -> void:
	var r := GameRules.new()
	r.parse_dict({"schema_version": 1, "plot": {"width_bays": 12, "floors": 3},
		"economy": {"starting_balance": 100, "demolition_refund_percent": 50},
		"rooms": [{"id": "a", "name": "A", "category": "C", "width_bays": 4, "cost": 100,
			"min_floor": 0, "max_floor": 2, "description": "d"}]})
	var s := TowerState.new(r)
	check(s.build("a", 0, 0).is_ok(), "can spend exactly the whole balance")
	check_eq(s.balance, 0, "balance reaches zero")
	check_eq(s.build("a", 4, 0).code, ActionResult.Code.INSUFFICIENT_FUNDS, "then cannot build more")


func test_demolish_refunds_and_frees_space() -> void:
	var built := state.build("cafe", 3, 0)
	var balance_after_build := state.balance
	var result := state.demolish(built.room.id)
	check(result.is_ok(), "demolished")
	check_eq(result.money_delta, 27500, "refund is 50% of 55,000")
	check_eq(state.balance, balance_after_build + 27500, "balance includes refund")
	check_eq(state.total_refunded, 27500, "refund recorded")
	check_eq(state.room_count(), 0, "room removed")
	check(not state.is_occupied(3, 0), "space freed")
	check(state.build("lobby", 3, 0).is_ok(), "space reusable")


func test_demolish_refuses_supporting_room() -> void:
	var lobby := state.build("lobby", 0, 0).room
	state.build("lobby", 6, 0)
	var office := state.build("office", 0, 1).room
	var before := _snapshot()
	var result := state.demolish(lobby.id)
	check_eq(result.code, ActionResult.Code.SUPPORTS_ROOMS_ABOVE, "refused: supports office")
	check_eq(_snapshot(), before, "state unchanged")
	check(state.demolish(office.id).is_ok(), "top room can go")
	check(state.demolish(lobby.id).is_ok(), "then the lobby can go")
	check(state.verify_integrity().is_empty(), "no floating structures")


func test_demolish_missing_room() -> void:
	check_eq(state.demolish(999).code, ActionResult.Code.NOT_FOUND, "missing id")


func test_room_ids_are_unique_and_monotonic() -> void:
	var a := state.build("lobby", 0, 0).room
	state.demolish(a.id)
	var b := state.build("lobby", 0, 0).room
	check(b.id > a.id, "ids never reused")


func test_signals_fire_on_success_only() -> void:
	var events: Array[String] = []
	state.room_added.connect(func(_r: RoomInstance) -> void: events.append("added"))
	state.room_removed.connect(func(_r: RoomInstance) -> void: events.append("removed"))
	state.build("office", 0, 0) # rejected
	var lobby := state.build("lobby", 0, 0).room
	state.demolish(lobby.id)
	check_eq(events, ["added", "removed"] as Array[String], "signal sequence")


# --- 0.2.0: basements -------------------------------------------------------------------------

func test_basement_needs_built_space_above() -> void:
	_expect_rejected("cafe", 0, -1, ActionResult.Code.UNSUPPORTED, "basement under open ground")
	check(state.build("lobby", 0, 0).is_ok(), "lobby")
	_expect_rejected("cafe", 3, -1, ActionResult.Code.UNSUPPORTED, "basement half under the lobby")
	check(state.build("cafe", 0, -1).is_ok(), "B1 café under the lobby")
	_expect_rejected("cafe", 0, -3, ActionResult.Code.UNSUPPORTED, "B3 with no B2 above")
	check(state.build("cafe", 0, -2).is_ok(), "B2 under B1")
	check(state.build("cafe", 0, -3).is_ok(), "B3 under B2")
	check_eq(state.lowest_floor(), -3, "lowest floor")
	_expect_rejected("office", 0, -1, ActionResult.Code.FLOOR_NOT_ALLOWED, "offices are above ground only")
	_expect_rejected("lobby", 0, -1, ActionResult.Code.FLOOR_NOT_ALLOWED, "lobby is ground only")
	check(state.verify_integrity().is_empty(), "integrity")


func test_cannot_remove_space_a_basement_hangs_from() -> void:
	var lobby := state.build("lobby", 0, 0).room
	var b1 := state.build("cafe", 0, -1).room
	var b2 := state.build("cafe", 0, -2).room
	var before := _snapshot()
	check_eq(state.check_demolish(lobby.id).code, ActionResult.Code.SUPPORTS_ROOMS_ABOVE, "lobby holds B1")
	check_eq(state.demolish(b1.id).code, ActionResult.Code.SUPPORTS_ROOMS_ABOVE, "B1 holds B2")
	check_eq(_snapshot(), before, "nothing changed")
	check(state.demolish(b2.id).is_ok(), "deepest basement can go")
	check(state.demolish(b1.id).is_ok(), "then B1")
	check(state.demolish(lobby.id).is_ok(), "then the lobby")
	check(state.verify_integrity().is_empty(), "integrity")


func test_support_floor_direction() -> void:
	check_eq(TowerState.support_floor(1), 0, "floor 1 rests on G")
	check_eq(TowerState.support_floor(5), 4, "floor 5 rests on 4")
	check_eq(TowerState.support_floor(-1), 0, "B1 hangs from G")
	check_eq(TowerState.support_floor(-3), -2, "B3 hangs from B2")


func test_floor_labels() -> void:
	check_eq(Floors.label(0), "G", "ground")
	check_eq(Floors.label(3), "3", "upper")
	check_eq(Floors.label(-2), "B2", "basement")


# --- 0.2.0: operating ledger ------------------------------------------------------------------

func test_settle_books_income_and_expenses() -> void:
	state.build("lobby", 0, 0)
	var before := state.balance
	var rev := state.revision
	check_eq(state.settle(5000, 1200), 0, "fully paid")
	check_eq(state.balance, before + 3800, "net applied")
	check_eq(state.total_income, 5000, "income total")
	check_eq(state.total_expenses, 1200, "expense total")
	check(state.revision > rev, "revision bumped")
	check(state.ledger_balanced(), "ledger balanced")
	check(state.verify_integrity().is_empty(), "integrity")


func test_settle_never_goes_negative() -> void:
	rules.starting_balance = 1000
	state = TowerState.new(rules)
	var unpaid := state.settle(200, 5000)
	check_eq(state.balance, 0, "balance floors at zero")
	check_eq(unpaid, 3800, "unpaid remainder reported")
	check_eq(state.total_expenses, 1200, "only what was paid is booked")
	check(state.ledger_balanced(), "ledger balanced")


func test_settle_rejects_negative_and_overflowing_amounts() -> void:
	var before := _snapshot()
	var rev := state.revision
	check_eq(state.settle(-500, -500), 0, "negatives ignored")
	check_eq(_snapshot(), before, "no change from negatives")
	check_eq(state.revision, rev, "no revision bump for a no-op")
	state.settle(GameRules.MAX_MONEY, 0)
	check(state.balance <= GameRules.MAX_MONEY, "balance capped")
	check(state.total_income <= GameRules.MAX_MONEY, "income total capped")
	check(state.ledger_balanced(), "ledger balanced at the cap")
	check(SaveCodec.decode(SaveCodec.encode(state), rules).ok, "capped state still saves and loads")


func test_integrity_detects_ledger_drift() -> void:
	state.settle(100, 0)
	state.total_income += 1
	check(not state.verify_integrity().is_empty(), "drift detected")


# --- 0.2.0: clock -----------------------------------------------------------------------------

func test_clock_starts_and_rolls_over() -> void:
	var c := SimClock.new()
	check_eq(c.label(), "Day 1 · 07:00", "start label")
	c.seconds = SimClock.SECONDS_PER_DAY - 1
	check(c.tick(), "midnight starts a new day")
	check_eq(c.day(), 2, "day 2")
	check(not c.tick(), "next second is the same day")
	check_eq(c.label(), "Day 2 · 00:00", "label after midnight")


## Runs `frames` equal frames totalling `seconds` real seconds; returns [ticks, carry].
func _run_frames(frames: int, seconds: float, speed: SimClock.Speed, carry: float = 0.0) -> Array:
	var total := 0
	for i in frames:
		var step: Array = SimClock.ticks_for(seconds / frames, speed, carry)
		check(not bool(step[2]), "no capping in a normal schedule")
		total += int(step[0])
		carry = step[1]
		check(carry >= 0.0 and carry < SimClock.TICK_SECONDS, "carry stays in [0, 1)")
	return [total, carry]


func test_ticks_for_equal_schedules_are_exact() -> void:
	# Exactly 30 ticks for one real second at 1x, whatever the frame partition (James's probe:
	# 7 and 144 equal frames used to give 29 with the carry stuck just below 1.0).
	for frames: int in [1, 3, 7, 30, 60, 75, 120, 144, 165, 240, 600, 1000]:
		var res := _run_frames(frames, 1.0, SimClock.Speed.NORMAL)
		check_eq(int(res[0]), 30, "%d equal frames -> 30 ticks" % frames)
		check(float(res[1]) < 1e-5, "%d frames leave no carry" % frames)
	# 3x and 10x, and longer schedules.
	check_eq(int(_run_frames(144, 1.0, SimClock.Speed.FAST)[0]), 90, "3x at 144 fps")
	check_eq(int(_run_frames(7, 1.0, SimClock.Speed.FASTEST)[0]), 300, "10x in 7 frames")
	check_eq(int(_run_frames(60 * 60, 60.0, SimClock.Speed.NORMAL)[0]), 1800, "a real minute at 60 fps")
	# Fractions carry across frames instead of being lost: 1/60 s at 1x is half a tick.
	var half: Array = SimClock.ticks_for(1.0 / 60.0, SimClock.Speed.NORMAL, 0.0)
	check_eq(int(half[0]), 0, "half a tick runs nothing yet")
	check(absf(float(half[1]) - 0.5) < 1e-9, "half a tick is carried")


func test_ticks_for_pause_keeps_carry_and_rejects_bad_input() -> void:
	var half: Array = SimClock.ticks_for(1.0 / 60.0, SimClock.Speed.NORMAL, 0.0)
	var paused: Array = SimClock.ticks_for(10.0, SimClock.Speed.PAUSED, half[1])
	check_eq(int(paused[0]), 0, "paused runs no ticks")
	check_eq(float(paused[1]), float(half[1]), "pause keeps the carry unchanged")
	var resumed: Array = SimClock.ticks_for(1.0 / 60.0, SimClock.Speed.NORMAL, paused[1])
	check_eq(int(resumed[0]), 1, "resuming completes the carried tick")
	var neg: Array = SimClock.ticks_for(-1.0, SimClock.Speed.FASTEST, 0.0)
	check_eq(int(neg[0]), 0, "negative delta runs no ticks")
	var bad: Array = SimClock.ticks_for(0.0, SimClock.Speed.NORMAL, 5.0)
	check(int(bad[0]) <= 1 and float(bad[1]) < 1.0, "an out-of-range carry is clamped")


func test_resume_without_carry_matches_whole_ticks() -> void:
	# The carry is pacing only and is not saved. A resumed run that starts from carry 0 reaches
	# every whole-tick total that an uninterrupted run reaches over the same real time, at most
	# one frame later.
	var straight := _run_frames(144, 2.0, SimClock.Speed.NORMAL)
	var first := _run_frames(72, 1.0, SimClock.Speed.NORMAL)
	var second := _run_frames(72, 1.0, SimClock.Speed.NORMAL, 0.0)
	check_eq(int(first[0]) + int(second[0]), int(straight[0]), "split run equals straight run on whole seconds")


## Intentional slowdown: a stalled frame does not queue thousands of ticks.
func test_ticks_for_caps_long_frames() -> void:
	var step: Array = SimClock.ticks_for(60.0, SimClock.Speed.FASTEST, 0.0)
	check_eq(int(step[0]), SimClock.MAX_TICKS_PER_FRAME, "capped")
	check(bool(step[2]), "cap reported")
	check_eq(float(step[1]), 0.0, "backlog dropped, not carried (no spiral)")


# --- storage limits (James's S1 probe) --------------------------------------------------------

func _rich_state() -> Array:
	var lobby := state.build("lobby", 0, 0).room
	state.settle(GameRules.MAX_MONEY, 0)
	check_eq(state.balance, GameRules.MAX_MONEY, "balance at the storage limit")
	return [lobby]


func test_demolition_that_would_pass_storage_limit_is_refused() -> void:
	var lobby: RoomInstance = _rich_state()[0]
	var before := _snapshot()
	var rev := state.revision
	var check_r := state.check_demolish(lobby.id)
	var r := state.demolish(lobby.id)
	check_eq(check_r.code, ActionResult.Code.ACCOUNT_LIMIT, "preview refuses")
	check_eq(r.code, ActionResult.Code.ACCOUNT_LIMIT, "demolish refuses")
	check(r.message.contains("largest amount"), "explained")
	check_eq(_snapshot(), before, "nothing changed")
	check_eq(state.revision, rev, "revision unchanged")
	check(SaveCodec.decode(SaveCodec.encode(state), rules).ok, "still saveable")


func test_undo_that_would_pass_storage_limit_is_refused() -> void:
	var history := ConstructionHistory.new()
	check(history.build(state, "lobby", 0, 0).is_ok(), "build through history")
	state.settle(GameRules.MAX_MONEY, 0)
	var before := _snapshot()
	var r := history.undo(state)
	check(not r.is_ok(), "undo refused: %s" % r.message)
	check_eq(_snapshot(), before, "nothing changed")
	check(SaveCodec.decode(SaveCodec.encode(state), rules).ok, "still saveable")


func test_every_money_action_keeps_the_game_saveable_near_the_limit() -> void:
	# Starting capital at the limit is a valid rules file; walk every money action and check
	# that each either succeeds and stays saveable, or is refused without changing anything.
	rules.starting_balance = GameRules.MAX_MONEY
	state = TowerState.new(rules)
	var history := ConstructionHistory.new()
	var actions: Array[Callable] = [
		func() -> ActionResult: return history.build(state, "lobby", 0, 0),
		func() -> ActionResult: return history.undo(state),
		func() -> ActionResult: return history.redo(state),
		func() -> ActionResult: return history.build(state, "cafe", 6, 0),
		func() -> ActionResult: return history.demolish(state, state.room_at(6, 0).id) if state.room_at(6, 0) else ActionResult.failure(ActionResult.Code.NOT_FOUND, "-"),
		func() -> ActionResult: return history.undo(state),
		func() -> ActionResult: return history.undo(state),
		func() -> ActionResult: state.settle(GameRules.MAX_MONEY, 5); return ActionResult.success(""),
		func() -> ActionResult: return history.redo(state),
	]
	for i in actions.size():
		var before := _snapshot()
		var r: ActionResult = actions[i].call()
		if not r.is_ok():
			check_eq(_snapshot(), before, "action %d refused without change" % i)
		check(state.verify_integrity().is_empty(), "action %d keeps integrity: %s" % [i, ", ".join(state.verify_integrity())])
		check(SaveCodec.decode(SaveCodec.encode(state), rules).ok, "action %d keeps the game saveable" % i)
