## M3 (James 8176090097; owner decisions 8176910414 and 8178713835): Shano's own Manager's Office.
## Player-placed, reserved for the founder, one per tower; while it stands and can be reached from
## a lobby it is his base (his desk), otherwise the M1 rule applies (the lowest-id reachable office,
## else a lobby). 6 bays, floors 1-29, $60,000, $200 a day upkeep, no rent, no staff.
## The tests here: construction and its limit, his base and the fallback, reassignment when it is
## built, cut off or demolished (inside it, on the way, on a circuit, overnight; also the pending
## M1 current-room demolition check, 8174395992), Find and his status, no effect on the office
## economy, and format 15 saves (round trip, tamper and version refusals).
## Synthetic towers only. Created By Shane BlackbuRn
extends TestCase

const Rush := preload("res://tools/b3_rush.gd")
const MO := "manager_office"
## In the modest tower (top floor 5), the café space at the right end of floor 5 (bays 48-53),
## emptied in every test tower, with or without his office, so the towers differ only by it.
const MO_BAY := 48
const MO_FLOOR := 5

var rules: GameRules
var state: TowerState


func _type(room_id: int) -> String:
	var r := state.get_room(room_id)
	return r.type_id if r != null else ""


## The modest tower: offices on 1-3, flats on 4-5, cafés filling gaps, two lifts, staged in.
func _modest(with_office: bool) -> TowerSim:
	rules = GameRules.load_default()
	state = Rush.build(rules, [16, 40] as Array[int], 5)
	var cafe := state.room_at(MO_BAY, MO_FLOOR)
	check(cafe != null and cafe.type_id == "cafe" and state.demolish(cafe.id).is_ok(), "fixture: free the end of floor 5")
	if with_office:
		var r := state.build(MO, MO_BAY, MO_FLOOR)
		check(r.is_ok(), "build the Manager's Office: %s" % r.message)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	return sim


func _office_id() -> int:
	for r: RoomInstance in state.rooms():
		if r.type_id == MO:
			return r.id
	return 0


func _founders(sim: TowerSim) -> int:
	var n := 0
	for p: Person in sim.people.values():
		if p.kind == Person.Kind.FOUNDER:
			n += 1
	return n


## Runs to `hh:mm` on `day_n` (1-based), failing on a second founder at any minute, and on an
## outing that names a room which no longer exists; checks consistency at the end.
func _run_to(sim: TowerSim, day_n: int, hh: int, mm: int = 0) -> void:
	var target := (day_n - 1) * SimClock.SECONDS_PER_DAY + hh * 3600 + mm * 60
	while state.clock.seconds < target:
		sim.tick()
		if state.clock.seconds % 60 == 0:
			if _founders(sim) > 1:
				fail("%d founders at %d" % [_founders(sim), state.clock.seconds])
				return
			var o := sim.founder_outing()
			var f := sim.founder()
			if o != null and f != null and f.state == Person.State.IN_ROOM and state.get_room(o.room_id) == null:
				fail("in a room that is gone at %d" % state.clock.seconds)
				return
	var problems := sim.verify()
	check(problems.is_empty(), "consistent at day %d %02d:%02d: %s" % [day_n, hh, mm, problems])


func _until(sim: TowerSim, limit_s: int, cond: Callable) -> bool:
	var t0 := sim.now()
	while sim.now() < t0 + limit_s:
		sim.tick()
		if cond.call():
			return true
	return false


func _record(sim: TowerSim) -> Array:
	var log: Array = []
	var ref: WeakRef = weakref(sim)
	sim.founder_decided.connect(func(task: int, room_id: int, reason: int, _detail: Array) -> void:
		var s: TowerSim = ref.get_ref()
		log.append([s.now(), task, room_id, reason]))
	return log


# --- 1. the room type --------------------------------------------------------------------------

