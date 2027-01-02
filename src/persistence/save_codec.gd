## Converts TowerState to and from the versioned save format, with strict validation.
##
## File layout (UTF-8 JSON):
## {
##   "format": "rbsb-tower-save",
##   "schema_version": 5,
##   "game_version": "0.2.0",
##   "saved_at_unix": 1766000000,
##   "state": { "balance": int, "total_spent": int, "total_refunded": int,
##              "total_income": int, "total_expenses": int, "next_room_id": int,
##              "clock_seconds": int,
##              "plot": {"width_bays": int, "floors": int, "basement_floors": int},
##              "rooms": [ {"id": int, "type": String, "bay": int, "floor": int,
##                          "height": int (only for stairs/lift shafts; lowest storey in "floor"),
##                          "skip": [int] (format 12, lift shafts that pass floors only)} ],
##              "sim": { TowerSim.snapshot(): people, routes, queues, lift cars, occupancy
##                       and the daily accounts } (optional) },
##   "checksum": "<sha256 of the canonical state JSON>"
## }
##
## Decoding never trusts the file: every field is type- and range-checked, every room is
## re-placed through TowerState's placement rules, the money ledger is cross-checked, and
## the checksum detects truncation or tampering. A failed decode returns no state at all.
##
## Schema history: 1 = v0.1.0 (construction only). 2 = v0.2.0 (adds basements, the game clock
## and the operating income/expense ledger). 3 = adds the optional people and lift simulation
## ("sim", validated by SimRestore; absent = the simulation starts afresh). 4 = the simulation also
## records which units are let and the daily accounts (today's figures and closed days). Older saves are upgraded one version at a time;
## each step first verifies the old file's own checksum, so a damaged old save is never
## "repaired" into a valid-looking new one. 8 (U3) = a lift shaft may stand inside a lobby (shared
## cells). The writer uses 8 only while the tower has such a shaft and 7 otherwise, so a tower
## without one stays loadable by the previous release; the file's own version is kept through
## validation, and a file declaring 7 or older can never hold a shared cell.
class_name SaveCodec
extends RefCounted

const FORMAT_ID := "rbsb-tower-save"
## The newest format this version reads.
const SCHEMA_VERSION := 19
## Hotfix (James 8293104018): today's accounts hold takings of a café demolished today ("closed" in
## the book). Written only until that day closes; every other save stays in its older format.
const CLOSED_TAKINGS_VERSION := 19
## IS1: a stair flight passes through a room (older builds would misread the shared cells).
const INTERIOR_STAIRS_VERSION := 18
## ST1: a tower with a street between separate buildings (routes may hold STREET legs).
const STREET_VERSION := 17
## L1: office workers' lunch breaks ("lunches" and the lunch takings).
const LUNCH_VERSION := 16
## M3: a tower with the founder's Manager's Office (a room type older builds do not know).
const MANAGER_OFFICE_VERSION := 15
## M1-T: the founder's circuit counter ("stops" in "founder_day").
const CIRCUIT_VERSION := 14
## Written once the founder has had a task in his manager day (M1), kept for good.
const OUTING_VERSION := 13
## Written once a lift shaft has been zoned (B3.3), kept for good, before the founder's day.
const ZONING_VERSION := 12
## Written once someone has switched lifts at a landing and no shaft has been zoned (B3.2).
const LIFT_CHOICE_VERSION := 11
## Written once the simulation holds the founder or a name, and nobody is mid-switch (F1/N1).
const IDENTITY_VERSION := 10
## Written while a lift shaft passes through a room other than a lobby (U4).
const ROOM_CROSSING_VERSION := 9
## Written whenever the tower has no shaft inside a lobby (readable by the previous release).
const PLAIN_SCHEMA_VERSION := 7
## Written while a shaft stands in a lobby but crosses no other room (U3).
const LOBBY_LAYER_VERSION := 8
## Format 9 (U4) adds, to the state: "lift_gap_bays" (the spacing in force when written) and
## "legacy_close_pairs" (grandfathered close shafts, [a < b, first floor, last floor], sorted).
## Format 10 (F1/N1, PR #3) adds, to the simulation: "founder_id" (the founder's person id, 0 =
## not met yet) and "names" ([person id, name], ascending). Written only once the founder has
## visited or someone has a name; otherwise the older formats are written as before.
## Format 11 (B3.2, PR #3) adds, to the simulation: "lift_rechosen" (ascending ids of people who
## re-chose their route at a lift landing and are on the way to the new lift; may be empty).
## Written from the first such switch on, for good; before it, the older formats as before.
## Format 12 (B3.3, PR #3) adds, to a lift shaft's room entry: "skip" (the floors it passes
## without stopping, ascending; never its bottom, its top or the ground floor; only present when
## non-empty). Written from the first zone set on, for good. Format 11 shipped in the private
## B3.2 beta, which must refuse a zoned tower rather than load it with every floor served, so
## zoning takes the next format (a recorded deviation from the proposal's "format 11").
## Format 13 (M1, PR #3) adds, to the simulation: "outings" ([person id, task, room id, goal x,
## dwell end, reason, dwell, [detail]], ascending; only the founder has one) and "founder_day"
## (his desk, the day's breaks, his last target, remembered visits and cooldowns). Written from
## his first task on, for good; before it, the older formats as before.
## Format 14 (M1-T, PR #3) adds, to "founder_day": "stops" (the stops left on the circuit under
## way, 0 to 4). Written whenever format 13 would have been.
## Format 15 (M3, PR #3) adds no field: it may hold the founder's Manager's Office, a room type an
## M1-T build does not know (it then says the save is from a newer version). Written only while one
## stands; otherwise the older formats as before.
## Format 16 (L1, PR #3) adds, to the simulation: "lunches" ({"day", "done": worker ids whose lunch
## is over today, "active": [person id, café id, phase, until, length, eaten, rechosen, why]}),
## to "book": "lunch_visits" ([café id, lunch guests served today]), and to each day report:
## "lunch_guests" and "lunch_income". Written from the first lunch break on, for good; before it,
## the older formats as before (an older file's days had no lunch guests: 0 is supplied).
## Format 17 (ST1, PR #3) adds no field: a route leg may be a STREET leg (kind 3), between the
## ground-floor entrances of separate buildings. Written while the tower has a street (entrances on
## two or more separate stretches of ground floor), whether or not anyone is out on it, so a save
## does not change format with the time of day; otherwise the older formats as before. A file
## older than 17 may hold no STREET leg (refused by its own version).
const MAX_FILE_BYTES := 4 * 1024 * 1024
const MAX_ROOMS := 10000
## More than any shaft's span can hold (format 12 "skip").
const MAX_SKIP := 64
## Upper bound on the stored clock (about 27,000 years of game time); rejects absurd values.
const MAX_CLOCK_SECONDS := 1_000_000 * SimClock.SECONDS_PER_DAY

