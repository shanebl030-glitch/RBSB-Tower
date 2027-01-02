## ST1 (approved 8211901247, docs/STREET-ROUTES-PROPOSAL.md): separate buildings are joined by the
## street. Someone needing a room in another building goes down by the stairs or lifts they can use,
## out through a ground-floor lobby entrance, along the pavement and in through the other building's
## entrance. No teleporting; a building with no ground entrance stays genuinely unreachable; a
## single building routes exactly as before; people re-plan safely from the pavement when the
## entrance ahead (or behind) is demolished; a save on the pavement plays on identically; format 17.
##
## The synthetic fixture mirrors the owner's report (8211059033), rebuilt fresh, never his save:
##   left building:  lobby A (bays 0-5), stairs B1-G (6-7), café C0 (8-13, ground), lobby B
##                   (14-19), stairs G-1 (20-21); café C1 in B1 (8-13); floor 1: the Manager's
##                   Office (6-11) and office L (12-19).
##   a 12-bay gap of open ground (bays 22-33).
##   right building: lobby D (34-39, nothing above it), stairs G-1 (40-41), lobbies E and F
##                   (42-53); floor 1: office R (42-49). The right building has no café.
## Created By Shane BlackbuRn
extends TestCase

var rules: GameRules
var state: TowerState
## Room ids by name, as built.
var ids: Dictionary[String, int] = {}

const LEFT := ["A", "S2", "C0", "B", "S1", "C1", "OL", "MO"]
const RIGHT := ["D", "S3", "E", "F", "OR"]


func _build_plan(plan: Array) -> void:
	for e: Array in plan:
		var r := state.build(e[1], e[2], e[3])
		check(r.is_ok(), "fixture: %s at bay %d floor %d: %s" % [e[0], e[2], e[3], r.message])
		if r.room != null:
			ids[e[0]] = r.room.id


func _left_plan() -> Array:
	return [["A", "lobby", 0, 0], ["S2", "stairs", 6, -1], ["C0", "cafe", 8, 0], ["B", "lobby", 14, 0],
			["S1", "stairs", 20, 0], ["C1", "cafe", 8, -1], ["OL", "office", 12, 1], ["MO", "manager_office", 6, 1]]


## `right_ground`: "lobby" (lobbies D, E, F) or "cafe" (the same building with cafés on its ground
## floor instead: no entrance at all).
func _right_plan(right_ground: String = "lobby") -> Array:
	return [["D", right_ground, 34, 0], ["S3", "stairs", 40, 0], ["E", right_ground, 42, 0], ["F", right_ground, 48, 0],
			["OR", "office", 42, 1]]


func _tower(with_right: bool = true, right_ground: String = "lobby") -> void:
	rules = shipped_rules()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	state = TowerState.new(rules)
	state.restore_counters(rules.starting_balance, 0, 0, 1)
	ids.clear()
	_build_plan(_left_plan())
	if with_right:
		_build_plan(_right_plan(right_ground))


func _sim(with_right: bool = true) -> TowerSim:
	_tower(with_right)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	return sim


func _point(sim: TowerSim, name: String) -> Vector2i:
	return sim._room_point(ids[name])


func _in(names: Array, room_id: int) -> bool:
	for n: String in names:
		if ids.get(n, -1) == room_id:
			return true
	return false


func _street_legs(legs: Array) -> Array:
	return legs.filter(func(l: TransportNetwork.Leg) -> bool: return l.kind == TransportNetwork.LegKind.STREET)


## Everyone off a built cell must be walking the street on the ground floor, inside the plot.
func _where_problems(sim: TowerSim) -> Array[String]:
	var out: Array[String] = []
	var wide := rules.plot_width * TransportNetwork.X_UNITS_PER_BAY
	for p: Person in sim.people.values():
		if not p.state in [Person.State.WALKING, Person.State.WAITING, Person.State.ON_STAIRS]:
			continue
		if sim.network.is_walkable(p.floor, p.x):
			continue
		if not (sim.on_street(p) and p.floor == 0 and p.x >= 0 and p.x < wide):
			out.append("person %d at (%d, %d) is %s off any floor" % [p.id, p.floor, p.x, Person.State.keys()[p.state]])
	return out


## Ticks until `cond` holds or `limit_s` seconds pass, checking positions every minute.
func _until(sim: TowerSim, limit_s: int, cond: Callable) -> bool:
	var end := sim.now() + limit_s
	while sim.now() < end:
		sim.tick()
		if cond.call():
			return true
		if sim.now() % 60 == 0:
			var bad := _where_problems(sim)
			if not bad.is_empty():
				fail("at %d: %s" % [sim.now(), bad])
				return false
	return false