func test_the_rules_define_the_approved_office() -> void:
	rules = GameRules.load_default()
	var t := rules.get_type(MO)
	check(t != null, "the rules have a Manager's Office")
	if t == null:
		return
	check_eq(t.display_name, "Manager's Office", "name")
	check_eq(t.tool_name(), "Manager", "short label on the build strip (the hint keeps the full name)")
	check_eq(rules.get_type("office").tool_name(), "Office Suite", "other rooms use their name")
	check_eq(t.width_bays, 6, "6 bays")
	check_eq(t.cost, 60000, "$60,000 to build")
	check_eq(t.upkeep_per_day, 200, "$200 a day upkeep")
	check_eq(t.rent_per_day, 0, "no rent")
	check_eq(t.occupants, 0, "no staff")
	check_eq(t.capacity, 0, "no visitors")
	check_eq([t.min_floor, t.max_floor], [1, 29], "floors 1-29")
	check_eq(t.max_per_tower, 1, "one per tower")
	check(t.founder_base, "it is the founder's base")
	check(FounderDay.is_manager_office(t), "FounderDay knows it")
	check(not FounderDay.is_office(t) and not FounderDay.is_round_room(t), "not a tenant office, never on his rounds")
	check(FounderDay.is_founder_room(t), "a room he may be in")
	check_eq(rules.get_type("office").max_per_tower, 0, "other rooms have no limit")
	check(not rules.get_type("office").founder_base, "an Office Suite is not his base")


func test_the_rules_loader_refuses_bad_limit_and_base_fields() -> void:
	for bad: Dictionary in [{"max_per_tower": -1}, {"max_per_tower": "one"}, {"founder_base": 1}, {"founder_base": "yes"},
			{"short_name": 3}, {"short_name": ""}, {"short_name": "A label far too long for the strip"}]:
		var g := GameRules.new()
		g.parse_dict(_rules_with(bad))
		check(not g.errors.is_empty(), "refused: %s" % [bad])
	var ok := GameRules.new()
	ok.parse_dict(_rules_with({"max_per_tower": 1, "founder_base": true}))
	check(ok.errors.is_empty(), "accepted: %s" % [ok.errors])


func _rules_with(extra: Dictionary) -> Dictionary:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GameRules.RULES_PATH))
	for entry: Dictionary in data["rooms"]:
		if entry["id"] == MO:
			entry.erase("max_per_tower")
			entry.erase("founder_base")
			entry.erase("short_name")
			entry.merge(extra, true)
	return data


# --- 2. construction ---------------------------------------------------------------------------

func test_one_per_tower_with_a_reason_and_free_again_once_demolished() -> void:
	_modest(true)
	var first := _office_id()
	check(first > 0, "the first one is built")
	var floor_before := state.balance
	var second := state.check_build(MO, 0, 6)
	check(not second.is_ok(), "a second one is refused")
	check_eq(second.code, ActionResult.Code.LIMIT_REACHED, "for the limit")
	check(second.message.contains("one Manager's Office") and second.message.contains("floor 5"), "the reason says where his office is: %s" % second.message)
	check_eq(state.balance, floor_before, "nothing was charged")
	check(state.check_build("office", 0, 6).is_ok(), "other rooms are unaffected")
	check(state.demolish(first).is_ok(), "demolish the first")
	check(state.check_build(MO, MO_BAY, MO_FLOOR).is_ok(), "a new one may then be built")


func test_floor_rule_and_cost() -> void:
	_modest(false)
	var g := state.check_build(MO, 0, 0)
	check(not g.is_ok(), "not on the ground floor (lobbies)")
	var before := state.balance
	var r := state.build(MO, MO_BAY, MO_FLOOR)
	check(r.is_ok(), "built on floor 5")
	check_eq(before - state.balance, 60000, "charged $60,000")
	var d := state.demolish(r.room.id)
	check(d.is_ok() and d.money_delta == 30000, "the usual 50%% refund")


func test_redo_respects_the_limit() -> void:
	_modest(false)
	var hist := ConstructionHistory.new()
	var a := hist.build(state, MO, MO_BAY, MO_FLOOR)
	check(a.is_ok(), "build one")
	check(hist.undo(state).is_ok(), "undo it")
	var b := hist.build(state, MO, 0, 6)
	check(b.is_ok(), "build another elsewhere: %s" % b.message)
	# A direct redo of the first (as a stale history might try) must not make two.
	var again := state.reapply_build(a.room, 60000)
	check(not again.is_ok(), "the first cannot be put back beside it")
	var n := 0
	for r: RoomInstance in state.rooms():
		n += 1 if r.type_id == MO else 0
	check_eq(n, 1, "still one")


