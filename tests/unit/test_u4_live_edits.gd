## U4c (docs/RETROFIT-PROPOSAL.md §9, "Live edits on the dense fixture at rush hour" and
## "Determinism and continuation"): build, extend, shorten and demolish a shaft through occupied
## rooms in the dense G–29/B3 tower at the morning rush, through the real construction path with
## its costs. After every edit: no room lost or changed, no tenancy changed, no resident or member
## of staff lost, the exact price or refund, the ledger balanced and TowerSim.verify() clean on
## every tick. The same actions at the same ticks give the same tower, and saving and loading
## before or after a retrofit then carrying on is identical to carrying on directly.
## Created By Shane BlackbuRn
extends TestCase

const Fixtures := preload("res://tools/transport_fixtures.gd")

var rules: GameRules


func before_each() -> void:
	rules = shipped_rules()


func _dense(variant: String = "dense") -> TowerSim:
	var state: TowerState = Fixtures.build(rules, variant)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	sim.run(sim.day_start(1) + 8 * 3600 + 900 - sim.now())
	return sim


func _rooms(state: TowerState) -> Dictionary:
	var out := {}
	for r: RoomInstance in state.rooms():
		if not rules.get_type(r.type_id).is_lift():
			out[r.id] = [r.type_id, r.bay, r.floor_index, r.width, r.height]
	return out


func _members(sim: TowerSim) -> Array:
	var ids: Array = []
	for p: Person in sim.people.values():
		if p.is_tenant(): # residents and staff (not visitors or the founder, F1)
			ids.append(p.id)
	ids.sort()
	return ids


func _let(sim: TowerSim) -> Dictionary:
	var out := {}
	for rid: int in sim.tenancy:
		out[rid] = sim.is_let(rid)
	return out


## Runs `ticks` ticks, checking TowerSim.verify() on every one. Returns false (and fails) on the
## first problem.
func _run_verified(sim: TowerSim, ticks: int, label: String) -> bool:
	for i in ticks:
		sim.tick()
		var problems := sim.verify()
		if not problems.is_empty():
			fail("%s, tick %d: %s" % [label, i, problems[0]])
			return false
	return true


func _after_edit(sim: TowerSim, rooms: Dictionary, members: Array, let: Dictionary, label: String) -> bool:
	var state := sim.state
	var ok := check_eq(_rooms(state), rooms, "%s: no room lost or changed" % label)
	ok = check(state.ledger_balanced(), "%s: the ledger balances" % label) and ok
	ok = check(state.verify_integrity().is_empty(), "%s: integrity %s" % [label, state.verify_integrity()]) and ok
	ok = _run_verified(sim, 1200, label) and ok
	ok = check_eq(_members(sim), members, "%s: no resident or member of staff lost or added" % label) and ok
	ok = check_eq(_let(sim), let, "%s: no tenancy changed" % label) and ok
	return ok


