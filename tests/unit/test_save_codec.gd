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
	return JSON.stringify({"format": SaveCodec.FORMAT_ID, "schema_version": 1, "game_version": "0.1.0",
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
		"{\"format\":\"rbsb-tower-save\",\"schema_version\":1,\"state\":[],\"checksum\":\"x\"}"]
	for input: String in inputs:
		var r := SaveCodec.decode(input, rules)
		check(not r.ok and r.state == null, "rejected: %s" % input.c_escape().left(60))


func test_rejects_newer_and_unknown_old_schema() -> void:
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(_sample_state()))
	doc["schema_version"] = 2
	var r := SaveCodec.decode(JSON.stringify(doc), rules)
	check(not r.ok and r.error.contains("newer version"), "future schema rejected with clear message")
	doc["schema_version"] = 0
	check(not SaveCodec.decode(JSON.stringify(doc), rules).ok, "schema 0 rejected")
	doc["schema_version"] = 1.5
	check(not SaveCodec.decode(JSON.stringify(doc), rules).ok, "fractional schema rejected")


func test_migration_pipeline() -> void:
	# Schema 1 is the first format, so no real migration exists yet. Exercise the mechanism
	# with a temporary test migration from a hypothetical schema 0 that lacked "total_refunded".
	var s := _sample_state()
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(s))
	var legacy_state: Dictionary = doc["state"].duplicate(true)
	legacy_state.erase("total_refunded")
	var legacy := {"format": SaveCodec.FORMAT_ID, "schema_version": 0, "state": legacy_state, "refunds": s.total_refunded}
	SaveCodec.migrations[0] = func(old: Dictionary) -> Dictionary:
		var upgraded: Dictionary = old.duplicate(true)
		upgraded["state"]["total_refunded"] = old["refunds"]
		upgraded.erase("refunds")
		upgraded["checksum"] = SaveCodec.checksum(upgraded["state"])
		return upgraded
	var r := SaveCodec.decode(JSON.stringify(legacy), rules)
	SaveCodec.migrations.erase(0)
	check(r.ok, "migrated save loads: %s" % r.error)
	if r.ok:
		check_eq(r.state.total_refunded, s.total_refunded, "migrated field")
	check(not SaveCodec.decode(JSON.stringify(legacy), rules).ok, "without the migration it is rejected")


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
