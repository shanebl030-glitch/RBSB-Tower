## Hotfix (James 8293104018, owner playtest): after cafés that served visitors or lunch guests today
## were demolished, saving was refused until midnight ("The daily accounts list visitors for a room
## that takes none."), and the demolished cafés' takings for the day were silently dropped at close.
## A café's takings belong to the day it earned them, whatever happens to the café afterwards.
## Created By Shane BlackbuRn
extends TestCase

const Rush := preload("res://tools/b3_rush.gd")


func _tower(rules: GameRules) -> TowerSim:
	var state: TowerState = Rush.build(rules, [16] as Array[int])
	var sim := TowerSim.new(state)
	sim.founder_visits = false
	sim.stage_full_occupancy()
	return sim


func _to(sim: TowerSim, hour: float) -> void:
	var day := SimClock.SECONDS_PER_DAY
	sim.run(posmod(int(hour * 3600.0) - sim.now() % day, day))


## The café that served the most lunch guests today, then the one (another) that served the most
## visitors, so both kinds of takings are covered.
func _served_cafes(sim: TowerSim) -> Array[int]:
	var out: Array[int] = []
	for m: Dictionary in [sim.book.lunch_visits, sim.book.visits]:
		var best := -1
		for id: int in m:
			if not out.has(id) and (best == -1 or m[id] > m[best] or (m[id] == m[best] and id < best)):
				best = id
		if best != -1:
			out.append(best)
	return out


## Demolishes room `id` as the game does, through the history, first clearing whatever rests on it
## (top down, as a player must), then lets the simulation catch up. Returns the rooms removed.
func _demolish(sim: TowerSim, history: ConstructionHistory, id: int) -> Array[int]:
	var gone: Array[int] = []
	_demolish_column(sim.state, history, id, gone)
	sim.run(1)
	return gone


func _demolish_column(state: TowerState, history: ConstructionHistory, id: int, gone: Array[int]) -> void:
	var room := state.get_room(id)
	if room == null:
		return
	for above: RoomInstance in state.rooms_supported_by(room):
		_demolish_column(state, history, above.id, gone)
	var r := history.demolish(state, id)
	check(r.is_ok(), "room %d demolished: %s" % [id, r.message])
	if r.is_ok():
		gone.append(id)


## Each café's takings today by id: [visitors, lunch guests].
func _by_cafe(sim: TowerSim) -> Dictionary:
	var out := {}
	for id: int in sim.book.visits:
		out[id] = [sim.book.visits[id], 0]
	for id: int in sim.book.lunch_visits:
		out[id] = [out.get(id, [0, 0])[0], sim.book.lunch_visits[id]]
	return out


func _takings(sim: TowerSim) -> Vector2i:
	var v := 0
	var l := 0
	for n: int in sim.book.visits.values():
		v += n
	for n: int in sim.book.lunch_visits.values():
		l += n
	return Vector2i(v, l) + sim.book.closed_takings_count()


func _reload(sim: TowerSim, rules: GameRules) -> TowerSim:
	var res := SaveCodec.decode(SaveCodec.encode(sim.state, 1, sim), rules)
	check(res.ok and res.sim != null, "the save verifies and loads: %s" % res.error)
	if res.sim != null:
		res.sim.founder_visits = false
	return res.sim


func test_saving_after_demolishing_two_serving_cafes_works_and_reloads_the_same_day() -> void:
	var rules := shipped_rules()
	var sim := _tower(rules)
	var history := ConstructionHistory.new()
	_to(sim, 18.5)
	var cafes := _served_cafes(sim)
	check(cafes.size() >= 2, "one café served lunch guests and another visitors by 18:30 (%d)" % cafes.size())
	if cafes.size() < 2:
		return
	var before := _takings(sim)
	for id in cafes.slice(0, 2):
		_demolish(sim, history, id)
		check(sim.state.get_room(id) == null, "café %d is gone" % id)
	check(sim.book.has_closed(), "the gone cafés' takings are set aside for the close")
	check_eq(_takings(sim), before, "the day's visitors and lunch guests are all still counted")
	var back := _reload(sim, rules)
	if back == null:
		return
	check_eq(_takings(back), before, "the loaded game counts the same visitors and lunch guests")
	check_eq(SaveCodec.encode(back.state, 1, back), SaveCodec.encode(sim.state, 1, sim), "the reload is exact")


