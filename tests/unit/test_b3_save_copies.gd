## Pre-upgrade copies for formats 10, 11 and 12 (decision 8139694408: format 11 "with backup"). The first
## time a slot is about to be overwritten by a format 10 save (the founder or a name, F1/N1), the old
## file is kept, verified, as slot_N.pre-10-K.rbsbsave; by a format 11 save (someone mid-switch
## between lifts, B3.2), as slot_N.pre-11-K.rbsbsave; by a format 12 save (a shaft zone, B3.3), as
## slot_N.pre-12-K.rbsbsave: the newest step's copy only, which the build
## before it can open. Failures change nothing. Every file here is made by the test.
## Created By Shane BlackbuRn
extends TestCase

var DIR := TestCase.scratch("test_b3_save_copies")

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


func _name_someone(sim: TowerSim) -> void:
	var ids: Array[int] = []
	ids.assign(sim.people.keys())
	ids.sort()
	check_eq(sim.set_person_name(ids[0], "Alex"), "", "named")


## Runs until somebody is mid-switch between lifts (a format 11 save).
func _until_mid_switch(sim: TowerSim) -> void:
	for i in 4 * 3600:
		sim.tick()
		if sim.has_lift_rechoices():
			return
	check(false, "someone switched lifts in the rush")


func test_the_first_format_10_save_keeps_a_verified_pre_10_copy() -> void:
	var sim := _sim()
	check(store.save_slot(1, sim.state, sim).ok, "first save")
	check_eq(_version(store.slot_path(1)), SaveCodec.ROOM_CROSSING_VERSION, "format 9")
	var old := _bytes(store.slot_path(1))
	_name_someone(sim)
	check(store.save_slot(1, sim.state, sim).ok, "save with a name")
	check_eq(_version(store.slot_path(1)), SaveCodec.IDENTITY_VERSION, "format 10")
	var copy := store.pre10_path(1)
	check(copy.ends_with("slot_1.pre-10-1.rbsbsave"), "numbered pre-10 copy: %s" % copy)
	check_eq(_bytes(copy), old, "byte for byte the format 9 save")
	check_eq(store.pre9_copies(1).size(), 0, "a 9 -> 10 step makes only the pre-10 copy")


func test_the_first_format_11_save_keeps_a_verified_pre_11_copy() -> void:
	var sim := _sim()
	_name_someone(sim)
	check(store.save_slot(1, sim.state, sim).ok, "format 10 save")
	var old := _bytes(store.slot_path(1))
	_until_mid_switch(sim)
	var w := store.save_slot(1, sim.state, sim)
	check(w.ok, "format 11 save: %s" % w.error)
	check_eq(_version(store.slot_path(1)), SaveCodec.LIFT_CHOICE_VERSION, "format 11")
	var copy := store.pre11_path(1)
	check(copy.ends_with("slot_1.pre-11-1.rbsbsave"), "numbered pre-11 copy: %s" % copy)
	check_eq(_bytes(copy), old, "byte for byte the format 10 save")
	check(SaveCodec.decode(FileAccess.get_file_as_string(copy), rules).ok, "and it still loads")
	check(store.save_slot(1, sim.state, sim).ok, "another format 11 save")
	check_eq(store.pre11_copies(1).size(), 1, "no further copy while it stays format 11")
	for i in 12: # an hour of the rush, saving every five minutes, mid-switch or not
		sim.run(300)
		check(store.save_slot(1, sim.state, sim).ok, "save %d" % i)
		check_eq(_version(store.slot_path(1)), SaveCodec.LIFT_CHOICE_VERSION, "save %d stays format 11" % i)
	check_eq(store.pre11_copies(1).size(), 1, "still one pre-11 copy: copies cannot pile up")


func test_a_9_to_11_step_makes_only_the_pre_11_copy() -> void:
	var sim := _sim()
	check(store.save_slot(1, sim.state, sim).ok, "format 9")
	var old := _bytes(store.slot_path(1))
	_until_mid_switch(sim)
	check(store.save_slot(1, sim.state, sim).ok, "straight to format 11")
	check_eq(store.pre11_copies(1).size(), 1, "one pre-11 copy")
	check_eq(_bytes(store.pre11_path(1)), old, "holding the format 9 file")
	check_eq(store.pre10_copies(1).size() + store.pre9_copies(1).size() + store.pre_upgrade_copies(1).size(), 0,
			"and no other copy")


func test_a_failed_pre_11_copy_leaves_the_slot_untouched() -> void:
	var sim := _sim()
	check(store.save_slot(1, sim.state, sim).ok, "format 9")
	var old := _bytes(store.slot_path(1))
	_until_mid_switch(sim)
	store.fail_pre_upgrade_copy = true
	var w := store.save_slot(1, sim.state, sim)
	check(not w.ok and w.error.contains("Nothing was changed"), "refused with a reason: %s" % w.error)
	check_eq(_bytes(store.slot_path(1)), old, "slot untouched")
	check_eq(store.pre11_copies(1).size(), 0, "no partial copy")
	check(not FileAccess.file_exists(store.temp_path(1)), "no temporary file")


func test_the_first_format_12_save_keeps_a_verified_pre_12_copy() -> void:
	var sim := _sim()
	_until_mid_switch(sim)
	check(store.save_slot(1, sim.state, sim).ok, "format 11 save")
	check_eq(_version(store.slot_path(1)), SaveCodec.LIFT_CHOICE_VERSION, "format 11")
	var old := _bytes(store.slot_path(1))
	var a := sim.state.shaft_at(9, 0)
	check(sim.state.set_floor_service(a.id, 7, false).is_ok(), "A skips floor 7")
	var w := store.save_slot(1, sim.state, sim)
	check(w.ok, "format 12 save: %s" % w.error)
	check_eq(_version(store.slot_path(1)), SaveCodec.SCHEMA_VERSION, "format 12")
	var copy := store.pre12_path(1)
	check(copy.ends_with("slot_1.pre-12-1.rbsbsave"), "numbered pre-12 copy: %s" % copy)
	check_eq(_bytes(copy), old, "byte for byte the format 11 save")
	check(SaveCodec.decode(FileAccess.get_file_as_string(copy), rules).ok, "and it still loads")
	check_eq(store.pre11_copies(1).size(), 0, "an 11 -> 12 step makes only the pre-12 copy")
	check(sim.state.set_floor_service(a.id, 7, true).is_ok(), "serve 7 again")
	for i in 3:
		check(store.save_slot(1, sim.state, sim).ok, "save %d" % i)
		check_eq(_version(store.slot_path(1)), SaveCodec.SCHEMA_VERSION, "save %d stays format 12" % i)
	check_eq(store.pre12_copies(1).size(), 1, "still one pre-12 copy")
