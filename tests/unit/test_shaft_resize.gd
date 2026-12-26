## U2: planning a lift-shaft resize from a dragged end handle (largest legal span, exact price,
## first conflict and its reason), and resizing a shaft during a live lift transfer: the car,
## its riders, queues and ids are kept, undo/redo are exact, and a save reloads and replays
## identically to the uninterrupted game (P2 method).
## Created By Shane BlackbuRn
extends TestCase

const PER_FLOOR := 12000
const TOP := ShaftResizePlan.End.TOP
const BOTTOM := ShaftResizePlan.End.BOTTOM

var rules: GameRules
var state: TowerState
var history: ConstructionHistory


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	state = TowerState.new(rules)
	history = ConstructionHistory.new()


func _b(type_id: String, bay: int, floor_index: int, height: int = 0) -> RoomInstance:
	var r := state.build(type_id, bay, floor_index, height)
	check(r.is_ok(), "build %s at %d/%d: %s" % [type_id, bay, floor_index, r.message])
	return r.room


## Ground lobbies, a lift at bays 12-14 over floors G-3, offices on both sides up to floor 3
## (bays 4-11 and 15-22).
func _small_tower() -> RoomInstance:
	for b in [0, 6, 15, 21]:
		_b("lobby", b, 0)
	var lift := _b("lift", 12, 0, 4)
	for f in range(1, 4):
		_b("office", 4, f)
		_b("office", 15, f)
	return lift


func _state_json() -> String:
	return JSON.stringify(SaveCodec.state_to_dict(state))


# --- the plan ---------------------------------------------------------------------------------

func test_free_extension_commits_the_whole_drag_at_the_exact_price() -> void:
	var lift := _small_tower()
	var plan := ShaftResizePlan.make(state, lift.id, TOP, 6)
	check(plan.changed, "the plan changes the shaft")
	check_eq([plan.bottom, plan.height], [0, 7], "spans G-6")
	check_eq(plan.money_delta, -3 * PER_FLOOR, "three floors at the per-floor price")
	check_eq(plan.added_floors(), [4, 5, 6], "added floors listed")
	check_eq(plan.blocked_floor, ShaftResizePlan.NO_FLOOR, "nothing in the way")
	check_eq(plan.reason, "", "no reason")
	check_eq(plan.money_delta, state.check_resize(lift.id, 0, 7).money_delta, "same price as the resize itself")


func test_running_out_of_money_stops_at_the_last_affordable_floor() -> void:
	var lift := _small_tower()
	state.balance = 2 * PER_FLOOR + 1
	var plan := ShaftResizePlan.make(state, lift.id, TOP, 8)
	check_eq([plan.bottom, plan.height], [0, 6], "two affordable floors (G-5)")
	check_eq(plan.money_delta, -2 * PER_FLOOR, "price of the committed part only")
	check_eq(plan.blocked_floor, 6, "floor 6 is the first that cannot be added")
	check(plan.reason.begins_with("Not enough money"), "reason says why: %s" % plan.reason)
	check(plan.partial(), "the plan is partial")


func test_a_unit_in_the_way_is_named_with_its_floor_and_blocks_at_once() -> void:
	var lift := _small_tower()
	# Stairs resting on the shaft top (an office no longer blocks a shaft since U4).
	var blocker := _b("stairs", 12, 4) # bays 12-13 on floors 4-5
	var plan := ShaftResizePlan.make(state, lift.id, TOP, 9)
	check(not plan.changed, "nothing can be added")
	check_eq(plan.blocked_floor, 4, "blocked at floor 4")
	check_eq(plan.reason, "Stairs on floor 4 is in the way.", "reason names the unit and floor")
	check_eq(plan.blocker_id, blocker.id, "the blocking unit is identified for highlighting")


func test_the_top_of_the_plot_stops_an_extension() -> void:
	var lift := _small_tower()
	var top := rules.floor_count - 1
	var plan := ShaftResizePlan.make(state, lift.id, TOP, top + 6)
	check_eq(plan.bottom + plan.height - 1, mini(top, rules.get_type("lift").max_floor), "reaches the highest allowed floor")
	check_eq(plan.blocked_floor, plan.bottom + plan.height, "blocked just above it")
	check(plan.reason != "", "reason given: %s" % plan.reason)
	check_eq(plan.requested_floor, top + 6, "the requested floor is kept for display")