func test_a_shaft_may_not_pass_through_it() -> void:
	_modest(true)
	var t := rules.get_type(MO)
	check(not t.shaft_may_pass, "no lift shaft through his office")


# --- 3. his base -------------------------------------------------------------------------------

func test_it_is_his_base_all_day() -> void:
	var sim := _modest(true)
	var mo := _office_id()
	var log := _record(sim)
	_run_to(sim, 1, 17, 45)
	check(not log.is_empty(), "he had a day")
	if log.is_empty():
		return
	check_eq(log[0][2], mo, "he heads for his own office on arrival")
	var desk_visits := 0
	for e: Array in log:
		if e[1] == Outing.Task.OFFICE:
			desk_visits += 1
			check_eq(e[2], mo, "every desk spell is in his office (at %d)" % e[0])
		if e[1] == Outing.Task.ROUND or e[1] == Outing.Task.INVESTIGATE:
			check(e[2] != mo, "his office is never a round or investigation target")
	check(desk_visits >= 3, "several desk spells (%d)" % desk_visits)
	check_eq(sim.founder_day.desk, mo, "his desk is the office")


func test_nobody_else_uses_it() -> void:
	var sim := _modest(true)
	var mo := _office_id()
	var seen_other := [false]
	var t0 := sim.now()
	while sim.now() < t0 + SimClock.SECONDS_PER_DAY:
		sim.tick()
		if sim.now() % 300 == 0:
			for p: Person in sim.people.values():
				if p.kind != Person.Kind.FOUNDER and p.room_id == mo:
					seen_other[0] = true
	check(not seen_other[0], "no tenant, worker or visitor is ever in it")
	check(not sim.is_let(mo), "it is never a let unit")
	check(not (sim.spot_holders() as Dictionary).has(mo), "no spots are held in it")


func test_built_mid_day_he_moves_his_desk_there() -> void:
	var sim := _modest(false)
	_run_to(sim, 1, 10, 30)
	var old := sim.founder_day.desk
	check(old > 0 and _type(old) == "office", "he starts at an ordinary office desk")
	var r := state.build(MO, MO_BAY, MO_FLOOR)
	check(r.is_ok(), "build his office mid-morning")
	var log := _record(sim)
	_run_to(sim, 1, 16, 30)
	var moved := false
	for e: Array in log:
		if e[1] == Outing.Task.OFFICE:
			check_eq(e[2], r.room.id, "after it is built every desk spell is there")
			moved = true
	check(moved, "he went to it the same day")
	check_eq(sim.founder_day.desk, r.room.id, "his desk is now the office")


func test_cut_off_he_falls_back_and_returns_when_reconnected() -> void:
	var sim := _modest(true)
	var mo := _office_id()
	_run_to(sim, 1, 9, 50)
	check_eq(sim.founder_day.desk, mo, "at his office")
	# The flat beside it is the only way in: without it his office can't be reached.
	var cafe := state.room_at(MO_BAY - 1, MO_FLOOR)
	check(cafe != null and cafe.type_id == "apartment", "the flat next door")
	var f := sim.founder()
	# Wait until he is out of his office (so its demolition-free cut-off is what is tested).
	var out := _until(sim, 4 * 3600, func() -> bool:
		var p := sim.founder()
		return p != null and p.state == Person.State.IN_ROOM and p.room_id != mo and p.room_id != cafe.id)
	check(out, "he is elsewhere")
	check(state.demolish(cafe.id).is_ok(), "demolish the flat: his office is cut off")
	sim.ensure_synced()
	check(not sim._reachable(mo), "the office can't be reached")
	var log := _record(sim)
	_run_to(sim, 1, 14)
	for e: Array in log:
		if e[1] == Outing.Task.OFFICE:
			check(e[2] != mo and _type(e[2]) == "office", "meanwhile he works at an ordinary office (%s)" % _type(e[2]))
	check(sim.founder_day.desk != mo, "his desk fell back")
	check(state.build("apartment", MO_BAY - 12, MO_FLOOR).is_ok(), "rebuild the flat")
	var log2 := _record(sim)
	_run_to(sim, 2, 12)
	var back := false
	for e: Array in log2:
		if e[1] == Outing.Task.OFFICE and e[2] == mo:
			back = true
	check(back, "he returns to his office once it can be reached")
	check(f != null and sim.founder_id == f.id, "the same founder throughout")