## Migrations from older schema versions: version -> Callable(doc: Dictionary, rules: GameRules)
## returning the upgraded Dictionary, or a String explaining why it cannot be upgraded.
## Each migration upgrades by exactly one version.
static var migrations: Dictionary[int, Callable] = {1: _migrate_1_to_2, 2: _migrate_2_to_3, 3: _migrate_3_to_4, 4: _migrate_4_to_5, 5: _migrate_5_to_6, 6: _migrate_6_to_7, 7: _migrate_7_to_8, 8: _migrate_8_to_9, 9: _migrate_9_to_10, 10: _migrate_10_to_11,
		11: _migrate_11_to_12, 12: _migrate_12_to_13, 13: _migrate_13_to_14, 14: _migrate_14_to_15, 15: _migrate_15_to_16,
		16: _migrate_16_to_17, 17: _migrate_17_to_18, 18: _migrate_18_to_19}


class DecodeResult:
	var ok: bool = false
	var error: String = ""
	var state: TowerState = null
	## The restored simulation, or null when the save holds none (start it afresh).
	var sim: TowerSim = null
	var saved_at_unix: int = 0
	var game_version: String = ""
	## The file's own schema_version, before any upgrade.
	var schema_version: int = -1


static func encode(state: TowerState, saved_at_unix: int = -1, sim: TowerSim = null) -> String:
	if sim != null:
		assert(sim.state == state, "The simulation belongs to a different tower.")
	var version := version_for(state, sim)
	var state_dict := state_to_dict(state, version)
	if sim != null:
		var snap := sim.snapshot()
		if version < IDENTITY_VERSION:
			# No founder and no names (version_for): an older-format file never holds the keys.
			snap.erase("founder_id")
			snap.erase("names")
		if version < LIFT_CHOICE_VERSION:
			snap.erase("lift_rechosen") # nobody has switched yet (version_for), so it is empty
		if version < OUTING_VERSION:
			# The founder has had no task yet (version_for): nothing of his day is recorded.
			snap.erase("outings")
			snap.erase("founder_day")
		if version < LUNCH_VERSION:
			# Nobody has had a lunch break yet (version_for): no record, no lunch takings.
			snap.erase("lunches")
			var book: Dictionary = snap["book"]
			book.erase("lunch_visits")
			for r: Dictionary in book["history"]:
				for k: String in DayBook.LUNCH_REPORT_KEYS:
					r.erase(k)
		if version < CLOSED_TAKINGS_VERSION:
			(snap["book"] as Dictionary).erase("closed") # none today (version_for)
		state_dict["sim"] = snap
	var doc := {
		"format": FORMAT_ID,
		"schema_version": version,
		"game_version": ProjectSettings.get_setting("application/config/version", "0.0.0"),
		"saved_at_unix": saved_at_unix if saved_at_unix >= 0 else int(Time.get_unix_time_from_system()),
		"state": state_dict,
		"checksum": checksum(state_dict),
	}
	return JSON.stringify(doc, "\t", true)


## The format a save of this tower is written in: 12 once a lift shaft has been zoned (B3.3, kept
## for good), else 11 once someone has switched lifts at a landing
## (B3.2, kept for good), else 10 once the simulation holds the founder or a name (F1/N1), else 9 only while a shaft passes through a room other than a lobby (U4), 8 while
## one stands only in lobbies (U3), otherwise 7.
static func version_for(state: TowerState, sim: TowerSim = null) -> int:
	if sim != null and sim.book.has_closed():
		return CLOSED_TAKINGS_VERSION
	if state.has_stairs_crossing():
		return INTERIOR_STAIRS_VERSION
	if TransportNetwork.has_street(state):
		return STREET_VERSION
	if sim != null and sim.has_lunches():
		return LUNCH_VERSION
	if has_manager_office(state):
		return MANAGER_OFFICE_VERSION
	if sim != null and sim.has_founder_day():
		return CIRCUIT_VERSION
	if state.zoning_used:
		return ZONING_VERSION
	if sim != null and sim.has_lift_rechoices():
		return LIFT_CHOICE_VERSION
	if sim != null and sim.has_identity_records():
		return IDENTITY_VERSION
	if state.has_room_crossing():
		return ROOM_CROSSING_VERSION
	return LOBBY_LAYER_VERSION if state.has_overlap() else PLAIN_SCHEMA_VERSION


## M3: whether the tower has a room that is the founder's base (written as format 15).
static func has_manager_office(state: TowerState) -> bool:
	for r: RoomInstance in state.rooms():
		var t := state.rules.get_type(r.type_id)
		if t != null and t.founder_base:
			return true
	return false


