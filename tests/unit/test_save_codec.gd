extends TestCase

var rules: GameRules


func before_each() -> void:
	rules = shipped_rules()


func _sample_state() -> TowerState:
	var s := TowerState.new(rules)
	s.build("lobby", 0, 0)
	s.build("lobby", 6, 0)
	s.build("cafe", 12, 0)
	s.build("office", 2, 1)
	var apt := s.build("apartment", 0, 2)
	check(not apt.is_ok(), "apartment would overhang (sanity)")
	s.build("cafe", 3, 2)
	var tmp := s.build("cafe", 12, 1).room
	s.demolish(tmp.id)
	return s


## Rebuilds a valid save from a modified state dict (fresh checksum), to test semantic checks.
func _doc_with_state(state_dict: Dictionary) -> String:
	# The format the dict is written in: 9 carries the lift spacing record (U4), else 8.
	var version := SaveCodec.SCHEMA_VERSION if state_dict.has("legacy_close_pairs") else SaveCodec.LOBBY_LAYER_VERSION
	return JSON.stringify({"format": SaveCodec.FORMAT_ID, "schema_version": version, "game_version": "0.2.0",
		"saved_at_unix": 1, "state": state_dict, "checksum": SaveCodec.checksum(state_dict)})


func test_round_trip_is_exact() -> void:
	var s := _sample_state()
	var text := SaveCodec.encode(s, 1234)
	var result := SaveCodec.decode(text, rules)
	check(result.ok, "decodes: %s" % result.error)
	if not result.ok:
		return
	check_eq(JSON.stringify(SaveCodec.state_to_dict(result.state), "", true),
			JSON.stringify(SaveCodec.state_to_dict(s), "", true), "identical state")
	check_eq(result.state.balance, s.balance, "balance")
	check_eq(result.state.total_spent, s.total_spent, "spent")
	check_eq(result.state.total_refunded, s.total_refunded, "refunded")
	check_eq(result.state.next_id(), s.next_id(), "id counter")
	check_eq(result.saved_at_unix, 1234, "timestamp")
	check_eq(result.state.revision, 0, "loaded state starts clean")
	# A loaded state keeps working: new ids don't collide.
	check(result.state.build("cafe", 18, 0).room.id >= s.next_id(), "new ids continue after loaded ones")


func test_empty_tower_round_trip() -> void:
	var s := TowerState.new(rules)
	var result := SaveCodec.decode(SaveCodec.encode(s), rules)
	check(result.ok, "empty tower decodes: %s" % result.error)


func test_rejects_truncated_files() -> void:
	var text := SaveCodec.encode(_sample_state())
	for cut: int in [0, 1, 10, text.length() / 3, text.length() / 2, text.length() - 2, text.length() - 1]:
		var r := SaveCodec.decode(text.left(cut), rules)
		check(not r.ok and r.state == null, "truncated at %d rejected" % cut)
		check(not r.error.is_empty(), "truncation at %d explained" % cut)


func test_rejects_garbage_and_wrong_format() -> void:
	var inputs: Array[String] = ["", "null", "[]", "42", "\"text\"", "{}", "\u0000\u0001binary",
		"{\"format\":\"other\",\"schema_version\":1}",
		"{\"format\":\"rbsb-tower-save\"}",
		"{\"format\":\"rbsb-tower-save\",\"schema_version\":\"1\"}",
		"{\"format\":\"rbsb-tower-save\",\"schema_version\":1}",
		"{\"format\":\"rbsb-tower-save\",\"schema_version\":1,\"state\":{},\"checksum\":\"x\"}",
		"{\"format\":\"rbsb-tower-save\",\"schema_version\":1,\"state\":[],\"checksum\":\"x\"}",
		"{\"format\":\"rbsb-tower-save\",\"schema_version\":2,\"state\":{},\"checksum\":\"x\"}",
		"{\"format\":\"rbsb-tower-save\",\"schema_version\":2,\"state\":[],\"checksum\":\"x\"}"]
	for input: String in inputs:
		var r := SaveCodec.decode(input, rules)
		check(not r.ok and r.state == null, "rejected: %s" % input.c_escape().left(60))