func test_the_demolished_cafes_takings_are_paid_at_close_and_the_loaded_game_plays_on_the_same() -> void:
	var rules := shipped_rules()
	var sim := _tower(rules)
	var history := ConstructionHistory.new()
	_to(sim, 18.5)
	var cafes := _served_cafes(sim)
	if cafes.size() < 2:
		check(false, "two serving cafés")
		return
	var rev := rules.get_type("cafe").revenue_per_guest
	var before := _by_cafe(sim)
	var gone: Array[int] = []
	for id in cafes.slice(0, 2):
		gone.append_array(_demolish(sim, history, id))
	var earned := 0
	var guests := Vector2i.ZERO
	for id: int in gone:
		if before.has(id):
			guests += Vector2i(before[id][0], before[id][1])
			earned += (before[id][0] + before[id][1]) * rev
	check(guests.x > 0 and guests.y > 0, "the gone cafés had served visitors and lunch guests (%s)" % guests)
	check_eq(sim.book.closed_takings_count(), guests, "all of it is set aside for the close")
	var back := _reload(sim, rules)
	if back == null:
		return
	for s: TowerSim in [sim, back]:
		_to(s, 0.25) # past midnight: the day closes
	var ra := sim.book.last_report()
	var rb := back.book.last_report()
	check_eq(rb, ra, "the same day report, saved or not")
	check(int((ra["income"] as Dictionary).get("cafe", 0)) >= earned,
			"the café income includes the demolished cafés' %d earned (%s)" % [earned, str(ra["income"])])
	check(int(ra["visitors"]) >= guests.x and int(ra["lunch_guests"]) >= guests.y, "their guests are in the day's counts")
	check_eq(sim.book.closed_takings_count(), Vector2i.ZERO, "the new day starts with nothing carried")
	check_eq(SaveCodec.encode(back.state, 1, back), SaveCodec.encode(sim.state, 1, sim), "both games are in the same state")


func test_undoing_the_demolition_gives_the_cafe_back_its_takings_and_redo_removes_them_again() -> void:
	var rules := shipped_rules()
	var sim := _tower(rules)
	var history := ConstructionHistory.new()
	_to(sim, 18.5)
	var cafes := _served_cafes(sim)
	if cafes.is_empty():
		check(false, "a serving café")
		return
	var id := cafes[0]
	var v: int = sim.book.visits.get(id, 0)
	var l: int = sim.book.lunch_visits.get(id, 0)
	_demolish(sim, history, id)
	check(not sim.book.visits.has(id) and not sim.book.lunch_visits.has(id), "the gone café has no entry under its id")
	check(sim.book.closed.has(id), "its takings are set aside")
	_reload(sim, rules)
	check(history.undo(sim.state).is_ok(), "undo")
	sim.run(1)
	check(sim.state.get_room(id) != null, "the café is back")
	check(sim.book.visits.get(id, 0) >= v and sim.book.lunch_visits.get(id, 0) >= l, "with its takings under its own id again")
	check(not sim.book.closed.has(id), "nothing is left set aside for it")
	_reload(sim, rules)
	check(history.redo(sim.state).is_ok(), "redo")
	sim.run(1)
	check(not sim.book.visits.has(id) and not sim.book.lunch_visits.has(id), "redo removes it again")
	check(sim.book.closed.has(id) and int(sim.book.closed[id][1]) >= v and int(sim.book.closed[id][2]) >= l,
			"and sets its takings aside again")
	_reload(sim, rules)


func test_a_save_still_refuses_takings_for_a_room_that_never_existed() -> void:
	var rules := shipped_rules()
	var sim := _tower(rules)
	_to(sim, 18.5)
	var text := SaveCodec.encode(sim.state, 1, sim)
	var data: Dictionary = JSON.parse_string(text)
	var book: Dictionary = data["state"]["sim"]["book"]
	(book["visits"] as Array).append([sim.state.next_id() + 5, 3])
	data["checksum"] = SaveCodec.checksum(data["state"]) # re-sealed: only the validation may refuse it
	var res := SaveCodec.decode(JSON.stringify(data), rules)
	check(not res.ok, "refused: %s" % res.error)


func _doc(sim: TowerSim) -> Dictionary:
	return JSON.parse_string(SaveCodec.encode(sim.state, 1, sim))


func _resealed(data: Dictionary, rules: GameRules) -> SaveCodec.DecodeResult:
	data["checksum"] = SaveCodec.checksum(data["state"]) # re-sealed: only the validation may refuse it
	return SaveCodec.decode(JSON.stringify(data), rules)


func test_format_19_is_written_only_while_a_gone_cafes_takings_wait_for_the_close() -> void:
	var rules := shipped_rules()
	var sim := _tower(rules)
	var history := ConstructionHistory.new()
	_to(sim, 18.5)
	var plain := int(_doc(sim)["schema_version"])
	check(plain < SaveCodec.CLOSED_TAKINGS_VERSION, "before any demolition the save keeps its format (%d)" % plain)
	check(not (_doc(sim)["state"]["sim"]["book"] as Dictionary).has("closed"), "with no closed-café record")
	_demolish(sim, history, _served_cafes(sim)[0])
	var d := _doc(sim)
	check_eq(int(d["schema_version"]), SaveCodec.CLOSED_TAKINGS_VERSION, "format 19 while the takings wait")
	var entry: Array = d["state"]["sim"]["book"]["closed"][0]
	check_eq(entry.size(), 4, "each record is [room id, type, visitors, lunch guests]: %s" % str(entry))
	_to(sim, 0.25)
	check_eq(int(_doc(sim)["schema_version"]), plain, "after the close the save is back in its own format")