# --- 4. demolition (no stranding, no duplicate, no teleport) ------------------------------------

## After a demolition: one founder all along, a consistent simulation, and within two game hours
## he is either settled in a room that exists or gone home with the recorded reason.
func _recovers(sim: TowerSim, what: String) -> void:
	var t0 := sim.now()
	var ok := false
	while sim.now() < t0 + 2 * 3600:
		sim.tick()
		if _founders(sim) > 1:
			fail("%s: two founders" % what)
			return
		var f := sim.founder()
		if f == null:
			ok = sim.founder_absence_reason() != ""
			break
		if f.state == Person.State.IN_ROOM and state.get_room(f.room_id) != null:
			ok = true
			break
	check(ok, "%s: settled or gone home within two hours" % what)
	var problems := sim.verify()
	check(problems.is_empty(), "%s: consistent: %s" % [what, problems])
	var o := sim.founder_outing()
	check(o == null or state.get_room(o.room_id) != null, "%s: no outing to a room that is gone" % what)


func test_demolished_while_he_is_inside() -> void:
	var sim := _modest(true)
	var mo := _office_id()
	var inside := _until(sim, 12 * 3600, func() -> bool:
		var f := sim.founder()
		return f != null and f.state == Person.State.IN_ROOM and f.room_id == mo)
	check(inside, "he is in his office")
	var id := sim.founder_id
	check(state.demolish(mo).is_ok(), "demolish it with him inside")
	_recovers(sim, "inside")
	_run_to(sim, 2, 11)
	var f := sim.founder()
	check(f != null and f.id == id, "back at work the next morning, the same person")
	check(sim.founder_day.desk > 0 and _type(sim.founder_day.desk) == "office", "at an ordinary office desk")


func test_demolished_while_he_is_on_his_way() -> void:
	var sim := _modest(true)
	var mo := _office_id()
	var on_way := _until(sim, 12 * 3600, func() -> bool:
		var f := sim.founder()
		var o := sim.founder_outing()
		return f != null and o != null and o.room_id == mo and f.state in [Person.State.WALKING, Person.State.WAITING, Person.State.RIDING])
	check(on_way, "he is on his way to his office")
	check(state.demolish(mo).is_ok(), "demolish it ahead of him")
	_recovers(sim, "on the way")


func test_demolished_while_he_is_on_a_circuit() -> void:
	var sim := _modest(true)
	var mo := _office_id()
	var away := _until(sim, 12 * 3600, func() -> bool:
		var f := sim.founder()
		var o := sim.founder_outing()
		return f != null and o != null and o.task == Outing.Task.ROUND and f.state == Person.State.IN_ROOM)
	check(away, "he is inspecting a room")
	check(state.demolish(mo).is_ok(), "demolish his office meanwhile")
	var log := _record(sim)
	_recovers(sim, "on a circuit")
	_run_to(sim, 1, 16, 30)
	for e: Array in log:
		check(e[2] != mo, "nothing more is planned there")
		if e[1] == Outing.Task.OFFICE:
			check_eq(_type(e[2]), "office", "his desk spells move to an ordinary office")


func test_demolished_overnight() -> void:
	var sim := _modest(true)
	var mo := _office_id()
	_run_to(sim, 1, 22)
	check(sim.founder() == null, "he has gone home")
	check(state.demolish(mo).is_ok(), "demolish it overnight")
	var log := _record(sim)
	_run_to(sim, 2, 10, 30)
	check(sim.founder() != null, "he comes in the next morning")
	check(not log.is_empty() and log[0][2] != mo and _type(log[0][2]) == "office", "to an ordinary office desk")


