## Owner beta report 8146982663: custom names must survive every save format step that a named
## tower can take, through the real save store: format 10 (names), 11 (after a lift switch, B3.2)
## and 12 (after a shaft zone, B3.3). Loading a slot reads the newest file, never the older copy
## kept beside it, and that copy still opens in the build before. Every file here is made by the
## test (never anyone's real save).
## Created By Shane BlackbuRn
extends TestCase

var DIR := TestCase.scratch("test_names_formats")

var rules: GameRules
var store: SaveStore


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	_clean()
	store = SaveStore.new(rules, DIR)


func after_each() -> void:
	_clean()


func _clean() -> void:
	var d := DirAccess.open(DIR)
	if d == null:
		return
	for f: String in d.get_files():
		d.remove(f)
	DirAccess.remove_absolute(DIR)


func _bytes(path: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(path)


func _version(path: String) -> int:
	return int((JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary)["schema_version"])


## Two shafts standing in the lobby and passing through offices on floors 1-5 (format 9 with
## nobody named).
func _sim() -> TowerSim:
	var state := TowerState.new(rules)
	for b in range(0, 48, 6):
		check(state.build("lobby", b, 0).is_ok(), "lobby %d" % b)
	check(state.build("lift", 9, 0, 10).is_ok(), "shaft A")
	check(state.build("lift", 33, 0, 10).is_ok(), "shaft B")
	for f in range(1, 6):
		for b in range(0, 48, 8):
			check(state.build("office", b, f).is_ok(), "office %d/%d" % [b, f])
	var sim := TowerSim.new(state)
	sim.founder_visits = false
	sim.stage_full_occupancy()
	return sim


## Runs until somebody is mid-switch between lifts (a format 11 save).
func _until_mid_switch(sim: TowerSim) -> void:
	for i in 4 * 3600:
		sim.tick()
		if sim.has_lift_rechoices():
			return
	check(false, "someone switched lifts in the rush")


func _name_three(sim: TowerSim) -> Dictionary:
	var ids: Array[int] = []
	ids.assign(sim.people.keys())
	ids.sort()
	var out := {}
	for pid: int in ids:
		if out.size() < 3 and sim.people[pid].is_tenant():
			out[pid] = ["Ross", "Sam", "Michele"][out.size()]
	for pid: int in out:
		check_eq(sim.set_person_name(pid, out[pid]), "", "named %s" % out[pid])
	return out


func _check_names(loaded: SaveStore.LoadResult, expect: Dictionary, what: String) -> void:
	if not check(loaded.ok and loaded.sim != null, "%s: loads (%s)" % [what, loaded.error]):
		return
	for pid: int in expect:
		var p: Person = loaded.sim.people.get(pid)
		check(p != null and loaded.sim.person_name(p) == expect[pid], "%s: person %d is %s" % [what, pid, expect[pid]])
		check(loaded.sim.find_people(String(expect[pid]).to_lower()).has(pid), "%s: Find finds %s" % [what, expect[pid]])


func test_names_survive_format_10_then_11_then_12_in_one_slot() -> void:
	var sim := _sim()
	check(store.save_slot(1, sim.state, sim).ok, "a format 9 save first (nobody named)")
	check_eq(_version(store.slot_path(1)), SaveCodec.ROOM_CROSSING_VERSION, "format 9")
	var expect := _name_three(sim)
	check(store.save_slot(1, sim.state, sim).ok, "saved with names")
	check_eq(_version(store.slot_path(1)), SaveCodec.IDENTITY_VERSION, "names make it format 10")
	_check_names(store.load_slot(1), expect, "format 10")
	_until_mid_switch(sim)
	check(store.save_slot(1, sim.state, sim).ok, "saved mid-switch")
	check_eq(_version(store.slot_path(1)), SaveCodec.LIFT_CHOICE_VERSION, "a lift switch makes it format 11")
	_check_names(store.load_slot(1), expect, "format 11")
	var shaft := sim.state.shaft_at(9, 0)
	check(sim.state.set_floor_service(shaft.id, 3, false).is_ok(), "shaft A passes floor 3")
	sim.sync()
	check(store.save_slot(1, sim.state, sim).ok, "saved zoned")
	check_eq(_version(store.slot_path(1)), SaveCodec.SCHEMA_VERSION, "a zone makes it format 12")
	_check_names(store.load_slot(1), expect, "format 12")
	# The copies: pre-10 (no names: it was saved before they were given), pre-11 and pre-12 (with
	# them). Each opens; loading the slot never picks one of them.
	check(store.pre12_copies(1).size() == 1, "one pre-12 copy")
	var pre12 := SaveCodec.decode(FileAccess.get_file_as_string(store.pre12_copies(1)[0]), rules)
	check(pre12.ok and pre12.sim != null and pre12.sim.names.size() == 3, "the pre-12 copy (format 11) holds the three names")
	_check_names(store.load_slot(1, true), expect, "the .bak (format 11)")


func test_a_named_tower_reloaded_again_and_again_keeps_its_names() -> void:
	var sim := _sim()
	var expect := _name_three(sim)
	var state := sim.state
	for round in 6:
		check(store.save_slot(2, state, sim).ok, "round %d: saved" % round)
		var loaded := store.load_slot(2)
		_check_names(loaded, expect, "round %d" % round)
		if not loaded.ok:
			return
		state = loaded.state
		sim = loaded.sim
		sim.run(4 * 3600) # morning, day, evening and night in turn
