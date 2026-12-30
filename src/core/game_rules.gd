## Validated, read-only game rules: plot size, economy and room catalogue.
##
## Rules are data-driven (data/game_rules.json). Every value is validated on load so a
## malformed rules file produces a clear error instead of undefined behaviour.
class_name GameRules
extends RefCounted

const RULES_PATH := "res://data/game_rules.json"
## M3: the largest per-tower limit a room type may set.
const MAX_PER_TOWER := 1000
## L1: the most lunch guests a café may be given at once.
const MAX_LUNCH_CAPACITY := 1000
## M3: longest build-strip label (keeps the strip inside the 1024 px minimum window).
const MAX_SHORT_NAME := 12
## Rules schema 2 adds basements and economics; schema 1 (used by older test fixtures) is still
## accepted, with those values defaulting to zero.
const SUPPORTED_SCHEMAS: Array[int] = [1, 2]
const MAX_PLOT_WIDTH := 256
const MAX_FLOORS := 100
const MAX_BASEMENT_FLOORS := 10
const MAX_MONEY := 1_000_000_000_000 # Well inside the 2^53 exact-integer range of JSON numbers.

var plot_width: int = 0
## U4 (R1, approved by Shano 8054231587): clear bays required edge to edge between two lift
## shafts on every floor they share. Optional in the rules file (default 3), 0..MAX_LIFT_GAP.
var lift_min_gap_bays: int = DEFAULT_LIFT_GAP
const DEFAULT_LIFT_GAP := 3
const MAX_LIFT_GAP := 8
## Floors above ground including the ground floor (floors 0 .. floor_count - 1).
var floor_count: int = 0
## Basement floors below ground (floors -1 .. -basement_floors).
var basement_floors: int = 0
var schema: int = 0
var starting_balance: int = 0
var refund_percent: int = 0
## U4d (decision R9): the fixed fee for moving one stair flight. Optional in the rules file
## ("economy.stair_move_fee", default 4000), 0..MAX_MONEY.
var stair_move_fee: int = DEFAULT_STAIR_MOVE_FEE
const DEFAULT_STAIR_MOVE_FEE := 4000
## IS1 (approved 8211901247): the retrofit fee for each room a stair flight is built (or moved)
## through, on top of its price. Optional ("economy.stair_retrofit_fee", default 2000).
var stair_retrofit_fee: int = DEFAULT_STAIR_RETROFIT_FEE
const DEFAULT_STAIR_RETROFIT_FEE := 2000
var _types: Dictionary[String, RoomType] = {}
var _type_order: Array[String] = []

## Errors collected during the last parse. Empty means the rules are valid.
var errors: PackedStringArray = PackedStringArray()


static func load_default() -> GameRules:
	var rules := GameRules.new()
	if not FileAccess.file_exists(RULES_PATH):
		rules.errors.append("Rules file is missing: %s" % RULES_PATH)
		return rules
	var text := FileAccess.get_file_as_string(RULES_PATH)
	rules.parse_json(text)
	return rules


func is_valid() -> bool:
	return errors.is_empty() and not _types.is_empty()


func parse_json(text: String) -> void:
	var json := JSON.new()
	if json.parse(text) != OK:
		errors.append("Rules JSON error at line %d: %s" % [json.get_error_line(), json.get_error_message()])
		return
	if typeof(json.data) != TYPE_DICTIONARY:
		errors.append("Rules root must be an object.")
		return
	parse_dict(json.data)


func parse_dict(data: Dictionary) -> void:
	errors.clear()
	_types.clear()
	_type_order.clear()
	schema = _read_int(data, "schema_version", 1, 1000)
	if not SUPPORTED_SCHEMAS.has(schema):
		errors.append("Unsupported rules schema_version (expected one of %s)." % [SUPPORTED_SCHEMAS])
		return
	var plot: Dictionary = _read_dict(data, "plot")
	plot_width = _read_int(plot, "width_bays", 8, MAX_PLOT_WIDTH)
	floor_count = _read_int(plot, "floors", 1, MAX_FLOORS)
	basement_floors = _read_int(plot, "basement_floors", 0, MAX_BASEMENT_FLOORS) if schema >= 2 else 0
	lift_min_gap_bays = _read_int(data, "lift_min_gap_bays", 0, MAX_LIFT_GAP) if data.has("lift_min_gap_bays") else DEFAULT_LIFT_GAP
	var economy: Dictionary = _read_dict(data, "economy")
	starting_balance = _read_int(economy, "starting_balance", 0, MAX_MONEY)
	refund_percent = _read_int(economy, "demolition_refund_percent", 0, 100)
	stair_move_fee = _read_int(economy, "stair_move_fee", 0, MAX_MONEY) if economy.has("stair_move_fee") else DEFAULT_STAIR_MOVE_FEE
	stair_retrofit_fee = _read_int(economy, "stair_retrofit_fee", 0, MAX_MONEY) if economy.has("stair_retrofit_fee") else DEFAULT_STAIR_RETROFIT_FEE
	if not data.has("rooms") or typeof(data["rooms"]) != TYPE_ARRAY:
		errors.append("'rooms' must be an array.")
		return
	for entry: Variant in data["rooms"]:
		if typeof(entry) != TYPE_DICTIONARY:
			errors.append("Each room entry must be an object.")
			continue
		_parse_room(entry)
	if _types.is_empty():
		errors.append("At least one room type is required.")


