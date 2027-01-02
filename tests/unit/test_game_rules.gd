extends TestCase


func _valid_dict() -> Dictionary:
	return {
		"schema_version": 1,
		"plot": {"width_bays": 20, "floors": 5},
		"economy": {"starting_balance": 1000, "demolition_refund_percent": 50},
		"rooms": [{"id": "a", "name": "A", "category": "C", "width_bays": 4, "cost": 100,
				"min_floor": 0, "max_floor": 4, "description": "d"}],
	}


func test_shipped_rules_are_valid_and_complete() -> void:
	var rules := shipped_rules()
	check_eq(rules.type_ids(), ["lobby", "cafe", "office", "apartment", "stairs", "lift", "manager_office"] as Array[String], "catalogue order")
	check(rules.type_ids().size() >= 3, "at least three room categories")
	check_eq(rules.get_type("lobby").max_floor, 0, "lobby is ground floor only")
	check_eq(rules.get_type("office").min_floor, 1, "offices start at floor 1")
	check(rules.starting_balance > 0, "starting capital is positive")


func test_refund_is_deterministic_integer() -> void:
	var rules := shipped_rules()
	check_eq(rules.refund_for("office"), 45000, "office refund is 50% of 90,000")
	check_eq(rules.refund_for("unknown"), 0, "unknown type refunds nothing")
	var r := GameRules.new()
	var d := _valid_dict()
	d["rooms"][0]["cost"] = 101
	r.parse_dict(d)
	check_eq(r.refund_for("a"), 50, "refund rounds down to whole currency")


func test_minimal_valid_dict() -> void:
	var r := GameRules.new()
	r.parse_dict(_valid_dict())
	check(r.is_valid(), "valid dict accepted: %s" % ", ".join(r.errors))


func test_rejects_bad_values() -> void:
	var cases: Array[Callable] = [
		func(d: Dictionary) -> void: d["schema_version"] = 2,
		func(d: Dictionary) -> void: d["plot"]["width_bays"] = 0,
		func(d: Dictionary) -> void: d["plot"]["floors"] = "5",
		func(d: Dictionary) -> void: d["economy"]["starting_balance"] = -1,
		func(d: Dictionary) -> void: d["economy"]["demolition_refund_percent"] = 101,
		func(d: Dictionary) -> void: d["rooms"] = {},
		func(d: Dictionary) -> void: d["rooms"] = [],
		func(d: Dictionary) -> void: d["rooms"][0]["width_bays"] = 2.5,
		func(d: Dictionary) -> void: d["rooms"][0]["width_bays"] = 21,
		func(d: Dictionary) -> void: d["rooms"][0]["cost"] = 0,
		func(d: Dictionary) -> void: d["rooms"][0]["max_floor"] = 5,
		func(d: Dictionary) -> void: d["rooms"][0]["min_floor"] = 3; d["rooms"][0]["max_floor"] = 2,
		func(d: Dictionary) -> void: d["rooms"][0]["id"] = "",
		func(d: Dictionary) -> void: d["rooms"][0]["id"] = "bad id",
		func(d: Dictionary) -> void: d["rooms"].append(d["rooms"][0].duplicate()),
		func(d: Dictionary) -> void: d["rooms"][0].erase("cost"),
		func(d: Dictionary) -> void: d["rooms"][0]["cost"] = true,
	]
	var i := 0
	for mutate: Callable in cases:
		var d := _valid_dict()
		mutate.call(d)
		var r := GameRules.new()
		r.parse_dict(d)
		check(not r.is_valid(), "case %d must be rejected" % i)
		i += 1


func test_rejects_malformed_json() -> void:
	var r := GameRules.new()
	r.parse_json("{ not json")
	check(not r.is_valid(), "malformed JSON rejected")
	r = GameRules.new()
	r.parse_json("[1, 2]")
	check(not r.is_valid(), "non-object root rejected")


func test_json_int_strictness() -> void:
	check(JsonInt.to_int(5.0).ok, "integral float accepted")
	check(JsonInt.to_int(7).ok, "int accepted")
	check(not JsonInt.to_int(5.5).ok, "fraction rejected")
	check(not JsonInt.to_int("5").ok, "string rejected")
	check(not JsonInt.to_int(true).ok, "bool rejected")
	check(not JsonInt.to_int(null).ok, "null rejected")
	check(not JsonInt.to_int(INF).ok, "infinity rejected")
	check(not JsonInt.to_int(NAN).ok, "NaN rejected")
	check(not JsonInt.to_int(1e300).ok, "huge value rejected")


func test_money_format() -> void:
	check_eq(Money.format(0), "$0", "zero")
	check_eq(Money.format(999), "$999", "hundreds")
	check_eq(Money.format(1000), "$1,000", "thousands")
	check_eq(Money.format(2000000), "$2,000,000", "millions")
	check_eq(Money.format(-45000), "-$45,000", "negative")
	check_eq(Money.format_signed(45000), "+$45,000", "signed positive")