func test_rejects_newer_and_unknown_old_schema() -> void:
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(_sample_state()))
	doc["schema_version"] = SaveCodec.SCHEMA_VERSION + 1
	var r := SaveCodec.decode(JSON.stringify(doc), rules)
	check(not r.ok and r.error.contains("newer version"), "future schema rejected with clear message")
	doc["schema_version"] = 0
	check(not SaveCodec.decode(JSON.stringify(doc), rules).ok, "schema 0 rejected")
	doc["schema_version"] = 1.5
	check(not SaveCodec.decode(JSON.stringify(doc), rules).ok, "fractional schema rejected")


func test_migration_pipeline_chains_steps() -> void:
	# Exercise the chaining mechanism with a temporary migration from a hypothetical schema 0
	# that lacked "total_refunded": 0 -> 1 (test step) -> 2 (real step).
	var fixture: Dictionary = JSON.parse_string(_fixture_text())
	var legacy: Dictionary = fixture.duplicate(true)
	var refunds: Variant = legacy["state"]["total_refunded"]
	legacy["state"].erase("total_refunded")
	legacy["schema_version"] = 0
	legacy["refunds"] = refunds
	legacy["checksum"] = SaveCodec.checksum(legacy["state"])
	SaveCodec.migrations[0] = func(old: Dictionary, _r: GameRules) -> Variant:
		var upgraded: Dictionary = old.duplicate(true)
		upgraded["state"]["total_refunded"] = old["refunds"]
		upgraded.erase("refunds")
		upgraded["checksum"] = SaveCodec.checksum(upgraded["state"])
		return upgraded
	var r := SaveCodec.decode(JSON.stringify(legacy), rules)
	SaveCodec.migrations.erase(0)
	check(r.ok, "schema-0 save migrates through two steps: %s" % r.error)
	if r.ok:
		check_eq(r.state.total_refunded, int(refunds), "field from step 0->1")
		check_eq(r.state.clock.seconds, SimClock.START_SECONDS, "field from step 1->2")
	check(not SaveCodec.decode(JSON.stringify(legacy), rules).ok, "without the 0->1 step it is rejected")


## A save written by the real v0.1.0 build (commit d9aa6fe), kept byte-for-byte as a fixture.
func _fixture_text() -> String:
	return FileAccess.get_file_as_string("res://tests/fixtures/save_schema1_v0.1.0.json")


func test_real_v010_save_migrates_exactly() -> void:
	var text := _fixture_text()
	check(not text.is_empty(), "fixture present")
	var raw: Dictionary = JSON.parse_string(text)
	check_eq(int(raw["schema_version"]), 1, "fixture is schema 1")
	var r := SaveCodec.decode(text, rules)
	check(r.ok, "v0.1.0 save loads in this version: %s" % r.error)
	if not r.ok:
		return
	var s := r.state
	check_eq(s.balance, 1777500, "balance preserved")
	check_eq(s.total_spent, 250000, "spent preserved")
	check_eq(s.total_refunded, 27500, "refunds preserved")
	check_eq(s.total_income, 0, "no income before 0.2.0")
	check_eq(s.total_expenses, 0, "no expenses before 0.2.0")
	check_eq(s.clock.seconds, SimClock.START_SECONDS, "clock starts at day 1, 07:00")
	check_eq(s.rooms().size(), 4, "every room kept")
	var old_rooms: Array = raw["state"]["rooms"]
	for o: Dictionary in old_rooms:
		var kept := s.get_room(int(o["id"]))
		check(kept != null and kept.type_id == o["type"] and kept.bay == int(o["bay"]) \
				and kept.floor_index == int(o["floor"]), "room %d unchanged" % int(o["id"]))
	check(s.ledger_balanced(), "ledger balanced after migration")
	check(s.verify_integrity().is_empty(), "integrity holds after migration")
	# Saving again writes the current schema, and that round-trips.
	var again := SaveCodec.encode(s, 5)
	check_eq(int(JSON.parse_string(again)["schema_version"]), SaveCodec.PLAIN_SCHEMA_VERSION, "re-saved as the current schema for a tower without a lift inside a lobby (format 7, U3-B)")
	check(SaveCodec.decode(again, rules).ok, "re-saved file loads")