## `version`: the format to describe the state in (-1 = the one it would be written in).
static func state_to_dict(state: TowerState, version: int = -1) -> Dictionary:
	if version < 0:
		version = version_for(state)
	var room_list: Array = [] # Untyped on purpose: mirrors what the JSON parser produces.
	for r: RoomInstance in state.rooms():
		var entry := {"id": r.id, "type": r.type_id, "bay": r.bay, "floor": r.floor_index}
		if r.height != 1:
			entry["height"] = r.height # stairs and lift shafts; omitted for one-storey rooms
		if not r.skip.is_empty() and version >= ZONING_VERSION:
			entry["skip"] = Array(r.skip) # B3.3: zoned shafts only (format 12)
		room_list.append(entry)
	return {
		"balance": state.balance,
		"total_spent": state.total_spent,
		"total_refunded": state.total_refunded,
		"total_income": state.total_income,
		"total_expenses": state.total_expenses,
		"next_room_id": state.next_id(),
		"clock_seconds": state.clock.seconds,
		"plot": {"width_bays": state.rules.plot_width, "floors": state.rules.floor_count,
			"basement_floors": state.rules.basement_floors},
		"rooms": room_list,
	}.merged({"lift_gap_bays": state.rules.lift_min_gap_bays, "legacy_close_pairs": state.close_pairs()} if version >= ROOM_CROSSING_VERSION else {})


## SHA-256 of the canonical state: keys sorted, rooms ordered by (floor, bay, id), so the value
## does not depend on dictionary or list ordering.
static func checksum(state_dict: Dictionary) -> String:
	var canonical: Dictionary = _normalize_numbers(state_dict)
	if typeof(canonical.get("rooms", null)) == TYPE_ARRAY:
		var list: Array = canonical["rooms"]
		list.sort_custom(func(a: Variant, b: Variant) -> bool:
			if typeof(a) != TYPE_DICTIONARY or typeof(b) != TYPE_DICTIONARY:
				return false
			var fa: Variant = a.get("floor", 0)
			var fb: Variant = b.get("floor", 0)
			if fa != fb:
				return str(fa) < str(fb) if typeof(fa) != typeof(fb) else fa < fb
			var ba: Variant = a.get("bay", 0)
			var bb: Variant = b.get("bay", 0)
			if ba != bb:
				return str(ba) < str(bb) if typeof(ba) != typeof(bb) else ba < bb
			# U3: a shaft and a lobby can share their first cell; the id decides (unique, and no
			# two rooms shared a first cell before, so older checksums are unchanged).
			var ia: Variant = a.get("id", 0)
			var ib: Variant = b.get("id", 0)
			return str(ia) < str(ib) if typeof(ia) != typeof(ib) else ia < ib)
	return JSON.stringify(canonical, "", true).sha256_text()


## Deep copy in which integral floats (as produced by the JSON parser) become ints, so a
## parsed document and the in-memory original hash identically.
static func _normalize_numbers(value: Variant) -> Variant:
	match typeof(value):
		TYPE_FLOAT:
			var as_int := JsonInt.to_int(value)
			return as_int.value if as_int.ok else value
		TYPE_DICTIONARY:
			var d: Dictionary = {}
			for k: Variant in value:
				d[k] = _normalize_numbers(value[k])
			return d
		TYPE_ARRAY:
			var a: Array = []
			for item: Variant in value:
				a.append(_normalize_numbers(item))
			return a
	return value