## The pending M1 check (8174395992): the ordinary office he is standing in is demolished (a
## small tower where his desk office has nothing above it, so it may be demolished).
func test_m1_current_room_demolition_recovers() -> void:
	rules = GameRules.load_default()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	state = TowerState.new(rules)
	for x in [0, 6, 12, 18, 24, 30]:
		check(state.build("lobby", x, 0).is_ok(), "lobby")
	check(state.build("lift", 18, 0, 3).is_ok(), "lift")
	check(state.build("office", 10, 1).is_ok(), "his desk office")
	check(state.build("office", 27, 1).is_ok(), "another office")
	check(state.build("cafe", 21, 1).is_ok(), "café")
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var desk := [0]
	var inside := _until(sim, 12 * 3600, func() -> bool:
		var f := sim.founder()
		if f != null and f.state == Person.State.IN_ROOM and _type(f.room_id) == "office":
			desk[0] = f.room_id
			return true
		return false)
	check(inside, "he is at his office desk")
	if not inside:
		return
	var id := sim.founder_id
	check(state.demolish(desk[0]).is_ok(), "demolish the office he stands in")
	_recovers(sim, "M1 current room")
	_run_to(sim, 2, 11)
	var f2 := sim.founder()
	check(f2 != null and f2.id == id, "the same founder the next morning")
	check(sim.founder_day.desk > 0 and state.get_room(sim.founder_day.desk) != null, "at a desk that exists")


# --- 5. naming, Find and his status -------------------------------------------------------------

func test_find_and_status_in_his_office() -> void:
	var sim := _modest(true)
	var mo := _office_id()
	var inside := _until(sim, 12 * 3600, func() -> bool:
		var f := sim.founder()
		return f != null and f.state == Person.State.IN_ROOM and f.room_id == mo)
	check(inside, "he is in his office")
	check_eq(sim.find_people("shano"), [sim.founder_id] as Array[int], "Find finds him there")
	check_eq(sim.person_name(sim.founder()), TowerSim.FOUNDER_NAME, "named Shano")
	check(sim.set_person_name(sim.founder_id, "Bob") != "", "his name is still permanent")
	var text := PersonStatus.reason_text(sim, state, sim.founder_outing())
	check_eq(text, "Working in his office.", "his status says so")
	check(PersonStatus.place(state, sim.founder()).contains("Manager's Office"), "his place names the room")


# --- 6. the office economy ----------------------------------------------------------------------

func test_no_effect_on_the_office_economy() -> void:
	var with := _modest(true)
	var with_state := state
	_run_to(with, 3, 0, 1)
	var without := _modest(false)
	var without_state := state
	_run_to(without, 3, 0, 1)
	check_eq(with.book.history.size(), without.book.history.size(), "the same days closed")
	for i in with.book.history.size():
		var a: Dictionary = with.book.history[i]
		var b: Dictionary = without.book.history[i]
		check_eq(a["income"], b["income"], "day %d: income unchanged (rent and café takings)" % a["day"])
		check_eq(a["let"], b["let"], "day %d: the same units let" % a["day"])
		check_eq(a["visitors"], b["visitors"], "day %d: the same visitors" % a["day"])
		check_eq(int((a["expenses"] as Dictionary).get(MO, 0)), 200, "day %d: $200 upkeep for his office" % a["day"])
		check(not (a["income"] as Dictionary).has(MO), "day %d: no rent from it" % a["day"])
		check_eq(DayBook.sum_of(a["expenses"]) - DayBook.sum_of(b["expenses"]), 200, "day %d: the only extra cost" % a["day"])
	check_eq(with_state.total_income, without_state.total_income, "lifetime income unchanged")


# --- 7. saving ----------------------------------------------------------------------------------

func test_saved_as_format_15_only_while_it_stands() -> void:
	var sim := _modest(false)
	_run_to(sim, 1, 10)
	check_eq(SaveCodec.version_for(state, sim), SaveCodec.CIRCUIT_VERSION, "format 14 without it (M1-T builds can read it)")
	var r := state.build(MO, MO_BAY, MO_FLOOR)
	check_eq(SaveCodec.version_for(state, sim), SaveCodec.MANAGER_OFFICE_VERSION, "format 15 with it")
	check_eq(SaveCodec.MANAGER_OFFICE_VERSION, 15, "the new format")
	check_eq(SaveCodec.SCHEMA_VERSION, 19, "this build reads up to 19 (the closed-café takings hotfix)")
	state.demolish(r.room.id)
	check_eq(SaveCodec.version_for(state, sim), SaveCodec.CIRCUIT_VERSION, "back to 14 once it is gone")