func test_malformed_closed_cafe_records_are_refused() -> void:
	var rules := shipped_rules()
	var sim := _tower(rules)
	var history := ConstructionHistory.new()
	_to(sim, 18.5)
	var live_cafe := -1
	for id: int in sim.book.visits:
		live_cafe = id
		break
	_demolish(sim, history, _served_cafes(sim)[0])
	var good := _doc(sim)
	check(_resealed(good.duplicate(true), rules).ok, "the untouched re-sealed save loads")
	var cases := {
		"a room that is still standing": func(b: Dictionary) -> void: b["closed"][0][0] = live_cafe,
		"an id never issued": func(b: Dictionary) -> void: b["closed"][0][0] = sim.state.next_id() + 3,
		"a type that takes no visitors": func(b: Dictionary) -> void: b["closed"][0][1] = "office",
		"an unknown type": func(b: Dictionary) -> void: b["closed"][0][1] = "casino",
		"nothing earned": func(b: Dictionary) -> void: b["closed"][0][2] = 0; b["closed"][0][3] = 0,
		"a negative count": func(b: Dictionary) -> void: b["closed"][0][2] = -1,
		"a short record": func(b: Dictionary) -> void: (b["closed"][0] as Array).resize(3),
		"a repeated id": func(b: Dictionary) -> void: (b["closed"] as Array).append((b["closed"][0] as Array).duplicate()),
		"an empty list in format 19": func(b: Dictionary) -> void: (b["closed"] as Array).clear(),
		"no list in format 19": func(b: Dictionary) -> void: b.erase("closed"),
	}
	for what: String in cases:
		var data := good.duplicate(true)
		(cases[what] as Callable).call(data["state"]["sim"]["book"])
		var res := _resealed(data, rules)
		check(not res.ok, "refused, %s: %s" % [what, res.error])
	var old := good.duplicate(true)
	old["schema_version"] = SaveCodec.CLOSED_TAKINGS_VERSION - 1
	check(not _resealed(old, rules).ok, "refused: a format 18 file holding the record")


func test_the_slot_keeps_a_pre19_copy_and_the_previous_save_survives_a_refusal() -> void:
	var rules := shipped_rules()
	var dir := ProjectSettings.globalize_path(TestCase.scratch("cafe_pre19"))
	TestCase.remove_tree(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	var sim := _tower(rules)
	var history := ConstructionHistory.new()
	_to(sim, 18.5)
	var store := SaveStore.new(rules, dir)
	check(store.save_slot(1, sim.state, sim).ok, "the day's save before any demolition")
	var first := FileAccess.get_file_as_bytes(store.slot_path(1))
	_demolish(sim, history, _served_cafes(sim)[0])
	var res := store.save_slot(1, sim.state, sim)
	check(res.ok, "saving right after the demolition works: %s" % res.error)
	check_eq(int(JSON.parse_string(FileAccess.get_file_as_string(store.slot_path(1)))["schema_version"]),
			SaveCodec.CLOSED_TAKINGS_VERSION, "as format 19")
	var copies := store.pre_upgrade_copies(1, SaveStore.PRE19_TAG)
	check_eq(copies.size(), 1, "one pre-19 copy")
	if copies.size() == 1:
		check_eq(FileAccess.get_file_as_bytes(copies[0]), first, "byte-identical to the earlier save")
	var loaded := store.load_slot(1)
	check(loaded.ok and loaded.sim != null and loaded.sim.book.has_closed(), "the slot loads with the takings set aside")
	_to(sim, 0.25)
	check(store.save_slot(1, sim.state, sim).ok, "saved after the close")
	check(int(JSON.parse_string(FileAccess.get_file_as_string(store.slot_path(1)))["schema_version"]) < SaveCodec.CLOSED_TAKINGS_VERSION,
			"back in its own format")
	TestCase.remove_tree(dir)


## James 8296104020: a checksum-valid file declaring format 19 with no simulation block at all must not
## slip past the closed-takings rule as a layout-only save (format 19 is only ever written with one).
## Older layout-only saves stay legitimate.
func test_a_format_19_file_without_a_simulation_is_refused_and_older_layout_only_saves_still_load() -> void:
	var rules := shipped_rules()
	var sim := _tower(rules)
	var history := ConstructionHistory.new()
	_to(sim, 18.5)
	_demolish(sim, history, _served_cafes(sim)[0])
	var good := _doc(sim)
	check_eq(int(good["schema_version"]), SaveCodec.CLOSED_TAKINGS_VERSION, "a format 19 save")
	for how: String in ["removed", "null"]:
		var data := good.duplicate(true)
		if how == "removed":
			(data["state"] as Dictionary).erase("sim")
		else:
			data["state"]["sim"] = null
		var res := _resealed(data, rules)
		check(not res.ok, "refused, format 19 with its simulation %s: %s" % [how, res.error])
	var plain := JSON.parse_string(SaveCodec.encode(sim.state, 1)) as Dictionary # layout only, no sim
	check(int(plain["schema_version"]) < SaveCodec.CLOSED_TAKINGS_VERSION, "a layout-only save keeps an older format")
	check(not (plain["state"] as Dictionary).has("sim"), "with no simulation block")
	var loaded := SaveCodec.decode(JSON.stringify(plain), rules)
	check(loaded.ok and loaded.sim == null, "and still loads: %s" % loaded.error)