static func decode(text: String, rules: GameRules) -> DecodeResult:
	var out := DecodeResult.new()
	if text.is_empty():
		return _fail(out, "The save file is empty.")
	if text.length() > MAX_FILE_BYTES:
		return _fail(out, "The save file is too large to be a valid save.")
	var json := JSON.new()
	if json.parse(text) != OK:
		return _fail(out, "The save file is damaged or incomplete (JSON error at line %d)." % json.get_error_line())
	if typeof(json.data) != TYPE_DICTIONARY:
		return _fail(out, "The save file has an invalid structure.")
	var doc: Dictionary = json.data
	if doc.get("format", "") != FORMAT_ID:
		return _fail(out, "This is not an RBSB-Tower save file.")
	var version := JsonInt.to_int(doc.get("schema_version", null))
	if not version.ok or version.value < 0:
		return _fail(out, "The save file has no valid schema version.")
	if version.value > SCHEMA_VERSION:
		return _fail(out, "This save was made by a newer version of RBSB-Tower (save format %d; this version supports up to %d)." % [version.value, SCHEMA_VERSION])
	out.schema_version = version.value # the file's own version, kept through validation
	var migrated: Variant = _migrate(doc, version.value, rules)
	if migrated is String:
		return _fail(out, migrated)
	doc = migrated
	if typeof(doc.get("state", null)) != TYPE_DICTIONARY:
		return _fail(out, "The save file has no game state.")
	if typeof(doc.get("checksum", null)) != TYPE_STRING:
		return _fail(out, "The save file has no checksum.")
	var saved_at := JsonInt.to_int(doc.get("saved_at_unix", 0))
	out.saved_at_unix = saved_at.value if saved_at.ok else 0
	out.game_version = str(doc.get("game_version", "unknown"))

	var built: Variant = _build_state(doc["state"], rules, version.value)
	if built is String:
		return _fail(out, built)
	var state: TowerState = built
	# Re-derive the canonical state from validated data and compare checksums. This detects
	# truncation, manual edits and silent corruption of any stored field.
	var canonical := state_to_dict(state, version.value)
	if version.value >= ROOM_CROSSING_VERSION:
		# Covered by the checksum exactly as stored (validated by _build_state).
		canonical["lift_gap_bays"] = (doc["state"] as Dictionary)["lift_gap_bays"]
		canonical["legacy_close_pairs"] = (doc["state"] as Dictionary)["legacy_close_pairs"]
	var raw_sim: Variant = (doc["state"] as Dictionary).get("sim", null)
	if raw_sim != null:
		canonical["sim"] = raw_sim # covered by the checksum exactly as stored
	if checksum(canonical) != String(doc["checksum"]):
		return _fail(out, "The save file failed its integrity check (it was modified or corrupted).")
	if raw_sim == null and version.value >= CLOSED_TAKINGS_VERSION:
		# James 8296104020: format 19 is only written with a simulation holding a demolished café's
		# takings, so a format 19 file without one is not a layout-only save.
		return _fail(out, "The save file has an invalid structure for its format version.")
	if raw_sim != null:
		var sim_data: Variant = _normalize_numbers(raw_sim)
		if version.value < IDENTITY_VERSION and typeof(sim_data) == TYPE_DICTIONARY:
			# F1/N1: a file older than format 10 has met no founder and named nobody.
			if (sim_data as Dictionary).has("founder_id") or (sim_data as Dictionary).has("names"):
				return _fail(out, "The save file has an invalid structure for its format version.")
			sim_data["founder_id"] = 0
			sim_data["names"] = []
		if typeof(sim_data) == TYPE_DICTIONARY:
			var rechosen: Variant = (sim_data as Dictionary).get("lift_rechosen", null)
			if version.value < LIFT_CHOICE_VERSION:
				# B3.2: a file older than format 11 has nobody mid-switch between lifts.
				if rechosen != null:
					return _fail(out, "The save file has an invalid structure for its format version.")
				sim_data["lift_rechosen"] = []
			var has_day := (sim_data as Dictionary).has("outings") or (sim_data as Dictionary).has("founder_day")
			if version.value < OUTING_VERSION and has_day:
				# M1: a file older than format 13 records nothing of the founder's day.
				return _fail(out, "The save file has an invalid structure for its format version.")
			if version.value >= OUTING_VERSION and not ((sim_data as Dictionary).has("outings") and (sim_data as Dictionary).has("founder_day")):
				return _fail(out, "The save file has no record of the founder's day.")
			var fday: Variant = (sim_data as Dictionary).get("founder_day", null)
			if typeof(fday) == TYPE_DICTIONARY:
				# M1-T: the circuit counter is in format 14 files only; an M1 (format 13) file
				# had no circuits, so its day carries on with none under way.
				if version.value < CIRCUIT_VERSION:
					if (fday as Dictionary).has("stops"):
						return _fail(out, "The save file has an invalid structure for its format version.")
					(fday as Dictionary)["stops"] = 0
				elif not (fday as Dictionary).has("stops"):
					return _fail(out, "The save file has no record of the founder's circuit.")
			var lunch_problem := _lunch_keys(sim_data, version.value, state.clock.day())
			if lunch_problem != "":
				return _fail(out, lunch_problem)
			var closed_problem := _closed_key(sim_data, version.value)
			if closed_problem != "":
				return _fail(out, closed_problem)
			if version.value < STREET_VERSION and _has_street_leg(sim_data):
				# ST1: only format 17 files can hold a walk along the street.
				return _fail(out, "The save file has an invalid structure for its format version.")
		var restored: Variant = TowerSim.from_snapshot(state, sim_data)
		if restored is String:
			return _fail(out, "The save file's people and lifts are invalid: %s" % restored)
		out.sim = restored
		if version.value >= LIFT_CHOICE_VERSION:
			out.sim.lift_rechoice_seen = true # format 11 is kept for good (B3.2)
		if version.value >= OUTING_VERSION:
			out.sim.founder_day.used = true # format 13 is kept for good (M1)
		if version.value >= LUNCH_VERSION:
			out.sim.lunch_seen = true # format 16 is kept for good (L1)
	out.ok = true
	out.state = state
	return out


## Returns the document upgraded to SCHEMA_VERSION, or a String error message.
static func _migrate(doc: Dictionary, from_version: int, rules: GameRules) -> Variant:
	var current := doc
	var v := from_version
	while v < SCHEMA_VERSION:
		if not migrations.has(v):
			return "This save uses an old format (%d) that cannot be upgraded." % from_version
		var step: Variant = migrations[v].call(current, rules)
		if step is String:
			return step
		if typeof(step) != TYPE_DICTIONARY or (step as Dictionary).is_empty():
			return "This save uses an old format (%d) that cannot be upgraded." % from_version
		current = step
		v += 1
		current["schema_version"] = v
	return current


## Schema 1 (v0.1.0) -> 2: verify the v1 checksum, then add the clock, the operating ledger and
## the basement count. v0.1.0 had no basements, so every v1 room is valid on the new plot.
static func _migrate_1_to_2(doc: Dictionary, rules: GameRules) -> Variant:
	var old_state: Variant = doc.get("state", null)
	if typeof(old_state) != TYPE_DICTIONARY:
		return "The save file has no game state."
	if typeof(doc.get("checksum", null)) != TYPE_STRING:
		return "The save file has no checksum."
	if checksum(old_state) != String(doc["checksum"]):
		return "The save file failed its integrity check (it was modified or corrupted)."
	for key: String in ["total_income", "total_expenses", "clock_seconds"]:
		if (old_state as Dictionary).has(key):
			return "The save file has an invalid structure for its format version."
	var plot: Variant = old_state.get("plot", null)
	if typeof(plot) != TYPE_DICTIONARY or (plot as Dictionary).has("basement_floors"):
		return "The save file has no valid plot information."
	var upgraded: Dictionary = doc.duplicate(true)
	var st: Dictionary = upgraded["state"]
	st["total_income"] = 0
	st["total_expenses"] = 0
	st["clock_seconds"] = SimClock.START_SECONDS
	st["plot"]["basement_floors"] = rules.basement_floors
	upgraded["checksum"] = checksum(st)
	return upgraded


## Schema 2 -> 3: verify the v2 checksum. Nothing else changes: a save without "sim" starts the
## people and lift simulation afresh, which is all a v2 tower ever had.
static func _migrate_2_to_3(doc: Dictionary, _rules: GameRules) -> Variant:
	var old_state: Variant = doc.get("state", null)
	if typeof(old_state) != TYPE_DICTIONARY or typeof(doc.get("checksum", null)) != TYPE_STRING:
		return "The save file has no game state."
	if checksum(old_state) != String(doc["checksum"]):
		return "The save file failed its integrity check (it was modified or corrupted)."
	if (old_state as Dictionary).has("sim"):
		return "The save file has an invalid structure for its format version."
	return doc.duplicate(true)