func _to(sim: TowerSim, day_n: int, hh: int, mm: int = 0) -> void:
	var target := (day_n - 1) * SimClock.SECONDS_PER_DAY + hh * 3600 + mm * 60
	_until(sim, maxi(target - sim.now(), 0), func() -> bool: return false)


func _someone_on_street(sim: TowerSim, accept: Callable = func(_p: Person) -> bool: return true) -> Person:
	var pids: Array = sim.people.keys()
	pids.sort()
	for pid: int in pids:
		var p: Person = sim.people[pid]
		if sim.on_street(p) and accept.call(p):
			return p
	return null


# --- 1. routes -----------------------------------------------------------------------------------

func test_the_buildings_are_joined_by_the_street_from_entrance_to_entrance() -> void:
	var sim := _sim()
	var net := sim.network
	check(TransportNetwork.has_street(state), "two buildings with ground entrances: a street")
	var route := net.find_route([_point(sim, "MO")] as Array[Vector2i], [_point(sim, "OR")] as Array[Vector2i])
	check(route != null, "the Manager's Office reaches office R in the other building")
	if route == null:
		return
	var street := _street_legs(route.legs)
	check_eq(street.size(), 1, "exactly one walk along the street")
	var here := route.start
	for l: TransportNetwork.Leg in route.legs:
		match l.kind:
			TransportNetwork.LegKind.STREET:
				check(here.x == 0 and l.floor == 0 and l.to_floor == 0, "the street is at ground level")
				check(net.door_at(here.y) == ids["B"], "out through lobby B's entrance (x %d)" % here.y)
				check(net.door_at(l.x) == ids["D"] and l.link_id == ids["D"], "in through lobby D's entrance (x %d)" % l.x)
			TransportNetwork.LegKind.WALK:
				check(net.segment_of(here.x, here.y) == net.segment_of(l.floor, l.x) and net.is_walkable(l.floor, l.x),
						"indoor walks stay on built floor (floor %d to x %d)" % [l.floor, l.x])
		here = Vector2i(l.to_floor, l.x)
	check_eq(here, _point(sim, "OR"), "ends in office R")
	check_eq(net.legs_cost(route.start, route.legs, 0), route.cost, "the street is costed as ordinary walking")
	var inside := net.find_route([_point(sim, "OL")] as Array[Vector2i], [_point(sim, "C1")] as Array[Vector2i])
	check(inside != null and _street_legs(inside.legs).is_empty(), "within one building nobody goes outside")


func test_a_single_building_has_no_street_and_its_network_is_unchanged() -> void:
	_tower(false)
	check(not TransportNetwork.has_street(state), "one building: no street")
	var net := TransportNetwork.new(state)
	for x: int in [30, 170]:
		check_eq(net.door_at(x), -1, "no street door at x %d" % x)
	var landings := 0
	for r: RoomInstance in state.rooms():
		var t := rules.get_type(r.type_id)
		if t.is_stairs():
			landings += 2
	check_eq(net.stop_count(), landings, "only stair and lift landings, exactly as before")
	var rush := preload("res://tools/b3_rush.gd").build(shipped_rules(), [16, 40] as Array[int], 5)
	check(not TransportNetwork.has_street(rush), "the b3-rush tower has no street")


func test_a_building_without_a_ground_entrance_stays_unreachable() -> void:
	_tower(true, "cafe")
	check(not TransportNetwork.has_street(state), "the right building has no entrance: no street")
	var sim := TowerSim.new(state)
	check(not sim._reachable(ids["OR"]), "office R cannot be reached from any lobby")
	check(sim.network.find_route([_point(sim, "MO")] as Array[Vector2i], [_point(sim, "OR")] as Array[Vector2i]) == null,
			"nor from the Manager's Office: nobody walks in through a wall")
	check(sim._reachable(ids["OL"]), "the left building is unaffected")


# --- 2. people -----------------------------------------------------------------------------------