func test_damaged_v010_save_is_not_repaired_by_migration() -> void:
	var raw: Dictionary = JSON.parse_string(_fixture_text())
	var cases: Dictionary[String, Callable] = {
		"money edited": func(d: Dictionary) -> void: d["state"]["balance"] = int(d["state"]["balance"]) + 1000,
		"room moved": func(d: Dictionary) -> void: d["state"]["rooms"][0]["bay"] = 30,
		"checksum missing": func(d: Dictionary) -> void: d.erase("checksum"),
		"checksum wrong": func(d: Dictionary) -> void: d["checksum"] = "0".repeat(64),
		"state missing": func(d: Dictionary) -> void: d.erase("state"),
		"already has v2 field": func(d: Dictionary) -> void:
			d["state"]["clock_seconds"] = 5
			d["checksum"] = SaveCodec.checksum(d["state"]),
		"already has basements": func(d: Dictionary) -> void:
			d["state"]["plot"]["basement_floors"] = 3
			d["checksum"] = SaveCodec.checksum(d["state"]),
	}
	for label: String in cases:
		var d: Dictionary = raw.duplicate(true)
		cases[label].call(d)
		var r := SaveCodec.decode(JSON.stringify(d), rules)
		check(not r.ok and r.state == null, "%s: rejected" % label)
		check(not r.error.is_empty(), "%s: explained" % label)


func test_truncated_v010_save_rejected() -> void:
	var text := _fixture_text()
	for cut: int in [1, text.length() / 2, text.length() - 1]:
		check(not SaveCodec.decode(text.left(cut), rules).ok, "v1 truncated at %d rejected" % cut)


func test_basements_clock_and_operating_ledger_round_trip() -> void:
	var s := _sample_state()
	var b1 := s.build("cafe", 0, -1)
	check(b1.is_ok(), "café on B1 under the lobby: %s" % b1.message)
	var b2 := s.build("cafe", 0, -2)
	check(b2.is_ok(), "café on B2 under B1: %s" % b2.message)
	s.settle(12345, 6789)
	for i in 5000:
		s.clock.tick()
	var r := SaveCodec.decode(SaveCodec.encode(s, 9), rules)
	check(r.ok, "decodes: %s" % r.error)
	if not r.ok:
		return
	check_eq(r.state.total_income, 12345, "income")
	check_eq(r.state.total_expenses, 6789, "expenses")
	check_eq(r.state.clock.seconds, s.clock.seconds, "clock")
	check(r.state.room_at(0, -2) != null, "B2 room kept")
	check(r.state.ledger_balanced(), "ledger balanced")
	# Files list rooms in any order; the deepest basement first must still load.
	var d: Dictionary = SaveCodec.state_to_dict(s)
	(d["rooms"] as Array).sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["floor"] < b["floor"])
	check(SaveCodec.decode(_doc_with_state(d), rules).ok, "deepest-first room order loads")


func test_rejects_checksum_mismatch() -> void:
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(_sample_state()))
	doc["state"]["balance"] = doc["state"]["balance"] + 1000000
	doc["state"]["total_refunded"] = doc["state"]["total_refunded"] + 1000000 # keep ledger consistent
	var r := SaveCodec.decode(JSON.stringify(doc), rules)
	check(not r.ok and r.error.contains("integrity"), "tampered money detected by checksum")
	doc = JSON.parse_string(SaveCodec.encode(_sample_state()))
	doc["checksum"] = "0".repeat(64)
	check(not SaveCodec.decode(JSON.stringify(doc), rules).ok, "wrong checksum rejected")