## Schema 3 -> 4: verify the v3 checksum. A v3 simulation housed a full household or staff in
## every unit, so every unit is recorded as let, with empty daily accounts. A save without a
## simulation is unchanged (the simulation starts afresh, with every unit vacant).
static func _migrate_3_to_4(doc: Dictionary, rules: GameRules) -> Variant:
	var old_state: Variant = doc.get("state", null)
	if typeof(old_state) != TYPE_DICTIONARY or typeof(doc.get("checksum", null)) != TYPE_STRING:
		return "The save file has no game state."
	if checksum(old_state) != String(doc["checksum"]):
		return "The save file failed its integrity check (it was modified or corrupted)."
	var upgraded: Dictionary = doc.duplicate(true)
	var st: Dictionary = upgraded["state"]
	var sim: Variant = st.get("sim", null)
	if sim == null:
		return upgraded
	if typeof(sim) != TYPE_DICTIONARY or (sim as Dictionary).has("tenancy") or (sim as Dictionary).has("book") \
			or typeof(st.get("rooms", null)) != TYPE_ARRAY:
		return "The save file has an invalid structure for its format version."
	var units: Array[int] = []
	for raw: Variant in st["rooms"]:
		if typeof(raw) != TYPE_DICTIONARY:
			return "The save file has an invalid room entry."
		var id := JsonInt.to_int((raw as Dictionary).get("id", null))
		var type_id: Variant = (raw as Dictionary).get("type", null)
		if not id.ok or typeof(type_id) != TYPE_STRING:
			return "The save file has an invalid room entry."
		if rules.has_type(type_id) and rules.get_type(type_id).occupants > 0:
			units.append(id.value)
	units.sort()
	var tenancy: Array = []
	for rid: int in units:
		tenancy.append([rid, 1, -1, -1])
	sim["tenancy"] = tenancy
	# Empty accounts in the schema 4 layout (five figures for today); 4 -> 5 extends them.
	sim["book"] = {"visits": [], "today": [0, 0, 0, 0, 0], "history": []}
	upgraded["checksum"] = checksum(st)
	return upgraded


## Schema 4 -> 5: verify the v4 checksum, then add the travel-time fields. Schema 4 measured a
## lift wait from joining the queue to getting off (so it included the ride) and kept no ride or
## trip times. Nothing unknown is invented:
## - each person gains boarded_at and trip_since = -1 (unknown): a ride or trip already under way
##   is not timed; a waiting person's queue start was always recorded and still counts;
## - closed days keep their figures, marked DayBook.WAIT_LEGACY, with the new figures -1;
## - today's ride-inclusive wait figures are dropped and today is marked DayBook.WAIT_PARTIAL
##   (only what happens after loading is counted); today's trip and move-in counts are kept.
static func _migrate_4_to_5(doc: Dictionary, _rules: GameRules) -> Variant:
	var old_state: Variant = doc.get("state", null)
	if typeof(old_state) != TYPE_DICTIONARY or typeof(doc.get("checksum", null)) != TYPE_STRING:
		return "The save file has no game state."
	if checksum(old_state) != String(doc["checksum"]):
		return "The save file failed its integrity check (it was modified or corrupted)."
	var upgraded: Dictionary = doc.duplicate(true)
	var st: Dictionary = upgraded["state"]
	var sim: Variant = st.get("sim", null)
	if sim == null:
		return upgraded
	var bad := "The save file has an invalid structure for its format version."
	if typeof(sim) != TYPE_DICTIONARY or typeof((sim as Dictionary).get("people", null)) != TYPE_ARRAY \
			or typeof((sim as Dictionary).get("book", null)) != TYPE_DICTIONARY:
		return bad
	for person: Variant in sim["people"]:
		if typeof(person) != TYPE_ARRAY or (person as Array).size() != 12:
			return bad
		(person as Array).append_array([-1, -1])
	var book: Dictionary = sim["book"]
	var today: Variant = book.get("today", null)
	var history: Variant = book.get("history", null)
	if typeof(today) != TYPE_ARRAY or (today as Array).size() != 5 or typeof(history) != TYPE_ARRAY:
		return bad
	# trips, (wait_total, waits, max_wait dropped), move_ins, then the schema 5 figures.
	book["today"] = [today[0], 0, 0, 0, today[4], 0, 0, 0, 0, 0, 0, 0, DayBook.WAIT_PARTIAL]
	for report: Variant in history:
		if typeof(report) != TYPE_DICTIONARY or (report as Dictionary).has("wait_basis"):
			return bad
		for k: String in DayBook.LEGACY_UNKNOWN_KEYS:
			report[k] = -1
		report["wait_basis"] = DayBook.WAIT_LEGACY
	upgraded["checksum"] = checksum(st)
	return upgraded