func test_shortening_refunds_and_stops_at_the_minimum_height() -> void:
	var lift := _small_tower()
	var plan := ShaftResizePlan.make(state, lift.id, TOP, 1)
	check_eq([plan.bottom, plan.height], [0, 2], "shortened to G-1")
	check_eq(plan.money_delta, rules.shorten_refund_for("lift", 2), "exact refund for two floors")
	check_eq(plan.removed_floors(), [2, 3], "removed floors listed")
	var past := ShaftResizePlan.make(state, lift.id, TOP, -3)
	check_eq([past.bottom, past.height], [0, 2], "dragging past the bottom keeps the minimum height")
	check_eq(past.blocked_floor, 1, "floor 1 cannot be removed")
	check(past.reason.contains("2"), "reason gives the minimum: %s" % past.reason)


func test_a_floor_holding_a_room_up_cannot_be_removed() -> void:
	var lift := _small_tower()
	_b("office", 8, 4)
	var plan := ShaftResizePlan.make(state, lift.id, TOP, 1)
	check(not plan.changed, "nothing removed")
	check_eq(plan.blocked_floor, 3, "floor 3 holds the office up")
	check(plan.reason.contains("rest on"), "reason says rooms rest on it: %s" % plan.reason)


func test_extending_down_into_the_basement() -> void:
	var lift := _small_tower()
	var plan := ShaftResizePlan.make(state, lift.id, BOTTOM, -2)
	check(plan.changed, "can extend down: %s" % plan.reason)
	check_eq([plan.bottom, plan.height], [-2, 6], "spans B2-3")
	check_eq(plan.money_delta, -2 * PER_FLOOR, "two floors")
	# Raising the bottom off the ground would leave the shaft standing on nothing.
	var shorter := ShaftResizePlan.make(state, lift.id, BOTTOM, 1)
	check(not shorter.changed, "the bottom cannot leave the ground floor unsupported")
	check_eq(shorter.blocked_floor, 0, "floor G cannot be removed")
	check_eq(shorter.reason, "Nothing is built under floor 1 to hold the shaft up.", "plain reason")
	# From the basement it can be raised back up.
	check(history.resize(state, lift.id, -2, 6).is_ok(), "extended to B2")
	var up := ShaftResizePlan.make(state, lift.id, BOTTOM, 0)
	check_eq([up.bottom, up.height], [0, 4], "bottom raised back to G")
	check_eq(up.money_delta, rules.shorten_refund_for("lift", 2), "refund for two floors")


func test_a_plan_never_changes_the_tower() -> void:
	var lift := _small_tower()
	_b("office", 8, 4)
	var before := _state_json()
	for end: int in [TOP, BOTTOM]:
		for f in range(-5, 35):
			ShaftResizePlan.make(state, lift.id, end, f)
	check_eq(_state_json(), before, "planning is read-only")


func test_one_floor_plans_match_the_inspector_resizes() -> void:
	var lift := _small_tower()
	var cases := [[TOP, 4, Vector2i(0, 5)], [BOTTOM, -1, Vector2i(-1, 5)], [TOP, 2, Vector2i(0, 3)], [BOTTOM, 1, Vector2i(1, 3)]]
	for c: Array in cases:
		var plan := ShaftResizePlan.make(state, lift.id, c[0], c[1])
		var span: Vector2i = c[2]
		var check_r := state.check_resize(lift.id, span.x, span.y)
		check_eq(plan.changed, check_r.is_ok(), "end %d to %d allowed the same" % [c[0], c[1]])
		var expect := span if check_r.is_ok() else Vector2i(lift.floor_index, lift.height)
		check_eq(Vector2i(plan.bottom, plan.height), expect, "end %d to %d same span" % [c[0], c[1]])
		if not check_r.is_ok():
			check(plan.reason != "", "end %d to %d refused with a reason" % [c[0], c[1]])
		check_eq(plan.money_delta, check_r.money_delta, "end %d to %d same money" % [c[0], c[1]])