func _parse_room(entry: Dictionary) -> void:
	var before := errors.size()
	var id := _read_string(entry, "id")
	var type_name := _read_string(entry, "name")
	var category := _read_string(entry, "category")
	var description := _read_string(entry, "description")
	var width := _read_int(entry, "width_bays", 1, plot_width if plot_width > 0 else MAX_PLOT_WIDTH)
	var cost := _read_int(entry, "cost", 1, MAX_MONEY)
	var min_floor := _read_int(entry, "min_floor", -MAX_BASEMENT_FLOORS, MAX_FLOORS - 1)
	var max_floor := _read_int(entry, "max_floor", -MAX_BASEMENT_FLOORS, MAX_FLOORS - 1)
	var kind := RoomType.KIND_ROOM
	var min_h := 1
	var max_h := 1
	var per_floor := 0
	var upkeep_floor := 0
	var car_capacity := 0
	var seconds_per_floor := 0
	var rent := 0
	var upkeep := 0
	var occupants := 0
	var capacity := 0
	var per_guest := 0
	if schema >= 2:
		rent = _read_int(entry, "rent_per_day", 0, MAX_MONEY)
		upkeep = _read_int(entry, "upkeep_per_day", 0, MAX_MONEY)
		occupants = _read_int(entry, "occupants", 0, 100)
		capacity = _read_int(entry, "guests_per_day", 0, 10000)
		per_guest = _read_int(entry, "revenue_per_guest", 0, 1_000_000)
		# Optional structure fields (absent = an ordinary one-storey room).
		if entry.has("kind"):
			kind = _read_string(entry, "kind")
			if not RoomType.KINDS.has(kind):
				errors.append("Room '%s': kind must be one of %s." % [id, RoomType.KINDS])
		match kind:
			RoomType.KIND_STAIRS:
				min_h = 2
				max_h = 2
			RoomType.KIND_LIFT:
				min_h = _read_int(entry, "min_height", 2, MAX_FLOORS + MAX_BASEMENT_FLOORS)
				max_h = _read_int(entry, "max_height", 2, MAX_FLOORS + MAX_BASEMENT_FLOORS)
				per_floor = _read_int(entry, "cost_per_floor", 0, MAX_MONEY)
				upkeep_floor = _read_int(entry, "upkeep_per_floor", 0, MAX_MONEY)
				car_capacity = _read_int(entry, "car_capacity", 1, 100)
				seconds_per_floor = _read_int(entry, "seconds_per_floor", 1, 60)
				if max_h < min_h:
					errors.append("Room '%s': max_height is below min_height." % id)
		if kind != RoomType.KIND_ROOM and max_floor - min_floor + 1 < min_h:
			errors.append("Room '%s': its floor range is too small for its height." % id)
	var may_pass := false
	if entry.has("shaft_may_pass"):
		if typeof(entry["shaft_may_pass"]) != TYPE_BOOL:
			errors.append("Room '%s': shaft_may_pass must be true or false." % id)
		else:
			may_pass = entry["shaft_may_pass"]
			if may_pass and kind != RoomType.KIND_ROOM:
				errors.append("Room '%s': only ordinary rooms can let a lift shaft pass." % id)
	var stairs_pass := false
	if entry.has("stairs_may_pass"):
		if typeof(entry["stairs_may_pass"]) != TYPE_BOOL:
			errors.append("Room '%s': stairs_may_pass must be true or false." % id)
		else:
			stairs_pass = entry["stairs_may_pass"]
			if stairs_pass and kind != RoomType.KIND_ROOM:
				errors.append("Room '%s': only ordinary rooms can let a stair flight pass." % id)
	# M3: optional per-tower limit and founder base (absent = no limit, not his base).
	# L1: optional café lunch capacity (absent = takes no lunch guests).
	var lunch_capacity := 0
	if entry.has("lunch_capacity"):
		lunch_capacity = _read_int(entry, "lunch_capacity", 0, MAX_LUNCH_CAPACITY)
		if lunch_capacity > 0 and (kind != RoomType.KIND_ROOM or occupants > 0 or capacity <= 0):
			errors.append("Room '%s': only a room that takes guests (a café) can take lunch guests." % id)
	var max_per_tower := 0
	if entry.has("max_per_tower"):
		max_per_tower = _read_int(entry, "max_per_tower", 1, MAX_PER_TOWER)
	var founder_base := false
	if entry.has("founder_base"):
		if typeof(entry["founder_base"]) != TYPE_BOOL:
			errors.append("Room '%s': founder_base must be true or false." % id)
		else:
			founder_base = entry["founder_base"]
			if founder_base and (kind != RoomType.KIND_ROOM or occupants > 0 or capacity > 0):
				errors.append("Room '%s': the founder's base is an ordinary room with no tenants or visitors." % id)
	var short_name := ""
	if entry.has("short_name"):
		if typeof(entry["short_name"]) != TYPE_STRING or String(entry["short_name"]).strip_edges().is_empty() \
				or String(entry["short_name"]).length() > MAX_SHORT_NAME:
			errors.append("Room '%s': short_name must be text of 1 to %d characters." % [id, MAX_SHORT_NAME])
		else:
			short_name = String(entry["short_name"]).strip_edges()
	if not id.is_empty() and not id.is_valid_ascii_identifier():
		errors.append("Room id '%s' must be a lowercase identifier." % id)
	if _types.has(id):
		errors.append("Duplicate room id '%s'." % id)
	if max_floor < min_floor:
		errors.append("Room '%s': max_floor is below min_floor." % id)
	if floor_count > 0 and max_floor >= floor_count:
		errors.append("Room '%s': max_floor %d exceeds plot floors." % [id, max_floor])
	if min_floor < -basement_floors:
		errors.append("Room '%s': min_floor %d is below the deepest basement." % [id, min_floor])
	if errors.size() != before:
		return
	var t := RoomType.new(id, type_name, category, width, cost, min_floor, max_floor, description)
	t.rent_per_day = rent
	t.upkeep_per_day = upkeep
	t.occupants = occupants
	t.capacity = capacity
	t.revenue_per_guest = per_guest
	t.kind = kind
	t.min_height = min_h
	t.max_height = max_h
	t.cost_per_floor = per_floor
	t.upkeep_per_floor = upkeep_floor
	t.car_capacity = car_capacity
	t.seconds_per_floor = seconds_per_floor
	t.shaft_may_pass = may_pass
	t.stairs_may_pass = stairs_pass
	t.max_per_tower = max_per_tower
	t.lunch_capacity = lunch_capacity
	t.founder_base = founder_base
	t.short_name = short_name
	_types[id] = t
	_type_order.append(id)