func test_the_founder_works_across_the_street_and_comes_back_to_his_office() -> void:
	var sim := _sim()
	var right_visit := -1
	var back_after := -1
	var on_street := 0
	var end := 2 * SimClock.SECONDS_PER_DAY - 6 * 3600
	while sim.now() < end:
		sim.tick()
		if sim.now() % 60 != 0:
			continue
		var bad := _where_problems(sim)
		var problems := sim.verify()
		if not bad.is_empty() or not problems.is_empty():
			fail("at %d: %s %s" % [sim.now(), bad, problems])
			return
		var f := sim.founder()
		if f == null:
			continue
		if sim.on_street(f):
			on_street += 1
		if f.state == Person.State.IN_ROOM:
			var o := sim.founder_outing()
			var where := o.room_id if o != null else f.room_id
			if _in(RIGHT, where) and right_visit < 0:
				right_visit = sim.now()
			elif where == ids["MO"] and right_visit >= 0 and back_after < 0:
				back_after = sim.now()
	check(right_visit >= 0, "Shano inspects a room in the other building")
	check(on_street > 0, "on foot along the street (%d minutes)" % on_street)
	check(back_after > right_visit, "and returns to his own office afterwards")
	var n := 0
	for p: Person in sim.people.values():
		if p.kind == Person.Kind.FOUNDER:
			n += 1
	check(n <= 1, "still one founder")


func test_staff_without_a_cafe_lunch_across_the_street_within_the_trip_limit() -> void:
	var sim := _sim()
	var log := []
	var clock: Array = [0]
	var on_tick := func(t: int) -> void: clock[0] = t
	var on_lunch := func(pid: int, ev: int, room: int, why: int) -> void: log.append([pid, ev, room, why, clock[0]])
	sim.ticked.connect(on_tick)
	sim.lunch_logged.connect(on_lunch)
	_to(sim, 1, 15)
	sim.ticked.disconnect(on_tick)
	sim.lunch_logged.disconnect(on_lunch)
	var right_staff: Dictionary[int, bool] = {}
	for p: Person in sim.people.values():
		if p.kind == Person.Kind.WORKER and p.room_id == ids["OR"]:
			right_staff[p.id] = true
	check(right_staff.size() > 0, "office R has staff")
	var set_off: Dictionary[int, int] = {}
	var across := 0
	for e: Array in log:
		if not right_staff.has(e[0]):
			continue
		check(e[3] != Lunch.Why.NO_CAFE, "person %d found a café (why %d)" % [e[0], e[3]])
		if e[1] == Lunch.Event.SET_OFF:
			set_off[e[0]] = e[4]
		elif e[1] == Lunch.Event.AT_CAFE:
			check(_in(LEFT, e[2]), "lunch in the left building's café")
			check(set_off.has(e[0]) and e[4] - set_off[e[0]] <= Lunch.MAX_TRIP,
					"person %d arrived within %d s (%d)" % [e[0], Lunch.MAX_TRIP, e[4] - set_off.get(e[0], -1)])
			across += 1
	check_eq(across, right_staff.size(), "every one of them lunched across the street")
	check(sim.verify().is_empty(), "consistent")


func test_demolishing_the_entrance_ahead_replans_from_the_pavement() -> void:
	var sim := _sim()
	var door_d := state.entrance_point(state.get_room(ids["D"]))
	var walker: Array = [null]
	_to(sim, 1, 11, 30)
	var found := _until(sim, 4 * 3600, func() -> bool:
		walker[0] = _someone_on_street(sim, func(p: Person) -> bool:
			return p.current_leg().x == door_d and p.x < door_d - 30 and not sim.network.is_walkable(p.floor, p.x))
		return walker[0] != null)
	check(found, "someone walks the open pavement towards lobby D")
	if not found:
		return
	var p: Person = walker[0]
	var goal := sim.place_of(p)
	check(state.demolish(ids["D"]).is_ok(), "demolish lobby D while they are on the pavement")
	sim.tick()
	check(sim.on_street(p), "still on the pavement, not moved anywhere")
	var leg := p.current_leg()
	check(leg != null and sim.network.door_at(leg.x) in [ids["E"], ids["F"]], "now heading for lobby E or F")
	check(_until(sim, 1800, func() -> bool: return p.state == Person.State.IN_ROOM or p.state == Person.State.AWAY), "and gets there")
	check(p.state == Person.State.IN_ROOM and sim.place_of(p) == goal, "in the room they were going to")
	check(sim.verify().is_empty(), "consistent: %s" % [sim.verify()])