func test_applying_a_plan_is_one_undoable_step() -> void:
	var lift := _small_tower()
	var before := _state_json()
	var balance := state.balance
	var plan := ShaftResizePlan.make(state, lift.id, TOP, 7)
	var r := history.resize(state, lift.id, plan.bottom, plan.height)
	check(r.is_ok(), r.message)
	check_eq(state.balance, balance + plan.money_delta, "charged exactly the previewed price")
	check_eq(state.get_room(lift.id).top_floor(), 7, "shaft extended")
	check_eq(state.get_room(lift.id).id, lift.id, "same shaft id")
	check(history.undo(state).is_ok(), "one undo")
	check_eq(_state_json(), before, "one undo restores the tower and money exactly")
	check(history.redo(state).is_ok(), "redo")
	check_eq(state.get_room(lift.id).top_floor(), 7, "redo extends again")
	check_eq(state.balance, balance + plan.money_delta, "redo charges the same")


# --- live transfers -----------------------------------------------------------------------------

## The busy lift tower of test_sim_save: lift at bays 6-8, floors G-6.
func _busy_tower() -> RoomInstance:
	for b in [0, 9, 15, 21, 27, 33]:
		_b("lobby", b, 0)
	var lift := _b("lift", 6, 0, 7)
	for f in range(1, 7):
		_b("office", 9, f)
		_b("office", 17, f)
		_b("cafe", 0, f)
	_b("office", 31, 1)
	_b("stairs", 39, 0)
	return lift


func _snap(sim: TowerSim) -> String:
	return JSON.stringify(sim.snapshot())


## A morning tick when the lift's car is mid-transfer at a stop with riders aboard.
func _live_transfer(sim: TowerSim, lift_id: int, at_floor_above: int) -> bool:
	for i in 4 * 3600:
		sim.tick()
		var car: LiftCar = sim.cars[lift_id]
		if car.step > 0 and car.crossing > 0 and car.passengers.size() >= 1 and car.floor_index() >= at_floor_above:
			return true
	fail("no live transfer at floor %d or above all morning" % at_floor_above)
	return false


## Car facts that must survive a resize which keeps the car's floor in service.
func _car_identity(car: LiftCar) -> Dictionary:
	var waiting := {}
	for f: int in car.waiting:
		waiting[f] = (car.waiting[f] as Array).duplicate()
	return {"id": car.lift_id, "passengers": car.passengers.duplicate(), "crossing": car.crossing,
		"step": car.step, "floor": car.floor_position(), "door": car.door, "waiting": waiting}


func _check_consistent(sim: TowerSim, label: String) -> void:
	var restored: Variant = TowerSim.from_snapshot(state, sim.snapshot())
	check(restored is TowerSim, "%s: the live simulation passes save validation (%s)" % [label, restored if restored is String else "ok"])