func test_build_extend_shorten_and_demolish_through_occupied_rooms_at_the_dense_rush() -> void:
	for variant: String in ["dense", "dense-stairs"]:
		var sim := _dense(variant)
		var state := sim.state
		var history := ConstructionHistory.new()
		var lift := rules.get_type("lift")
		var rooms := _rooms(state)
		var members := _members(sim)
		var let := _let(sim)
		var replans := sim.book.replans
		# 1. Build G–9 at bays 21–23: through the lobby and nine offices.
		var bal := state.balance
		var r := history.build(state, "lift", 21, 0, 10)
		if not check(r.is_ok(), "%s: build: %s" % [variant, r.message]):
			continue
		check_eq(bal - state.balance, lift.cost_for(10), "%s: exactly the shaft's price" % variant)
		var shaft_id: int = state.shaft_at(21, 5).id
		check(not state.shaft_at(21, 5).id in rooms, "the shaft is new")
		if not _after_edit(sim, rooms, members, let, "%s build" % variant):
			continue
		# 2. Extend to B3–29: through the cafés and twenty floors of flats.
		bal = state.balance
		r = history.resize(state, shaft_id, -3, 33)
		if not check(r.is_ok(), "%s: extend: %s" % [variant, r.message]):
			continue
		check_eq(bal - state.balance, lift.cost_per_floor * 23, "%s: 23 floors added at the per-floor price" % variant)
		if not _after_edit(sim, rooms, members, let, "%s extend" % variant):
			continue
		# 3. Shorten to G–20, with riders and queues on the floors removed (B3–B1, 21–29).
		bal = state.balance
		r = history.resize(state, shaft_id, 0, 21)
		if not check(r.is_ok(), "%s: shorten: %s" % [variant, r.message]):
			continue
		check_eq(state.balance - bal, rules.shorten_refund_for("lift", 12), "%s: the refund for 12 floors" % variant)
		if not _after_edit(sim, rooms, members, let, "%s shorten" % variant):
			continue
		# 4. Demolish it.
		bal = state.balance
		r = history.demolish(state, shaft_id)
		if not check(r.is_ok(), "%s: demolish: %s" % [variant, r.message]):
			continue
		check_eq(state.balance - bal, rules.refund_for("lift", 21), "%s: the demolition refund" % variant)
		_after_edit(sim, rooms, members, let, "%s demolish" % variant)
		check(sim.book.replans >= replans, "re-plans are counted (%d)" % (sim.book.replans - replans))


func test_the_same_actions_at_the_same_ticks_give_the_same_tower() -> void:
	var a := _dense()
	var b := _dense()
	var ha := ConstructionHistory.new()
	var hb := ConstructionHistory.new()
	for spec: Vector3i in Fixtures.RETROFIT_2:
		check(ha.build(a.state, "lift", spec.x, spec.y, spec.z).is_ok(), "a: retrofit at %d" % spec.x)
		check(hb.build(b.state, "lift", spec.x, spec.y, spec.z).is_ok(), "b: retrofit at %d" % spec.x)
	for hour in 8:
		a.run(3600)
		b.run(3600)
		if not check_eq(JSON.stringify(a.snapshot()), JSON.stringify(b.snapshot()), "identical after %d h" % (hour + 1)):
			return
	check_eq(SaveCodec.encode(a.state, 1, a), SaveCodec.encode(b.state, 1, b), "identical save files")


func test_saving_and_loading_before_or_after_a_retrofit_then_a_day_matches_carrying_on() -> void:
	var direct := _dense()
	# Saved before the retrofit (format 8: the shafts only stand in lobbies so far).
	var before := SaveCodec.decode(SaveCodec.encode(direct.state, 1, direct), rules)
	if not check(before.ok, "loads: %s" % before.error):
		return
	var loaded: TowerSim = before.sim
	var hd := ConstructionHistory.new()
	var hl := ConstructionHistory.new()
	for spec: Vector3i in Fixtures.RETROFIT_2:
		check(hd.build(direct.state, "lift", spec.x, spec.y, spec.z).is_ok(), "direct retrofit at %d" % spec.x)
		check(hl.build(loaded.state, "lift", spec.x, spec.y, spec.z).is_ok(), "loaded retrofit at %d" % spec.x)
	direct.run(6 * 3600)
	loaded.run(6 * 3600)
	check_eq(SaveCodec.encode(loaded.state, 1, loaded), SaveCodec.encode(direct.state, 1, direct), "saved before: identical six hours later")
	# Saved after it (format 9), then the rest of the day and the next.
	var text := SaveCodec.encode(direct.state, 1, direct)
	check(int(JSON.parse_string(text)["schema_version"]) >= SaveCodec.ROOM_CROSSING_VERSION, "a tower with shafts through rooms saves as format 9 or later (10 once the founder has visited, F1)")
	var after := SaveCodec.decode(text, rules)
	if not check(after.ok, "the format 9 save loads: %s" % after.error):
		return
	var to_end := direct.day_start(3) - direct.now()
	after.sim.run(to_end)
	direct.run(to_end)
	check_eq(SaveCodec.encode(after.state, 1, after.sim), SaveCodec.encode(direct.state, 1, direct), "saved after: identical at the end of day 2")
	check_eq(after.sim.book.history[-1], direct.book.history[-1], "the same day's accounts")