func lowest_floor() -> int:
	return -basement_floors


func top_floor() -> int:
	return floor_count - 1


func has_floor(floor_index: int) -> bool:
	return floor_index >= -basement_floors and floor_index < floor_count


func has_type(type_id: String) -> bool:
	return _types.has(type_id)


func get_type(type_id: String) -> RoomType:
	return _types.get(type_id, null)


## Room type ids in catalogue order (the order of the rules file).
func type_ids() -> Array[String]:
	return _type_order.duplicate()


## Deterministic demolition refund for a structure of the given type and height
## (height <= 0 means the type's default height).
func refund_for(type_id: String, height: int = 0) -> int:
	var t := get_type(type_id)
	if t == null:
		return 0
	return (t.cost_for(height if height > 0 else t.default_height()) * refund_percent) / 100


## Refund for removing `floors` storeys from a lift shaft (shortening it).
func shorten_refund_for(type_id: String, floors: int) -> int:
	var t := get_type(type_id)
	if t == null or floors <= 0:
		return 0
	return (t.cost_per_floor * floors * refund_percent) / 100


# --- strict readers -------------------------------------------------------------------------

func _read_dict(data: Dictionary, key: String) -> Dictionary:
	if not data.has(key) or typeof(data[key]) != TYPE_DICTIONARY:
		errors.append("'%s' must be an object." % key)
		return {}
	return data[key]


func _read_string(data: Dictionary, key: String) -> String:
	if not data.has(key) or typeof(data[key]) != TYPE_STRING or String(data[key]).strip_edges().is_empty():
		errors.append("'%s' must be a non-empty string." % key)
		return ""
	return String(data[key])


func _read_int(data: Dictionary, key: String, min_value: int, max_value: int) -> int:
	if not data.has(key):
		errors.append("'%s' is missing." % key)
		return 0
	var result := JsonInt.to_int(data[key])
	if not result.ok:
		errors.append("'%s' must be a whole number." % key)
		return 0
	if result.value < min_value or result.value > max_value:
		errors.append("'%s' must be between %d and %d." % [key, min_value, max_value])
		return 0
	return result.value