## ST2 (found by the two-building drawing test): someone on the pavement in front of a building,
## heading for its entrance, is re-planned by unrelated building work. They stay out on the street
## and go in by the entrance, never straight through the front of the building where they stand.
func test_a_replan_on_the_pavement_in_front_of_a_building_goes_in_by_an_entrance() -> void:
	var sim := _sim()
	var walker: Array = [null]
	_to(sim, 1, 11, 30)
	var found := _until(sim, 4 * 3600, func() -> bool:
		walker[0] = _someone_on_street(sim, func(p: Person) -> bool:
			return sim.network.is_walkable(p.floor, p.x) and sim.network.door_at(p.x) < 0 and absf(p.x - p.current_leg().x) > 10 \
					and sim.network.segment_of(p.floor, p.x) == sim.network.segment_of(p.floor, p.current_leg().x))
		return walker[0] != null)
	check(found, "someone on the pavement in front of the building they are going into, short of its entrance")
	if not found:
		return
	var p: Person = walker[0]
	var door := p.current_leg().x
	var goal := sim.place_of(p)
	check(state.build("cafe", 42, -1).is_ok(), "unrelated building work (a basement café)")
	sim.sync()
	check(sim.on_street(p), "still out on the street after the re-plan")
	check_eq(p.current_leg().kind, TransportNetwork.LegKind.STREET, "walking along it")
	check(sim.network.door_at(p.current_leg().x) >= 0, "to an entrance (was going to %d, now %d)" % [door, p.current_leg().x])
	check(_until(sim, 1800, func() -> bool: return p.state == Person.State.IN_ROOM or p.state == Person.State.AWAY), "and gets there")
	check(p.state == Person.State.IN_ROOM and sim.place_of(p) == goal, "in the room they were going to")
	check(sim.verify().is_empty(), "consistent: %s" % [sim.verify()])


func test_demolishing_the_entrance_behind_does_not_strand_anyone() -> void:
	var sim := _sim()
	var door_d := state.entrance_point(state.get_room(ids["D"]))
	var walker: Array = [null]
	_to(sim, 1, 11, 30)
	var found := _until(sim, 4 * 3600, func() -> bool:
		walker[0] = _someone_on_street(sim, func(p: Person) -> bool: return p.current_leg().x < 220 and p.x > 260)
		return walker[0] != null)
	check(found, "someone has come out of the right building and walks left")
	if not found:
		return
	var p: Person = walker[0]
	var ahead := p.current_leg().x
	check(state.demolish(ids["D"]).is_ok(), "demolish lobby D behind them")
	sim.tick()
	check(sim.on_street(p) and p.current_leg().x == ahead, "they walk on to the same entrance")
	check(_until(sim, 1800, func() -> bool: return p.state == Person.State.IN_ROOM), "and arrive")
	check(sim.verify().is_empty(), "consistent")
	check(door_d > 0, "(lobby D's entrance was at x %d)" % door_d)


# --- 3. saves ------------------------------------------------------------------------------------

func _snapshot_people(sim: TowerSim) -> Array:
	var out := []
	var pids: Array = sim.people.keys()
	pids.sort()
	for pid: int in pids:
		var p: Person = sim.people[pid]
		out.append([pid, int(p.state), p.floor, p.x, p.leg_index])
	return out


func test_a_save_on_the_pavement_plays_on_exactly_as_if_never_saved() -> void:
	var sim := _sim()
	_to(sim, 1, 11, 30)
	var walker: Array = [null]
	check(_until(sim, 4 * 3600, func() -> bool:
		walker[0] = _someone_on_street(sim, func(p: Person) -> bool: return not sim.network.is_walkable(p.floor, p.x))
		return walker[0] != null), "someone is on the open pavement between the buildings")
	if walker[0] == null:
		return
	var pid: int = (walker[0] as Person).id
	var text := SaveCodec.encode(state, 1, sim)
	check_eq(int(JSON.parse_string(text)["schema_version"]), SaveCodec.STREET_VERSION, "written as format 17")
	var res := SaveCodec.decode(text, rules)
	check(res.ok and res.sim != null, "loads: %s" % res.error)
	if res.sim == null:
		return
	var q: Person = res.sim.people.get(pid)
	check(q != null and res.sim.on_street(q) and q.x == (walker[0] as Person).x, "they are on the pavement in the loaded game too")
	var a := []
	var b := []
	for i in 3600:
		sim.tick()
		res.sim.tick()
		if i % 60 == 59:
			a.append(_snapshot_people(sim))
			b.append(_snapshot_people(res.sim))
	check_eq(JSON.stringify(b), JSON.stringify(a), "everyone in the same place, minute by minute, for an hour")
	check_eq(SaveCodec.encode(res.sim.state, 1, res.sim).sha256_text(), SaveCodec.encode(state, 1, sim).sha256_text(), "the same end state")
	check(sim.verify().is_empty() and res.sim.verify().is_empty(), "both consistent")


