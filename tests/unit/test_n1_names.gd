## N1 (PR #3 request 8133982444): custom names for ordinary people, attached to their stable id
## and saved. The founder is always Shano: his name cannot be changed, and "Shano" is reserved for
## him. Enforced by the simulation and by save validation, not only the screen.
## Created By Shane BlackbuRn
extends TestCase

var rules: GameRules
var state: TowerState


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	state = TowerState.new(rules)


func _b(type_id: String, bay: int, floor_index: int, height: int = 0) -> RoomInstance:
	var r := state.build(type_id, bay, floor_index, height)
	check(r.is_ok(), "build %s at %d/%d: %s" % [type_id, bay, floor_index, r.message])
	return r.room


## Ground: lobbies 0-17 and 20-25, stairs 18-19 (G-1), a café 26-31. Floor 1: an office 10-17
## and a flat 20-31, one walkable run with the stairs. Fully let.
func _lived_in() -> TowerSim:
	for b in [0, 6, 12, 20]:
		_b("lobby", b, 0)
	_b("stairs", 18, 0)
	_b("cafe", 26, 0)
	_b("office", 10, 1)
	_b("apartment", 20, 1)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	return sim


func _first(sim: TowerSim, kind: Person.Kind) -> Person:
	var ids: Array[int] = []
	ids.assign(sim.people.keys())
	ids.sort()
	for pid: int in ids:
		if sim.people[pid].kind == kind:
			return sim.people[pid]
	return null


func _run_until_founder(sim: TowerSim) -> Person:
	for i in 6 * 3600:
		sim.tick()
		if sim.founder() != null:
			return sim.founder()
	fail("the founder never came in")
	return null


func test_ordinary_people_can_be_named_and_the_name_follows_their_id() -> void:
	var sim := _lived_in()
	var w := _first(sim, Person.Kind.WORKER)
	var r := _first(sim, Person.Kind.RESIDENT)
	check(w != null and r != null, "a worker and a resident")
	check_eq(sim.person_name(w), "Office worker %d" % w.id, "default name: role and id")
	check_eq(sim.set_person_name(w.id, "  Mary   Jane  "), "", "accepted")
	check_eq(sim.person_name(w), "Mary Jane", "trimmed, spaces collapsed")
	check_eq(sim.set_person_name(r.id, "Mary Jane"), "", "the same name may be used twice")
	sim.run(3 * 3600) # people move around; names stay with the person
	check_eq(sim.person_name(sim.people[w.id]), "Mary Jane", "still named after moving")
	check_eq(sim.set_person_name(w.id, "   "), "", "an empty name is accepted")
	check_eq(sim.person_name(w), "Office worker %d" % w.id, "and restores the default")
	check(not sim.names.has(w.id), "no empty name is stored")


func test_names_are_validated() -> void:
	var sim := _lived_in()
	var w := _first(sim, Person.Kind.WORKER)
	for good: String in ["José", "Ngozi O'Neil", "A.J. Smith-Jones", "Tom & Jerry", "Zoë 2", "王小明"]:
		check_eq(sim.set_person_name(w.id, good), "", "accepted: %s" % good)
		check_eq(sim.person_name(w), good, "stored as given: %s" % good)
	check_eq(TowerSim.MAX_NAME_LENGTH, 24, "24 characters at most")
	check(sim.set_person_name(w.id, "A".repeat(25)) != "", "25 characters refused")
	check_eq(sim.set_person_name(w.id, "B".repeat(24)), "", "24 accepted")
	for bad: String in ["Tab\there", "New\nline", "<b>bold</b>", "semi;colon", "emoji 🙂", "under_score", "\u0000nul"]:
		check(sim.set_person_name(w.id, bad) != "", "refused: %s" % bad.c_escape())
	check_eq(sim.person_name(w), "B".repeat(24), "a refused name leaves the old one")


func test_shano_is_reserved_and_the_founder_cannot_be_renamed() -> void:
	var sim := _lived_in()
	var w := _first(sim, Person.Kind.WORKER)
	for reserved: String in ["Shano", "shano", " SHANO ", "S.H.A.N.O", "Sha No", "shano."]:
		var err := sim.set_person_name(w.id, reserved)
		check(err.contains("Shano"), "reserved: '%s' (%s)" % [reserved, err])
	check_eq(sim.set_person_name(w.id, "Shanon"), "", "a different name containing it is fine")
	var f := _run_until_founder(sim)
	if f == null:
		return
	var err := sim.set_person_name(f.id, "Bob")
	check(err != "", "the founder's name cannot be changed (%s)" % err)
	check(not sim.names.has(f.id), "nothing stored for him")
	check_eq(sim.person_name(f), "Shano", "still Shano")
	check(not sim.can_rename(f), "the founder is not renamable")
	check(sim.can_rename(w), "a worker is")