## Schema 5 -> 6 (P2): verify the v5 checksum, then give every lift car the transfer state.
## Schema 5 moved everyone at a stop in one tick, so no car was ever mid-transfer: step 0,
## nobody crossing, an empty batch. A car with open doors carries on as a stop whose batch is
## finished (in its dwell, admitting late arrivals until the hold limit, as before); its old
## timer also counted the transfers, so it is limited to the dwell. Slots are filled in
## passenger order. Room types are looked up to size the slots; nothing else is invented.
static func _migrate_5_to_6(doc: Dictionary, rules: GameRules) -> Variant:
	var old_state: Variant = doc.get("state", null)
	if typeof(old_state) != TYPE_DICTIONARY or typeof(doc.get("checksum", null)) != TYPE_STRING:
		return "The save file has no game state."
	if checksum(old_state) != String(doc["checksum"]):
		return "The save file failed its integrity check (it was modified or corrupted)."
	var upgraded: Dictionary = doc.duplicate(true)
	var st: Dictionary = upgraded["state"]
	var sim: Variant = st.get("sim", null)
	if sim == null:
		return upgraded
	var bad := "The save file has an invalid structure for its format version."
	if typeof(sim) != TYPE_DICTIONARY or typeof((sim as Dictionary).get("cars", null)) != TYPE_ARRAY \
			or typeof(st.get("rooms", null)) != TYPE_ARRAY:
		return bad
	var capacity_of: Dictionary[int, int] = {}
	for room: Variant in st["rooms"]:
		if typeof(room) != TYPE_DICTIONARY:
			return bad
		var rid := JsonInt.to_int((room as Dictionary).get("id", null))
		var type_id: Variant = (room as Dictionary).get("type", null)
		if rid.ok and typeof(type_id) == TYPE_STRING and rules.has_type(type_id):
			capacity_of[rid.value] = rules.get_type(type_id).car_capacity
	for car: Variant in sim["cars"]:
		if typeof(car) != TYPE_ARRAY or (car as Array).size() != 8 or typeof(car[6]) != TYPE_ARRAY:
			return bad
		var a: Array = car
		var lid := JsonInt.to_int(a[0])
		var dir := JsonInt.to_int(a[2])
		var door := JsonInt.to_int(a[3])
		var timer := JsonInt.to_int(a[4])
		if not (lid.ok and dir.ok and door.ok and timer.ok) or capacity_of.get(lid.value, 0) < 1 \
				or (a[6] as Array).size() > capacity_of[lid.value]:
			return bad
		var open := door.value == int(LiftCar.Door.OPEN)
		if open:
			a[4] = clampi(timer.value, 1, LiftCar.DWELL_TICKS)
		var stop_dir := (dir.value if dir.value != 0 else 1) if open else 0
		var slots: Array = (a[6] as Array).duplicate()
		while slots.size() < capacity_of[lid.value]:
			slots.append(0)
		a.append_array([0, 0, stop_dir, [], slots])
	upgraded["checksum"] = checksum(st)
	return upgraded


## Schema 6 -> 7 (P3.1): every person gains `spot` and `room_since`. People in a room get their
## spot: workers and residents their own (rank by id within their unit's people), café guests the
## lowest free spot in id order (however many there are: no capacity is imposed). `room_since` is
## -1 (drawn in place). Nobody else holds a spot. Nothing else changes.
## Schema 7 -> 8 (U3): no data changes. Format 8 only allows a shaft inside a lobby, which a file
## declaring 7 is still refused (decode keeps the file's own version for validation).
static func _migrate_7_to_8(doc: Dictionary, _rules: GameRules) -> Variant:
	return doc.duplicate(true)


## Format 8 -> 9 adds no stored field: an older file's close pairs are worked out from its
## layout when it is loaded (U4 §6.2), and it cannot hold a shaft through a non-lobby room.
static func _migrate_8_to_9(doc: Dictionary, _rules: GameRules) -> Variant:
	return doc.duplicate(true)


## Schema 9 -> 10 (F1/N1): nothing in the stored document changes. After the checksum check,
## decode() records that a file older than 10 has met no founder and named nobody (and rejects one
## that claims either).
static func _migrate_9_to_10(doc: Dictionary, _rules: GameRules) -> Variant:
	return doc.duplicate(true)


## B3.2: format 11 only adds "lift_rechosen", which decode supplies (empty) for older files.
static func _migrate_10_to_11(doc: Dictionary, _rules: GameRules) -> Variant:
	return doc.duplicate(true)


static func _migrate_6_to_7(doc: Dictionary, rules: GameRules) -> Variant:
	var old_state: Variant = doc.get("state", null)
	if typeof(old_state) != TYPE_DICTIONARY or typeof(doc.get("checksum", null)) != TYPE_STRING:
		return "The save file has no game state."
	if checksum(old_state) != String(doc["checksum"]):
		return "The save file failed its integrity check (it was modified or corrupted)."
	var upgraded: Dictionary = doc.duplicate(true)
	var st: Dictionary = upgraded["state"]
	var sim: Variant = st.get("sim", null)
	if sim == null:
		return upgraded
	var bad := "The save file has an invalid structure for its format version."
	if typeof(sim) != TYPE_DICTIONARY or typeof((sim as Dictionary).get("people", null)) != TYPE_ARRAY:
		return bad
	var rows: Array = []
	for e: Variant in sim["people"]:
		if typeof(e) != TYPE_ARRAY or (e as Array).size() != 14:
			return bad
		var id := JsonInt.to_int(e[0])
		var kind := JsonInt.to_int(e[1])
		var room := JsonInt.to_int(e[2])
		var state_v := JsonInt.to_int(e[3])
		if not (id.ok and kind.ok and room.ok and state_v.ok):
			return bad
		rows.append([id.value, kind.value, room.value, state_v.value, e])
	rows.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	var members: Dictionary[int, Array] = {}
	for r: Array in rows:
		if r[1] != int(Person.Kind.VISITOR):
			if not members.has(r[2]):
				members[r[2]] = []
			members[r[2]].append(r[0])
	var next_guest_spot: Dictionary[int, int] = {}
	for r: Array in rows:
		var spot := -1
		if r[3] == int(Person.State.IN_ROOM):
			if r[1] == int(Person.Kind.VISITOR):
				spot = next_guest_spot.get(r[2], 0)
				next_guest_spot[r[2]] = spot + 1
			else:
				spot = (members[r[2]] as Array).find(r[0])
		(r[4] as Array).append_array([spot, -1])
	upgraded["checksum"] = checksum(st)
	return upgraded