## Resize the shaft mid-transfer: same car object and id, riders, crossing, step, door, waiting
## queues (on floors still served) and position. Then save on every tick for the rest of the stop
## and check each reload restores exactly and, AHEAD ticks later, matches the original that ran on.
func _resize_mid_transfer(end: int, target: int, at_floor_above: int, label: String, start_bottom: int = 0) -> void:
	const AHEAD := 600
	const SAVE_TICKS := 40
	var lift := _busy_tower()
	if start_bottom != lift.floor_index:
		check(state.resize(lift.id, start_bottom, lift.top_floor() - start_bottom + 1).is_ok(), "%s: shaft starts at %d" % [label, start_bottom])
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	if not _live_transfer(sim, lift.id, at_floor_above):
		return
	var car: LiftCar = sim.cars[lift.id]
	var before := _car_identity(car)
	var plan := ShaftResizePlan.make(state, lift.id, end, target)
	check(plan.changed, "%s: plan changes the shaft (%s)" % [label, plan.reason])
	var r := history.resize(state, lift.id, plan.bottom, plan.height)
	check(r.is_ok(), "%s: %s" % [label, r.message])
	sim.ensure_synced()
	check(sim.cars[lift.id] == car, "%s: the same car object serves the shaft" % label)
	var after := _car_identity(car)
	for key: String in ["id", "passengers", "crossing", "step", "door"]:
		check_eq(after[key], before[key], "%s: car %s kept" % [label, key])
	check(absf(float(after["floor"]) - float(before["floor"])) < 0.0001, "%s: car position kept" % label)
	for f: int in before["waiting"]:
		if car.serves(f):
			check_eq(after["waiting"].get(f, []), before["waiting"][f], "%s: queue on floor %d kept" % [label, f])
	_check_consistent(sim, label + " right after the resize")
	# Saves every tick for SAVE_TICKS, original runs straight on.
	var saves: Array[String] = []
	var hashes: Array[String] = []
	for t in SAVE_TICKS + AHEAD + 1:
		if t < SAVE_TICKS:
			saves.append(SaveCodec.encode(state, 1, sim))
		hashes.append(_snap(sim).sha256_text())
		sim.tick()
	for i in saves.size():
		var res := SaveCodec.decode(saves[i], rules)
		if not res.ok:
			fail("%s: save %d did not load: %s" % [label, i, res.error])
			return
		if _snap(res.sim).sha256_text() != hashes[i]:
			fail("%s: save %d did not restore exactly" % [label, i])
			return
		res.sim.run(AHEAD)
		if _snap(res.sim).sha256_text() != hashes[i + AHEAD]:
			fail("%s: reload %d diverged from the uninterrupted original %d ticks on" % [label, i, AHEAD])
			return
	check(true, "%s: %d reloads replay identically" % [label, saves.size()])


func test_extending_up_during_a_live_transfer_keeps_the_car_and_replays() -> void:
	_resize_mid_transfer(TOP, 8, 1, "extend up")


func test_extending_down_during_a_live_transfer_keeps_the_car_and_replays() -> void:
	_resize_mid_transfer(BOTTOM, -2, 0, "extend down")


func test_shortening_the_far_end_during_a_live_transfer_keeps_the_car_and_replays() -> void:
	# The shaft starts at B2 and the car is at floor 1 or above; removing B2 keeps its floor in service.
	_resize_mid_transfer(BOTTOM, -1, 1, "shorten bottom", -2)


func test_undo_and_redo_during_a_live_transfer_are_exact() -> void:
	var lift := _busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	if not _live_transfer(sim, lift.id, 1):
		return
	var car: LiftCar = sim.cars[lift.id]
	var tower_before := _state_json()
	var plan := ShaftResizePlan.make(state, lift.id, TOP, 8)
	check(history.resize(state, lift.id, plan.bottom, plan.height).is_ok(), "resize")
	sim.ensure_synced()
	var tower_after := _state_json()
	var riders := car.passengers.duplicate()
	check(history.undo(state).is_ok(), "undo")
	sim.ensure_synced()
	check_eq(_state_json(), tower_before, "undo restores the tower and ledger exactly")
	check(sim.cars[lift.id] == car, "undo keeps the same car")
	check_eq([car.bottom, car.top], [0, 6], "car span back to G-6")
	check_eq(car.passengers, riders, "riders kept through undo")
	_check_consistent(sim, "after undo")
	check(history.redo(state).is_ok(), "redo")
	sim.ensure_synced()
	check_eq(_state_json(), tower_after, "redo restores the resized tower exactly")
	check(sim.cars[lift.id] == car, "redo keeps the same car")
	check_eq([car.bottom, car.top], [0, 8], "car span G-8 again")
	check_eq(car.passengers, riders, "riders kept through redo")
	_check_consistent(sim, "after redo")
	# And the redone game still saves and replays identically.
	var text := SaveCodec.encode(state, 1, sim)
	var res := SaveCodec.decode(text, rules)
	check(res.ok, "save after redo loads")
	if not res.ok:
		return
	sim.run(600)
	res.sim.run(600)
	check_eq(_snap(res.sim).sha256_text(), _snap(sim).sha256_text(), "reload after redo replays identically")