func test_reload_in_his_office_gives_identical_days() -> void:
	var sim := _modest(true)
	var mo := _office_id()
	var inside := _until(sim, 12 * 3600, func() -> bool:
		var f := sim.founder()
		return f != null and f.state == Person.State.IN_ROOM and f.room_id == mo)
	check(inside, "he is in his office")
	var text := SaveCodec.encode(state, 0, sim)
	check_eq(int(JSON.parse_string(text)["schema_version"]), 15, "written as format 15")
	var res := SaveCodec.decode(text, rules)
	check(res.ok and res.sim != null, "loads: %s" % res.error)
	if not res.ok:
		return
	check_eq(JSON.stringify(res.sim.snapshot()), JSON.stringify(sim.snapshot()), "restores exactly")
	for i in 6:
		sim.run(3600)
		res.sim.run(3600)
	check_eq(JSON.stringify(res.sim.snapshot()), JSON.stringify(sim.snapshot()), "identical six hours later")
	check_eq(res.sim.founder_day.desk, sim.founder_day.desk, "the same desk")


func test_tampered_and_wrong_version_files_are_refused() -> void:
	var sim := _modest(true)
	_run_to(sim, 1, 10)
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(state, 0, sim))
	# A format 14 file cannot hold his office (an M1-T build would not know it).
	var d14: Dictionary = doc.duplicate(true)
	d14["schema_version"] = 14
	var r14 := SaveCodec.decode(JSON.stringify(d14), rules)
	check(not r14.ok, "a format 14 file with his office is refused")
	# Two offices in one file: refused even with a good checksum.
	var d2: Dictionary = doc.duplicate(true)
	var rooms: Array = d2["state"]["rooms"]
	var mo: Dictionary = {}
	for e: Dictionary in rooms:
		if e["type"] == MO:
			mo = e.duplicate()
	var next_id := int(d2["state"]["next_room_id"])
	mo["id"] = next_id
	mo["bay"] = 0
	mo["floor"] = 6
	rooms.append(mo)
	d2["state"]["next_room_id"] = next_id + 1
	d2["checksum"] = SaveCodec.checksum(SaveCodec._normalize_numbers(d2["state"]))
	var r2 := SaveCodec.decode(JSON.stringify(d2), rules)
	check(not r2.ok, "two Manager's Offices are refused")
	check(r2.error.contains("Manager's Office"), "with a clear reason: %s" % r2.error)
	# Newer than this build.
	var d17: Dictionary = doc.duplicate(true)
	d17["schema_version"] = SaveCodec.SCHEMA_VERSION + 1
	check(SaveCodec.decode(JSON.stringify(d17), rules).error.contains("newer version"), "a newer format is refused politely")


func test_an_m1t_save_upgrades_and_keeps_a_pre15_copy() -> void:
	var dir := ProjectSettings.globalize_path(TestCase.scratch("m3_pre15"))
	TestCase.remove_tree(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	var sim := _modest(false)
	_run_to(sim, 1, 10)
	var store := SaveStore.new(rules, dir)
	check(store.save_slot(1, state, sim).ok, "an M1-T style save")
	var first := FileAccess.get_file_as_bytes(store.slot_path(1))
	check_eq(int(JSON.parse_string(first.get_string_from_utf8())["schema_version"]), 14, "fixture: format 14")
	check(state.build(MO, MO_BAY, MO_FLOOR).is_ok(), "build his office")
	check(store.save_slot(1, state, sim).ok, "saved with it")
	check_eq(int(JSON.parse_string(FileAccess.get_file_as_string(store.slot_path(1)))["schema_version"]), 15, "now format 15")
	var copies := store.pre_upgrade_copies(1, SaveStore.PRE15_TAG)
	check_eq(copies.size(), 1, "one pre-15 copy")
	if copies.size() == 1:
		check_eq(FileAccess.get_file_as_bytes(copies[0]), first, "byte-identical to the format 14 save")
	var loaded := store.load_slot(1)
	check(loaded.ok, "the format 15 slot loads: %s" % loaded.error)
	TestCase.remove_tree(dir)