## Returns a TowerState, or a String error message.
## `declared`: the file's own format. Shared cells need 8 or newer; a shaft through a room other
## than a lobby needs 9, which also stores the lift spacing record (validated here).
static func _build_state(data: Dictionary, rules: GameRules, declared: int = SCHEMA_VERSION) -> Variant:
	var allow_layers := declared >= LOBBY_LAYER_VERSION
	var plot: Variant = data.get("plot", null)
	if typeof(plot) != TYPE_DICTIONARY:
		return "The save file has no plot information."
	var pw := JsonInt.to_int(plot.get("width_bays", null))
	var pf := JsonInt.to_int(plot.get("floors", null))
	var pb := JsonInt.to_int(plot.get("basement_floors", null))
	if not pw.ok or not pf.ok or not pb.ok or pw.value != rules.plot_width \
			or pf.value != rules.floor_count or pb.value != rules.basement_floors:
		return "The save was made for a different plot size and is not compatible."
	var balance := JsonInt.to_int(data.get("balance", null))
	var spent := JsonInt.to_int(data.get("total_spent", null))
	var refunded := JsonInt.to_int(data.get("total_refunded", null))
	var income := JsonInt.to_int(data.get("total_income", null))
	var expenses := JsonInt.to_int(data.get("total_expenses", null))
	var next_id := JsonInt.to_int(data.get("next_room_id", null))
	var clock_s := JsonInt.to_int(data.get("clock_seconds", null))
	if not (balance.ok and spent.ok and refunded.ok and income.ok and expenses.ok and next_id.ok):
		return "The save file has invalid money or counter values."
	var money: Array[int] = [balance.value, spent.value, refunded.value, income.value, expenses.value]
	for m: int in money:
		if m < 0:
			return "The save file contains negative money values."
		if m > GameRules.MAX_MONEY:
			return "The save file contains out-of-range money values."
	if next_id.value < 1 or next_id.value > 1_000_000_000:
		return "The save file has an invalid room counter."
	if not clock_s.ok or clock_s.value < 0 or clock_s.value > MAX_CLOCK_SECONDS:
		return "The save file has an invalid game clock."
	# Ledger: every change of money is construction, refund, income or expenses.
	if balance.value != rules.starting_balance - spent.value + refunded.value + income.value - expenses.value:
		return "The save file's balance does not match its ledger."
	var raw_rooms: Variant = data.get("rooms", null)
	if typeof(raw_rooms) != TYPE_ARRAY:
		return "The save file has no room list."
	if raw_rooms.size() > MAX_ROOMS:
		return "The save file has too many rooms."
	var parsed: Array[RoomInstance] = []
	for raw: Variant in raw_rooms:
		if typeof(raw) != TYPE_DICTIONARY:
			return "The save file has an invalid room entry."
		var rid := JsonInt.to_int(raw.get("id", null))
		var bay := JsonInt.to_int(raw.get("bay", null))
		var fl := JsonInt.to_int(raw.get("floor", null))
		var ht := JsonInt.to_int(raw.get("height", 1))
		var type_v: Variant = raw.get("type", null)
		if not (rid.ok and bay.ok and fl.ok) or typeof(type_v) != TYPE_STRING:
			return "The save file has a room with invalid fields."
		var t := rules.get_type(type_v)
		if t == null:
			return "The save file contains an unknown room type '%s'." % String(type_v).left(40)
		if rid.value >= next_id.value:
			return "The save file has a room id beyond its counter."
		if not ht.ok or not t.allows_height(ht.value):
			return "The save file has a room with an invalid height."
		if t.founder_base and declared < MANAGER_OFFICE_VERSION:
			return "The save file has an invalid structure for its format version."
		var room := RoomInstance.new(rid.value, type_v, bay.value, fl.value, t.width_bays, ht.value)
		if (raw as Dictionary).has("skip"):
			# B3.3: format 12 only; a non-empty list of whole floors (TowerState.verify_integrity
			# then checks they are ascending, inside the span, not an end or the ground floor,
			# and on a lift shaft).
			if declared < ZONING_VERSION:
				return "The save file has an invalid structure for its format version."
			var raw_skip: Variant = raw["skip"]
			if typeof(raw_skip) != TYPE_ARRAY or (raw_skip as Array).is_empty() or (raw_skip as Array).size() > MAX_SKIP:
				return "The save file has a lift with invalid skipped floors."
			for v: Variant in raw_skip:
				var sf := JsonInt.to_int(v)
				if not sf.ok:
					return "The save file has a lift with invalid skipped floors."
				room.skip.append(sf.value)
		parsed.append(room)
	# Restore in order of support depth (see TowerState.support_depth): structures anchored by
	# the ground first, then outward, so each structure's support is always restored before it.
	# Above ground a structure rests on the storey below its lowest floor; underground it hangs
	# from the storey above its highest floor.
	parsed.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool:
		var da := TowerState.support_depth(a.floor_index, a.top_floor())
		var db := TowerState.support_depth(b.floor_index, b.top_floor())
		if da != db:
			return da < db
		if a.floor_index != b.floor_index:
			return a.floor_index < b.floor_index
		return a.bay < b.bay)
	var state := TowerState.new(rules)
	for r: RoomInstance in parsed:
		var res := state.restore_room(r, allow_layers)
		if not res.is_ok():
			return "The save file contains an invalid room layout: %s" % res.message
	state.restore_counters(balance.value, spent.value, refunded.value, next_id.value,
			income.value, expenses.value, clock_s.value)
	if declared >= ZONING_VERSION:
		state.zoning_used = true # format 12 is kept for good (B3.3)
	if declared < INTERIOR_STAIRS_VERSION and state.has_stairs_crossing():
		return "The save file contains an invalid room layout: Stairs pass through a room, which this save format cannot hold."
	if declared < ROOM_CROSSING_VERSION and state.has_room_crossing():
		return "The save file contains an invalid room layout: a lift shaft passes through a room, which this save format cannot hold."
	if declared >= ROOM_CROSSING_VERSION:
		var gap := JsonInt.to_int(data.get("lift_gap_bays", null))
		if not gap.ok or gap.value < 0 or gap.value > GameRules.MAX_LIFT_GAP:
			return "The save file has an invalid lift spacing setting."
		if not data.has("legacy_close_pairs"):
			return "The save file has no lift spacing record."
		var why := state.validate_close_pairs(data["legacy_close_pairs"], gap.value)
		if why != "":
			return "The save file failed validation: %s." % why
	# Older layouts are grandfathered as they are; a format 9 record, once validated, rebuilds
	# the same table (or, under a changed spacing policy, the migrated one, §15.3).
	state.grandfather_close_pairs()
	var problems := state.verify_integrity()
	if not problems.is_empty():
		return "The save file failed validation: %s" % problems[0]
	return state