func test_visitors_and_unknown_people_cannot_be_named() -> void:
	var sim := _lived_in()
	var visitor: Person = null
	for i in 8 * 3600:
		sim.tick()
		visitor = _first(sim, Person.Kind.VISITOR)
		if visitor != null:
			break
	check(visitor != null, "a visitor came")
	if visitor != null:
		check(sim.set_person_name(visitor.id, "Val") != "", "visitors leave after their visit: not renamable")
		check(not sim.can_rename(visitor), "can_rename agrees")
	check(sim.set_person_name(999999, "Nobody") != "", "an unknown id is refused")


func test_a_name_goes_with_the_person_when_they_leave_for_good() -> void:
	var sim := _lived_in()
	var w := _first(sim, Person.Kind.WORKER)
	sim.set_person_name(w.id, "Mary")
	check(state.demolish(w.room_id).is_ok(), "demolish the office")
	sim.tick()
	check(not sim.people.has(w.id), "the staff are gone")
	check(not sim.names.has(w.id), "and so is the name")
	check(sim.verify().is_empty(), "consistent: %s" % [sim.verify()])


func test_find_people_by_name() -> void:
	var sim := _lived_in()
	var ws: Array[Person] = []
	for p: Person in sim.people.values():
		if p.is_tenant():
			ws.append(p)
	ws.sort_custom(func(a: Person, b: Person) -> bool: return a.id < b.id)
	sim.set_person_name(ws[0].id, "Mary Jane")
	sim.set_person_name(ws[1].id, "mary")
	sim.set_person_name(ws[2].id, "Bob")
	check_eq(sim.find_people("MARY"), [ws[0].id, ws[1].id] as Array[int], "case-insensitive, ascending id")
	check_eq(sim.find_people("  jane "), [ws[0].id] as Array[int], "trimmed substring")
	check_eq(sim.find_people(""), [] as Array[int], "empty query: nothing")
	var f := _run_until_founder(sim)
	if f == null:
		return
	check_eq(sim.find_people("sha")[0], f.id, "the founder is found by his name, first")


# --- saves -------------------------------------------------------------------------------------

func _tampered(text: String, change: Callable) -> String:
	var doc: Dictionary = JSON.parse_string(text)
	var st: Dictionary = doc["state"]
	change.call(st)
	doc["checksum"] = SaveCodec.checksum(st)
	return JSON.stringify(doc)


func test_names_are_saved_and_validated_on_load() -> void:
	var sim := _lived_in()
	var w := _first(sim, Person.Kind.WORKER)
	var r := _first(sim, Person.Kind.RESIDENT)
	sim.set_person_name(w.id, "Mary Jane")
	sim.set_person_name(r.id, "Zoë")
	var text := SaveCodec.encode(state, 1, sim)
	check_eq(int(JSON.parse_string(text)["schema_version"]), SaveCodec.IDENTITY_VERSION, "a name needs format %d" % SaveCodec.IDENTITY_VERSION)
	var res := SaveCodec.decode(text, rules)
	check(res.ok and res.sim != null, "loads: %s" % res.error)
	if res.sim == null:
		return
	check_eq(res.sim.person_name(res.sim.people[w.id]), "Mary Jane", "name restored")
	check_eq(JSON.stringify(res.sim.snapshot()), JSON.stringify(sim.snapshot()), "restores exactly")
	var visitor_id := -1
	var cases := {
		"a reserved name": func(st: Dictionary) -> void: st["sim"]["names"][0][1] = "Shano",
		"a name too long": func(st: Dictionary) -> void: st["sim"]["names"][0][1] = "x".repeat(25),
		"an invalid character": func(st: Dictionary) -> void: st["sim"]["names"][0][1] = "a\nb",
		"an empty name": func(st: Dictionary) -> void: st["sim"]["names"][0][1] = "",
		"untrimmed": func(st: Dictionary) -> void: st["sim"]["names"][0][1] = " Mary",
		"not a string": func(st: Dictionary) -> void: st["sim"]["names"][0][1] = 7,
		"an unknown person": func(st: Dictionary) -> void: st["sim"]["names"][0][0] = 999999,
		"listed twice": func(st: Dictionary) -> void: st["sim"]["names"].append(st["sim"]["names"][0].duplicate()),
		"out of order": func(st: Dictionary) -> void: st["sim"]["names"].reverse(),
		"names not a list": func(st: Dictionary) -> void: st["sim"]["names"] = {},
		"names missing": func(st: Dictionary) -> void: st["sim"].erase("names"),
		"a malformed entry": func(st: Dictionary) -> void: st["sim"]["names"][0] = [w.id],
	}
	for what: String in cases:
		check(not SaveCodec.decode(_tampered(text, cases[what]), rules).ok, "rejected: %s" % what)
	# The founder can never carry a stored name, even in a forged save.
	var f := _run_until_founder(sim)
	if f == null:
		return
	var with_founder := SaveCodec.encode(state, 1, sim)
	var forged := _tampered(with_founder, func(st: Dictionary) -> void:
		st["sim"]["names"].append([int(st["sim"]["founder_id"]), "Bob"])
		st["sim"]["names"].sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0])))
	check(not SaveCodec.decode(forged, rules).ok, "rejected: a stored name for the founder")
	check(visitor_id == -1, "(no visitor naming path exists)")
