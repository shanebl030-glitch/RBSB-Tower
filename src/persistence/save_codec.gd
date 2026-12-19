## Converts TowerState to and from the versioned save format, with strict validation.
##
## File layout (UTF-8 JSON):
## {
##   "format": "rbsb-tower-save",
##   "schema_version": 1,
##   "game_version": "0.1.0",
##   "saved_at_unix": 1766000000,
##   "state": { "balance": int, "total_spent": int, "total_refunded": int, "next_room_id": int,
##              "plot": {"width_bays": int, "floors": int},
##              "rooms": [ {"id": int, "type": String, "bay": int, "floor": int} ... ] },
##   "checksum": "<sha256 of the canonical state JSON>"
## }
##
## Decoding never trusts the file: every field is type- and range-checked, every room is
## re-placed through TowerState's placement rules, the money ledger is cross-checked, and
## the checksum detects truncation or tampering. A failed decode returns no state at all.
class_name SaveCodec
extends RefCounted

const FORMAT_ID := "rbsb-tower-save"
const SCHEMA_VERSION := 1
const MAX_FILE_BYTES := 4 * 1024 * 1024
const MAX_ROOMS := 10000

## Migrations from older schema versions: version -> Callable(Dictionary) -> Dictionary.
## Empty for v0.1.0 (schema 1 is the first). Each migration upgrades by exactly one version.
static var migrations: Dictionary[int, Callable] = {}


class DecodeResult:
	var ok: bool = false
	var error: String = ""
	var state: TowerState = null
	var saved_at_unix: int = 0
	var game_version: String = ""


static func encode(state: TowerState, saved_at_unix: int = -1) -> String:
	var state_dict := state_to_dict(state)
	var doc := {
		"format": FORMAT_ID,
		"schema_version": SCHEMA_VERSION,
		"game_version": ProjectSettings.get_setting("application/config/version", "0.0.0"),
		"saved_at_unix": saved_at_unix if saved_at_unix >= 0 else int(Time.get_unix_time_from_system()),
		"state": state_dict,
		"checksum": checksum(state_dict),
	}
	return JSON.stringify(doc, "\t", true)


static func state_to_dict(state: TowerState) -> Dictionary:
	var room_list: Array = [] # Untyped on purpose: mirrors what the JSON parser produces.
	for r: RoomInstance in state.rooms():
		room_list.append({"id": r.id, "type": r.type_id, "bay": r.bay, "floor": r.floor_index})
	return {
		"balance": state.balance,
		"total_spent": state.total_spent,
		"total_refunded": state.total_refunded,
		"next_room_id": state.next_id(),
		"plot": {"width_bays": state.rules.plot_width, "floors": state.rules.floor_count},
		"rooms": room_list,
	}


## SHA-256 of the canonical state: keys sorted, rooms ordered by (floor, bay), so the value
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
			return str(ba) < str(bb) if typeof(ba) != typeof(bb) else ba < bb)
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
	var migrated := _migrate(doc, version.value)
	if migrated.is_empty():
		return _fail(out, "This save uses an old format (%d) that cannot be upgraded." % version.value)
	doc = migrated
	if typeof(doc.get("state", null)) != TYPE_DICTIONARY:
		return _fail(out, "The save file has no game state.")
	if typeof(doc.get("checksum", null)) != TYPE_STRING:
		return _fail(out, "The save file has no checksum.")
	var saved_at := JsonInt.to_int(doc.get("saved_at_unix", 0))
	out.saved_at_unix = saved_at.value if saved_at.ok else 0
	out.game_version = str(doc.get("game_version", "unknown"))

	var built: Variant = _build_state(doc["state"], rules)
	if built is String:
		return _fail(out, built)
	var state: TowerState = built
	# Re-derive the canonical state from validated data and compare checksums. This detects
	# truncation, manual edits and silent corruption of any stored field.
	if checksum(state_to_dict(state)) != String(doc["checksum"]):
		return _fail(out, "The save file failed its integrity check (it was modified or corrupted).")
	out.ok = true
	out.state = state
	return out


static func _migrate(doc: Dictionary, from_version: int) -> Dictionary:
	var current := doc
	var v := from_version
	while v < SCHEMA_VERSION:
		if not migrations.has(v):
			return {}
		current = migrations[v].call(current)
		if current.is_empty():
			return {}
		v += 1
		current["schema_version"] = v
	return current


## Returns a TowerState, or a String error message.
static func _build_state(data: Dictionary, rules: GameRules) -> Variant:
	var plot: Variant = data.get("plot", null)
	if typeof(plot) != TYPE_DICTIONARY:
		return "The save file has no plot information."
	var pw := JsonInt.to_int(plot.get("width_bays", null))
	var pf := JsonInt.to_int(plot.get("floors", null))
	if not pw.ok or not pf.ok or pw.value != rules.plot_width or pf.value != rules.floor_count:
		return "The save was made for a different plot size and is not compatible."
	var balance := JsonInt.to_int(data.get("balance", null))
	var spent := JsonInt.to_int(data.get("total_spent", null))
	var refunded := JsonInt.to_int(data.get("total_refunded", null))
	var next_id := JsonInt.to_int(data.get("next_room_id", null))
	if not (balance.ok and spent.ok and refunded.ok and next_id.ok):
		return "The save file has invalid money or counter values."
	if balance.value < 0 or spent.value < 0 or refunded.value < 0:
		return "The save file contains negative money values."
	if balance.value > GameRules.MAX_MONEY or spent.value > GameRules.MAX_MONEY or refunded.value > GameRules.MAX_MONEY:
		return "The save file contains out-of-range money values."
	if next_id.value < 1 or next_id.value > 1_000_000_000:
		return "The save file has an invalid room counter."
	# Ledger: in v0.1.0 money only changes through construction and refunds.
	if balance.value != rules.starting_balance - spent.value + refunded.value:
		return "The save file's balance does not match its construction ledger."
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
		var type_v: Variant = raw.get("type", null)
		if not (rid.ok and bay.ok and fl.ok) or typeof(type_v) != TYPE_STRING:
			return "The save file has a room with invalid fields."
		var t := rules.get_type(type_v)
		if t == null:
			return "The save file contains an unknown room type '%s'." % String(type_v).left(40)
		if rid.value >= next_id.value:
			return "The save file has a room id beyond its counter."
		parsed.append(RoomInstance.new(rid.value, type_v, bay.value, fl.value, t.width_bays))
	# Restore bottom-up so that support can be verified floor by floor.
	parsed.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool:
		return a.floor_index < b.floor_index or (a.floor_index == b.floor_index and a.bay < b.bay))
	var state := TowerState.new(rules)
	for r: RoomInstance in parsed:
		var res := state.restore_room(r)
		if not res.is_ok():
			return "The save file contains an invalid room layout: %s" % res.message
	state.restore_counters(balance.value, spent.value, refunded.value, next_id.value)
	var problems := state.verify_integrity()
	if not problems.is_empty():
		return "The save file failed validation: %s" % problems[0]
	return state


static func _fail(out: DecodeResult, message: String) -> DecodeResult:
	out.ok = false
	out.error = message
	out.state = null
	return out