static func _fail(out: DecodeResult, message: String) -> DecodeResult:
	out.ok = false
	out.error = message
	out.state = null
	out.sim = null
	return out


## Schema 11 -> 12 (B3.3): nothing stored changes. Format 12 only adds the optional "skip" list
## on zoned shafts, which an older file may not hold (_build_state refuses it by the file's own
## version); the checksum is verified as stored when the state is rebuilt.
static func _migrate_11_to_12(doc: Dictionary, _rules: GameRules) -> Variant:
	return doc.duplicate(true)


## Schema 12 -> 13 (M1): nothing stored changes. Format 13 only adds the founder's day
## ("outings", "founder_day"), which an older file may not hold (decode refuses it by the file's
## own version); his day starts afresh on loading one.
static func _migrate_12_to_13(doc: Dictionary, _rules: GameRules) -> Variant:
	return doc.duplicate(true)


## Schema 13 -> 14 (M1-T): nothing stored changes. Format 14 adds the founder's circuit counter
## ("stops" in "founder_day"); decode supplies 0 (no circuit under way) for a format 13 file.
static func _migrate_13_to_14(doc: Dictionary, _rules: GameRules) -> Variant:
	return doc.duplicate(true)


## L1: a file older than format 16 holds no lunch record, no lunch takings and no lunch figures in
## its day reports: an empty record and zeros are supplied. A format 16 file must hold them all.
static func _lunch_keys(sim_data: Dictionary, version: int, today: int) -> String:
	var bad := "The save file has an invalid structure for its format version."
	var book: Variant = sim_data.get("book", null)
	if typeof(book) != TYPE_DICTIONARY or typeof((book as Dictionary).get("history", null)) != TYPE_ARRAY:
		return "" # (SimRestore reports the damaged accounts)
	if version >= LUNCH_VERSION:
		if not sim_data.has("lunches") or not (book as Dictionary).has("lunch_visits"):
			return "The save file has no record of lunch breaks."
		return ""
	if sim_data.has("lunches") or (book as Dictionary).has("lunch_visits"):
		return bad
	sim_data["lunches"] = {"day": today, "done": [], "active": []} # (as a new simulation has it)
	book["lunch_visits"] = []
	for r: Variant in book["history"]:
		if typeof(r) != TYPE_DICTIONARY:
			continue # (SimRestore reports it)
		for k: String in DayBook.LUNCH_REPORT_KEYS:
			if (r as Dictionary).has(k):
				return bad
			r[k] = 0
	return ""


## Hotfix: "closed" (takings of cafés demolished today) is in format 19 files only, and always there.
static func _closed_key(sim_data: Dictionary, version: int) -> String:
	var book: Variant = sim_data.get("book", null)
	if typeof(book) != TYPE_DICTIONARY:
		return "" # (SimRestore reports the damaged accounts)
	if version >= CLOSED_TAKINGS_VERSION:
		if not (book as Dictionary).has("closed") or typeof(book["closed"]) != TYPE_ARRAY or (book["closed"] as Array).is_empty():
			return "The save file has an invalid structure for its format version."
		return ""
	if (book as Dictionary).has("closed"):
		return "The save file has an invalid structure for its format version."
	book["closed"] = []
	return ""


## ST1: whether any saved person's route holds a STREET leg (malformed entries are left to
## SimRestore, which reports them).
static func _has_street_leg(sim_data: Dictionary) -> bool:
	var people: Variant = sim_data.get("people", null)
	if typeof(people) != TYPE_ARRAY:
		return false
	for e: Variant in people:
		if typeof(e) != TYPE_ARRAY or (e as Array).size() < 12 or typeof(e[11]) != TYPE_ARRAY:
			continue
		for leg: Variant in e[11]:
			if typeof(leg) == TYPE_ARRAY and not (leg as Array).is_empty() and (typeof(leg[0]) == TYPE_INT or typeof(leg[0]) == TYPE_FLOAT) \
					and int(leg[0]) == int(TransportNetwork.LegKind.STREET):
				return true
	return false


## Schema 16 -> 17 (ST1): nothing stored changes. Format 17 may hold STREET legs, which an older
## file may not (decode refuses them by the file's own version).
static func _migrate_16_to_17(doc: Dictionary, _rules: GameRules) -> Variant:
	return doc.duplicate(true)


## Schema 17 -> 18 (IS1): nothing stored changes. Format 18 only allows a stair flight to share
## cells with a room, which _build_state refuses in an older file (by the file's own version).
## Schema 18 -> 19 (hotfix): nothing stored changes. Format 19 adds the takings of cafés demolished
## today, which decode supplies (none) for an older file and refuses in one (by its own version).
static func _migrate_18_to_19(doc: Dictionary, _rules: GameRules) -> Variant:
	return doc.duplicate(true)


static func _migrate_17_to_18(doc: Dictionary, _rules: GameRules) -> Variant:
	return doc.duplicate(true)


## Schema 15 -> 16 (L1): nothing stored changes. Format 16 adds the lunch record and takings, which
## decode supplies (empty, zero) for an older file and refuses in one (by the file's own version).
static func _migrate_15_to_16(doc: Dictionary, _rules: GameRules) -> Variant:
	return doc.duplicate(true)


## Schema 14 -> 15 (M3): nothing stored changes. Format 15 may hold the founder's Manager's Office,
## which an older file may not (_build_state refuses it by the file's own version).
static func _migrate_14_to_15(doc: Dictionary, _rules: GameRules) -> Variant:
	return doc.duplicate(true)