func test_two_buildings_save_as_format_17_and_one_building_as_before() -> void:
	var sim := _sim()
	check_eq(SaveCodec.version_for(state, sim), SaveCodec.STREET_VERSION, "a tower with a street: format 17")
	check_eq(SaveCodec.INTERIOR_STAIRS_VERSION, SaveCodec.STREET_VERSION + 1, "format 17 was the newest until IS1's interior stairs (18)")
	var one := _sim(false)
	check(SaveCodec.version_for(state, one) < SaveCodec.STREET_VERSION, "one building: the older format, readable by beta 5")


## A file older than format 17 is re-sealed with its version lowered (17 adds no field).
func _as_version(text: String, version: int, change: Callable = Callable()) -> String:
	var doc: Dictionary = JSON.parse_string(text)
	doc["schema_version"] = version
	if change.is_valid():
		change.call(doc)
	doc["checksum"] = SaveCodec.checksum(SaveCodec._normalize_numbers(doc["state"]))
	return JSON.stringify(doc)


func test_an_older_file_cannot_hold_a_street_leg_but_loads_without_one() -> void:
	var sim := _sim()
	_to(sim, 1, 11, 30)
	check(_until(sim, 4 * 3600, func() -> bool: return _someone_on_street(sim) != null), "someone on the street")
	var walking := SaveCodec.encode(state, 1, sim)
	var res := SaveCodec.decode(_as_version(walking, 16), rules)
	check(not res.ok, "a format 16 file with a street leg is refused: %s" % res.error)
	# The owner's case: a two-building tower saved by beta 5 (no street legs in it) loads and its
	# people then use the street.
	var night := _sim()
	_to(night, 1, 3)
	var old := _as_version(SaveCodec.encode(state, 1, night), 16)
	var loaded := SaveCodec.decode(old, rules)
	check(loaded.ok and loaded.sim != null, "a format 16 two-building tower loads: %s" % loaded.error)
	if loaded.sim == null:
		return
	state = loaded.state
	var used := _until(loaded.sim, 12 * 3600, func() -> bool: return _someone_on_street(loaded.sim) != null)
	check(used, "and its people walk between the buildings")
	check(loaded.sim.verify().is_empty(), "consistent")


func test_tampered_street_routes_are_refused() -> void:
	var sim := _sim()
	_to(sim, 1, 11, 30)
	var walker: Array = [null]
	check(_until(sim, 4 * 3600, func() -> bool:
		walker[0] = _someone_on_street(sim, func(p: Person) -> bool: return not sim.network.is_walkable(p.floor, p.x))
		return walker[0] != null), "someone on the open pavement")
	if walker[0] == null:
		return
	var pid: int = (walker[0] as Person).id
	var text := SaveCodec.encode(state, 1, sim)
	var cases := {
		"a street leg ending where there is no entrance": func(e: Array) -> void: e[11][e[7]][3] = 250,
		"a street leg naming the wrong lobby": func(e: Array) -> void: e[11][e[7]][4] = ids["E"],
		"a street leg above the ground": func(e: Array) -> void: e[11][e[7]][1] = 1,
		"off the floor on an ordinary walk": func(e: Array) -> void: e[11][e[7]][0] = int(TransportNetwork.LegKind.WALK),
	}
	for label: String in cases:
		var bad := _as_version(text, SaveCodec.STREET_VERSION, func(doc: Dictionary) -> void:
			for e: Array in doc["state"]["sim"]["people"]:
				if int(e[0]) == pid:
					(cases[label] as Callable).call(e))
		check(not SaveCodec.decode(bad, rules).ok, "refused: %s" % label)
	check(SaveCodec.decode(_as_version(text, SaveCodec.STREET_VERSION), rules).ok, "(the untouched file loads)")


func test_the_first_format_17_save_keeps_a_verified_pre_17_copy() -> void:
	var dir := ProjectSettings.globalize_path(TestCase.scratch("st1_pre17"))
	TestCase.remove_tree(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	var sim := _sim(false)
	_to(sim, 1, 3)
	var store := SaveStore.new(rules, dir)
	check(store.save_slot(1, state, sim).ok, "first save: one building")
	var first := FileAccess.get_file_as_bytes(store.slot_path(1))
	check(int(JSON.parse_string(first.get_string_from_utf8())["schema_version"]) < 17, "an older format")
	_build_plan(_right_plan())
	sim.ensure_synced()
	check(store.save_slot(1, state, sim).ok, "second save: two buildings")
	var copies := store.pre_upgrade_copies(1, SaveStore.PRE17_TAG)
	check_eq(copies.size(), 1, "one pre-17 copy")
	if copies.size() == 1:
		check_eq(FileAccess.get_file_as_bytes(copies[0]), first, "byte-identical to the older save")
	TestCase.remove_tree(dir)