func test_rejects_semantically_invalid_state_even_with_valid_checksum() -> void:
	var base: Dictionary = SaveCodec.state_to_dict(_sample_state())
	var mutations: Dictionary[String, Callable] = {
		"negative balance": func(d: Dictionary) -> void: d["balance"] = -5,
		"ledger mismatch": func(d: Dictionary) -> void: d["balance"] = d["balance"] + 1,
		"string balance": func(d: Dictionary) -> void: d["balance"] = "100",
		"fractional balance": func(d: Dictionary) -> void: d["balance"] = 10.5,
		"huge money": func(d: Dictionary) -> void: d["total_refunded"] = 1e20,
		"wrong plot": func(d: Dictionary) -> void: d["plot"]["width_bays"] = 10,
		"wrong basements": func(d: Dictionary) -> void: d["plot"]["basement_floors"] = 1,
		"missing basements": func(d: Dictionary) -> void: d["plot"].erase("basement_floors"),
		"operating ledger mismatch": func(d: Dictionary) -> void: d["total_income"] = 5,
		"negative income": func(d: Dictionary) -> void: d["total_income"] = -5; d["balance"] = d["balance"] - 5,
		"negative expenses": func(d: Dictionary) -> void: d["total_expenses"] = -5; d["balance"] = d["balance"] + 5,
		"missing income": func(d: Dictionary) -> void: d.erase("total_income"),
		"negative clock": func(d: Dictionary) -> void: d["clock_seconds"] = -1,
		"string clock": func(d: Dictionary) -> void: d["clock_seconds"] = "07:00",
		"absurd clock": func(d: Dictionary) -> void: d["clock_seconds"] = 1e15,
		"missing clock": func(d: Dictionary) -> void: d.erase("clock_seconds"),
		"floating basement": func(d: Dictionary) -> void: d["rooms"][0]["floor"] = -1; d["rooms"][0]["bay"] = 40,
		"below deepest basement": func(d: Dictionary) -> void: d["rooms"][0]["floor"] = -4,
		"missing plot": func(d: Dictionary) -> void: d.erase("plot"),
		"rooms not array": func(d: Dictionary) -> void: d["rooms"] = {},
		"unknown type": func(d: Dictionary) -> void: d["rooms"][0]["type"] = "castle",
		"off-grid bay": func(d: Dictionary) -> void: d["rooms"][0]["bay"] = 0.5,
		"out of bounds": func(d: Dictionary) -> void: d["rooms"][2]["bay"] = 60,
		"overlap": func(d: Dictionary) -> void: d["rooms"][1]["bay"] = 3,
		"floating": func(d: Dictionary) -> void: d["rooms"][3]["bay"] = 40,
		"ground office": func(d: Dictionary) -> void: d["rooms"][3]["floor"] = 0; d["rooms"][3]["bay"] = 40,
		"duplicate id": func(d: Dictionary) -> void: d["rooms"][1]["id"] = d["rooms"][0]["id"],
		"id beyond counter": func(d: Dictionary) -> void: d["next_room_id"] = 2,
		"zero counter": func(d: Dictionary) -> void: d["next_room_id"] = 0,
		"room not object": func(d: Dictionary) -> void: d["rooms"][0] = 5,
		"missing field": func(d: Dictionary) -> void: d["rooms"][0].erase("floor"),
		"too many rooms": func(d: Dictionary) -> void:
			var many: Array = []
			for i in SaveCodec.MAX_ROOMS + 1:
				many.append(d["rooms"][0])
			d["rooms"] = many,
	}
	for label: String in mutations:
		var d: Dictionary = base.duplicate(true)
		mutations[label].call(d)
		var r := SaveCodec.decode(_doc_with_state(d), rules)
		check(not r.ok and r.state == null, "%s must be rejected" % label)
		check(not r.error.is_empty(), "%s has a message" % label)
	# Control: the unmodified document passes, proving the helper itself is sound.
	check(SaveCodec.decode(_doc_with_state(base.duplicate(true)), rules).ok, "unmodified control passes")


func test_room_order_in_file_does_not_matter() -> void:
	var d: Dictionary = SaveCodec.state_to_dict(_sample_state())
	var rooms: Array = d["rooms"]
	rooms.reverse()
	var r := SaveCodec.decode(_doc_with_state(d), rules)
	check(r.ok, "reverse-ordered rooms still load (restored bottom-up): %s" % r.error)


func test_oversized_input_rejected() -> void:
	var big := "{\"pad\":\"" + "x".repeat(SaveCodec.MAX_FILE_BYTES) + "\"}"
	check(not SaveCodec.decode(big, rules).ok, "oversized input rejected")
