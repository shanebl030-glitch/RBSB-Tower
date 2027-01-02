## Authoritative, deterministic tower state: structure, money ledger and the game clock.
##
## TowerState knows nothing about rendering, input or files. All mutations go through
## validated methods that either apply completely or leave the state untouched.
##
## Placement rules (enforced for building, undo/redo and save restoration):
##   * the room type exists;
##   * the room lies fully inside the plot (0 <= bay, bay + width <= plot width, floor in range,
##     where basements are negative floors);
##   * the room type allows that floor (multi-storey stairs and lift shafts: every storey);
##   * it does not overlap any existing room on any storey it spans, with one exception (U3): a
##     lift shaft may share cells with a lobby (two layers: the shaft layer and the base layer);
##   * every connected lobby keeps an entrance: a run of at least 2 adjacent bays not covered by
##     a shaft (U3-E), checked on the layout that results from every change;
##   * a structure entirely above ground rests on built space: every bay beneath its lowest
##     storey is occupied (no overhangs or floating rooms); one entirely underground hangs from
##     built space: every bay above its highest storey is occupied (basements are dug under
##     built space); one that spans the ground floor is anchored by the ground;
##   * the balance covers its cost (the balance can never become negative).
## Demolition is refused while any room depends on the room being removed: a structure resting on
## or hanging from a cell blocks only if that cell would be left empty (actual support after the
## change). A lobby is never demolished while a shaft stands in it (L3).
##
## Money ledger: balance = starting balance - spent + refunded + income - expenses.
class_name TowerState
extends RefCounted

signal room_added(room: RoomInstance)
signal room_removed(room: RoomInstance)
signal money_changed(balance: int)
## Emitted after any successful mutation.
signal changed

var rules: GameRules
var balance: int = 0
var total_spent: int = 0
var total_refunded: int = 0
## Money earned and paid by the running simulation (rent, café takings, running costs).
var total_income: int = 0
var total_expenses: int = 0
## Game clock (seconds since day 1, 00:00).
var clock := SimClock.new()
## Increments on every mutation; used to track unsaved changes.
var revision: int = 0
## Bumped whenever a structure is added, removed or resized (not for money changes), so the
## people simulation knows when to rebuild its routes. Not saved.
var layout_revision: int = 0
## B3.3: true once any lift shaft has had a floor skipped in this tower (now or in the game it was
## loaded from). The tower is then saved as format 12 for good (SaveCodec.version_for), so a slot
## steps up once. Implied by a format 12 file.
var zoning_used: bool = false

var _rooms: Dictionary[int, RoomInstance] = {}
var _cells: Dictionary[Vector2i, int] = {} # base layer: (bay, floor) -> room id (everything but lifts)
var _shaft_cells: Dictionary[Vector2i, int] = {} # shaft layer: (bay, floor) -> lift shaft id
## IS1: stair layer, (bay, floor) -> flight id. A flight shares cells only with rooms that let it
## pass (stairs_may_pass); where no room shares them it is still the cell's base occupant.
var _stair_cells: Dictionary[Vector2i, int] = {}
var _next_id: int = 1
## U4 §6.2: grandfathered lift pairs closer than rules.lift_min_gap_bays, found when an older
## save was loaded. Vector2i(lower id, higher id) -> Vector2i(first floor, last floor) of the
## floors they may share. Shrinks to the shared floors after every change, is pruned when the
## pair stops sharing a floor or stops being close, and never grows except by undo.
var _close: Dictionary[Vector2i, Vector2i] = {}


func _init(p_rules: GameRules) -> void:
	assert(p_rules != null and p_rules.is_valid())
	rules = p_rules
	balance = rules.starting_balance


# --- queries --------------------------------------------------------------------------------

func room_count() -> int:
	return _rooms.size()


func next_id() -> int:
	return _next_id


func get_room(room_id: int) -> RoomInstance:
	return _rooms.get(room_id, null)


## Rooms sorted by floor, bay, then id (deterministic order for saving and drawing; the id only
## matters for a shaft and a lobby that share their first cell, U3).
func rooms() -> Array[RoomInstance]:
	var list: Array[RoomInstance] = []
	list.assign(_rooms.values())
	list.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool:
		if a.floor_index != b.floor_index:
			return a.floor_index < b.floor_index
		return a.bay < b.bay or (a.bay == b.bay and a.id < b.id))
	return list


## The structure a pointer on this cell targets: the shaft where one stands (U3-D), else a stair
## flight (IS1: it stands in front of a room it passes through), else the room (null when empty).
func room_at(bay: int, floor_index: int) -> RoomInstance:
	var shaft := shaft_at(bay, floor_index)
	if shaft != null:
		return shaft
	var flight := stairs_at(bay, floor_index)
	return flight if flight != null else base_at(bay, floor_index)


## The base-layer occupant (any structure but a lift shaft): the room on this cell, else the stair
## flight on it, or null.
func base_at(bay: int, floor_index: int) -> RoomInstance:
	var key := Vector2i(bay, floor_index)
	var id: int = _cells.get(key, -1)
	if id == -1:
		id = _stair_cells.get(key, -1)
	return _rooms[id] if id != -1 else null


## IS1: the stair flight on this cell, or null.
func stairs_at(bay: int, floor_index: int) -> RoomInstance:
	var id: int = _stair_cells.get(Vector2i(bay, floor_index), -1)
	return _rooms[id] if id != -1 else null


## The lift shaft on this cell, or null.
func shaft_at(bay: int, floor_index: int) -> RoomInstance:
	var id: int = _shaft_cells.get(Vector2i(bay, floor_index), -1)
	return _rooms[id] if id != -1 else null


## Every structure on this cell: the room first, then a stair flight, then the shaft.
func rooms_at(bay: int, floor_index: int) -> Array[RoomInstance]:
	var out: Array[RoomInstance] = []
	var key := Vector2i(bay, floor_index)
	for layer: Dictionary[Vector2i, int] in [_cells, _stair_cells]:
		var id: int = layer.get(key, -1)
		if id != -1:
			out.append(_rooms[id])
	var shaft := shaft_at(bay, floor_index)
	if shaft != null:
		out.append(shaft)
	return out


func is_occupied(bay: int, floor_index: int) -> bool:
	var key := Vector2i(bay, floor_index)
	return _cells.has(key) or _shaft_cells.has(key) or _stair_cells.has(key)


## IS1: true when a stair flight shares a cell with a room (the save then needs format 18).
func has_stairs_crossing() -> bool:
	for c: Vector2i in _stair_cells:
		if _cells.has(c):
			return true
	return false


## True when a shaft passes through any room other than a lobby (the save then needs format 9).
func has_room_crossing() -> bool:
	for c: Vector2i in _shaft_cells:
		var id: int = _cells.get(c, -1)
		if id != -1 and _rooms[id].type_id != LOBBY_TYPE:
			return true
	return false


## True when any shaft shares a cell with a room (the save then needs format 8 or 9).
func has_overlap() -> bool:
	for c: Vector2i in _shaft_cells:
		if _cells.has(c):
			return true
	return false


func highest_floor() -> int:
	var top := -1
	for r: RoomInstance in _rooms.values():
		top = maxi(top, r.top_floor())
	return top


## Deepest built floor (0 if there are no basement rooms).
func lowest_floor() -> int:
	var low := 0
	for r: RoomInstance in _rooms.values():
		low = mini(low, r.floor_index)
	return low


## The floor a room at `floor_index` must stand on (above ground) or hang from (basement).
## Not meaningful for the ground floor, which stands on the ground and needs no support.
static func support_floor(floor_index: int) -> int:
	return floor_index - 1 if floor_index > 0 else floor_index + 1


## The storey whose cells must be built for a structure spanning bottom..top to be supported,
## or null-equivalent `NO_SUPPORT_NEEDED` when it spans (and is anchored by) the ground floor.
const NO_SUPPORT_NEEDED := 1 << 30
static func support_floor_for_span(bottom: int, top: int) -> int:
	# (see support_depth for the load order this implies)
	if bottom > 0:
		return bottom - 1
	if top < 0:
		return top + 1
	return NO_SUPPORT_NEEDED


## Load-order key: 0 for structures anchored by the ground (spanning floor 0), otherwise how
## far the support storey is from the ground plus one. Anything a structure rests on or hangs
## from always has a strictly smaller key, so restoring in ascending key order always finds
## the support already in place.
static func support_depth(bottom: int, top: int) -> int:
	if bottom > 0:
		return bottom
	if top < 0:
		return -top
	return 0


func count_by_type() -> Dictionary[String, int]:
	var counts: Dictionary[String, int] = {}
	for id: String in rules.type_ids():
		counts[id] = 0
	for r: RoomInstance in _rooms.values():
		counts[r.type_id] = counts.get(r.type_id, 0) + 1
	return counts


## Structures that depend on the given one: anything resting on it (above ground) or hanging
## under it (basements). A structure depends on `room` when any cell of its support storey
## belongs to `room`.
func rooms_supported_by(room: RoomInstance) -> Array[RoomInstance]:
	return _dependents_on_cells(_only(room.id), _cells_of(room))


# --- connected lobbies (slice L, owner decisions L1–L3, PR #3 8028307342) --------------------------

const LOBBY_TYPE := "lobby"


## The connected lobby containing `room_id`: every lobby section on its floor joined end to end
## with it (each section's end bay is the next one's first bay), sorted by bay. Derived from the
## rooms on every call, so it never needs saving, does not depend on build order, and a bridge
## or its undo joins or splits groups by itself. Any other room is its own group; an unknown id
## gives an empty group.
func lobby_group(room_id: int) -> Array[RoomInstance]:
	var group: Array[RoomInstance] = []
	var room := get_room(room_id)
	if room == null:
		return group
	if room.type_id != LOBBY_TYPE:
		group.append(room)
		return group
	var first := room
	while true:
		var left := base_at(first.bay - 1, first.floor_index)
		if left == null or left.type_id != LOBBY_TYPE or left.floor_index != room.floor_index or left.end_bay() != first.bay:
			break
		first = left
	var r := first
	while r != null:
		group.append(r)
		var right := base_at(r.end_bay(), r.floor_index)
		if right == null or right.type_id != LOBBY_TYPE or right.floor_index != room.floor_index or right.bay != r.end_bay():
			break
		r = right
	return group


## "Lobby, bays 0–17 (3 sections)" for a connected lobby (sorted by bay).
func lobby_title(group: Array[RoomInstance]) -> String:
	if group.is_empty():
		return "Lobby"
	var first := group[0]
	var last := group[group.size() - 1]
	var sections := "1 section" if group.size() == 1 else "%d sections" % group.size()
	return "Lobby, bays %d–%d (%s)" % [first.bay, last.end_bay() - 1, sections]


## Everything in the way of removing the whole group, sorted by id: every shaft standing in it
## (L3, unconditional) and every room that would be left unsupported (resting on a cell of the
## group, or hanging below one, that nothing else would hold).
func group_blockers(group: Array[RoomInstance]) -> Array[RoomInstance]:
	var in_group: Dictionary[int, bool] = {}
	var cells: Array[Vector2i] = []
	for r: RoomInstance in group:
		in_group[r.id] = true
		cells.append_array(_cells_of(r))
	var seen: Dictionary[int, bool] = {}
	var blockers: Array[RoomInstance] = []
	for other: RoomInstance in shafts_in_group(group) + _dependents_on_cells(in_group, cells):
		if in_group.has(other.id) or seen.has(other.id):
			continue
		seen[other.id] = true
		blockers.append(other)
	blockers.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool: return a.id < b.id)
	return blockers


# --- lifts inside lobbies: entrances and navigation (U3, §12.15, U3-A to U3-E) ---------------------

## Bays in a free run needed for an entrance: room for the revolving door and a person.
const ENTRANCE_MIN_BAYS := 2


## The entrance of a lobby section on the current layout: Vector3i(first bay, bays, x), where x
## (sim units) is where people arrive and leave. An uncovered centre keeps exactly today's point;
## otherwise the middle of the free run of at least 2 bays nearest the centre (ties go left).
## Bays 0 and x -1 when shafts leave no such run (the section then has no entrance).
func _entrance_of(section: RoomInstance, removing: Dictionary, adding: Array[RoomInstance], min_bays: int = ENTRANCE_MIN_BAYS) -> Vector3i:
	var f := section.floor_index
	var centre := TransportNetwork.bay_center_x(section.bay, section.width)
	var unit := TransportNetwork.X_UNITS_PER_BAY
	var runs: Array[Vector2i] = []
	var start := -1
	for b in range(section.bay, section.end_bay() + 1):
		var free := b < section.end_bay() and not _covered_by_shaft(b, f, removing, adding)
		if free and start == -1:
			start = b
		elif not free and start != -1:
			runs.append(Vector2i(start, b - start))
			start = -1
	var best := Vector3i(section.bay, 0, -1)
	var best_distance := -1
	for run: Vector2i in runs:
		if run.y < min_bays:
			continue
		# The centre point stays where it is when every bay it touches lies in this run.
		var lo := (centre - 1) / unit if centre % unit == 0 else centre / unit
		var hi := centre / unit
		if lo >= run.x and hi < run.x + run.y:
			return Vector3i(run.x, run.y, centre)
		var mid := (2 * run.x + run.y) * unit / 2
		var distance := absi(mid - centre)
		if best_distance == -1 or distance < best_distance:
			best_distance = distance
			best = Vector3i(run.x, run.y, mid)
	return best


## Whether a lift shaft or (IS1) a stair flight covers the cell on the layout after removing
## `removing` and adding `adding`. Rooms are laid out around both, and a lobby's entrance needs
## bays neither covers.
func _covered_by_shaft(bay: int, floor_index: int, removing: Dictionary, adding: Array[RoomInstance]) -> bool:
	var key := Vector2i(bay, floor_index)
	for layer: Dictionary[Vector2i, int] in [_shaft_cells, _stair_cells]:
		var id: int = layer.get(key, -1)
		if id != -1 and not removing.has(id):
			return true
	for r: RoomInstance in adding:
		if rules.get_type(r.type_id).is_transport() and r.spans_floor(floor_index) and bay >= r.bay and bay < r.end_bay():
			return true
	return false


## The entrance span of a lobby section: Vector2i(first bay, bays); bays 0 = no entrance.
func entrance_span(section: RoomInstance) -> Vector2i:
	var e := _entrance_of(section, {}, [] as Array[RoomInstance])
	return Vector2i(e.x, e.y)


## Where people arrive at and leave a lobby section (sim x units), or -1 when it has no entrance.
func entrance_point(section: RoomInstance) -> int:
	return _entrance_of(section, {}, [] as Array[RoomInstance]).z


## U4 §5/§15: where people arrive at and leave a room (sim x units). A lobby section uses its
## entrance; any other room its centre while uncovered, otherwise the middle of the uncovered
## stretch nearest the centre (ties go left). The simulation and the drawing both use this.
func arrival_point(room: RoomInstance) -> int:
	if room.type_id == LOBBY_TYPE:
		return entrance_point(room)
	if rules.get_type(room.type_id).is_transport():
		return TransportNetwork.bay_center_x(room.bay, room.width)
	var x := _entrance_of(room, {}, [] as Array[RoomInstance], 1).z
	return x if x >= 0 else TransportNetwork.bay_center_x(room.bay, room.width)


## The uncovered stretches of a room on its floor: Vector2i(first bay, bays), left to right.
func free_stretches(room: RoomInstance) -> Array[Vector2i]:
	var runs: Array[Vector2i] = []
	var start := -1
	for b in range(room.bay, room.end_bay() + 1):
		var free := b < room.end_bay() and not _covered_by_shaft(b, room.floor_index, {}, [] as Array[RoomInstance])
		if free and start == -1:
			start = b
		elif not free and start != -1:
			runs.append(Vector2i(start, b - start))
			start = -1
	return runs


## U4 §15.1: on the layout after removing `removing` and adding `adding`, every room a shaft may
## pass (other than lobbies, which keep the entrance rule) keeps at least one uncovered bay.
## Only the rooms the change touches are checked unless `all` is set.
func _floor_space_check(removing: Dictionary, adding: Array[RoomInstance], all: bool = false) -> ActionResult:
	var candidates: Array[RoomInstance] = []
	var seen: Dictionary[int, bool] = {}
	var consider := func(r: RoomInstance) -> void:
		if r == null or removing.has(r.id) or seen.has(r.id) or r.type_id == LOBBY_TYPE:
			return
		if not rules.get_type(r.type_id).shaft_may_pass:
			return
		seen[r.id] = true
		candidates.append(r)
	if all:
		for r: RoomInstance in _rooms.values():
			consider.call(r)
	for a: RoomInstance in adding:
		var t := rules.get_type(a.type_id)
		if t.is_lift():
			for f in range(a.floor_index, a.top_floor() + 1):
				for b in range(a.bay, a.end_bay()):
					var id: int = _cells.get(Vector2i(b, f), -1)
					if id != -1:
						consider.call(_rooms[id])
		else:
			consider.call(a)
	for r: RoomInstance in candidates:
		var open := false
		for b in range(r.bay, r.end_bay()):
			if not _covered_by_shaft(b, r.floor_index, removing, adding):
				open = true
				break
		if open:
			continue
		var shafts: Array[RoomInstance] = []
		var ids: Dictionary[int, bool] = {}
		for b in range(r.bay, r.end_bay()):
			var sid: int = _shaft_cells.get(Vector2i(b, r.floor_index), -1)
			if sid != -1 and not removing.has(sid) and not ids.has(sid):
				ids[sid] = true
				shafts.append(_rooms[sid])
			for a: RoomInstance in adding:
				if rules.get_type(a.type_id).is_lift() and a.spans_floor(r.floor_index) and b >= a.bay and b < a.end_bay() and not ids.has(a.id):
					ids[a.id] = true
					shafts.append(a)
		var names := PackedStringArray()
		for sh: RoomInstance in shafts:
			names.append("%s (bays %d–%d)" % [rules.get_type(sh.type_id).display_name, sh.bay, sh.end_bay() - 1])
		var refused: ActionResult
		var room_is_new := adding.has(r)
		var title := "%s (bays %d–%d)" % [rules.get_type(r.type_id).display_name, r.bay, r.end_bay() - 1]
		if room_is_new:
			refused = ActionResult.failure(ActionResult.Code.NO_FLOOR_SPACE,
					"No floor space left: %s cover all of it." % " and ".join(names))
			refused.blockers = shafts
		else:
			refused = ActionResult.failure(ActionResult.Code.NO_FLOOR_SPACE,
					"This would leave %s with no floor space: a room needs at least 1 bay no lift covers." % title)
			refused.blockers = [r] as Array[RoomInstance]
		return refused
	return ActionResult.success("")


# --- lift spacing (U4 §4.2, R1 = 3 clear bays; grandfathered pairs §6.2) ------------------------

## Clear bays between two structures edge to edge (-1 when their bays overlap).
static func clear_bays(a: RoomInstance, b: RoomInstance) -> int:
	if a.end_bay() <= b.bay:
		return b.bay - a.end_bay()
	if b.end_bay() <= a.bay:
		return a.bay - b.end_bay()
	return -1


## The floors two structures share: Vector2i(first, last), or x > y when they share none.
static func shared_floors(a: RoomInstance, b: RoomInstance) -> Vector2i:
	return Vector2i(maxi(a.floor_index, b.floor_index), mini(a.top_floor(), b.top_floor()))


static func _pair_key(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))


## The grandfathered close pairs, canonical: [lower id, higher id, first floor, last floor],
## sorted by ids.
func close_pairs() -> Array:
	var keys: Array[Vector2i] = []
	keys.assign(_close.keys())
	keys.sort_custom(func(x: Vector2i, y: Vector2i) -> bool: return x.x < y.x or (x.x == y.x and x.y < y.y))
	var out: Array = []
	for k: Vector2i in keys:
		out.append([k.x, k.y, _close[k].x, _close[k].y])
	return out


## A copy of the pair table, for the history (undo restores it exactly).
func close_pairs_snapshot() -> Dictionary[Vector2i, Vector2i]:
	return _close.duplicate()


## Every other shaft that `shaft` (placed or planned; id -1 when new) would be too close to on a
## floor they share, judged with the pair table `pairs`, by bay.
func _too_close(shaft: RoomInstance, ignore_id: int, pairs: Dictionary[Vector2i, Vector2i], removing: Dictionary = {}) -> Array[RoomInstance]:
	var out: Array[RoomInstance] = []
	var gap := rules.lift_min_gap_bays
	if gap <= 0:
		return out
	for other: RoomInstance in _rooms.values():
		if other.id == ignore_id or other.id == shaft.id or removing.has(other.id) or not rules.get_type(other.type_id).is_lift():
			continue
		var shared := shared_floors(shaft, other)
		if shared.x > shared.y:
			continue
		var clear := clear_bays(shaft, other)
		if clear < 0 or clear >= gap:
			continue # overlapping bays are the geometry check's business
		if shaft.id > 0:
			var k := _pair_key(shaft.id, other.id)
			if pairs.has(k) and pairs[k].x <= shared.x and shared.y <= pairs[k].y:
				continue # grandfathered, within its recorded floors
		out.append(other)
	out.sort_custom(func(x: RoomInstance, y: RoomInstance) -> bool: return x.bay < y.bay or (x.bay == y.bay and x.id < y.id))
	return out


func _gap_check(shaft: RoomInstance, ignore_id: int = -1, pairs: Variant = null, removing: Dictionary = {}) -> ActionResult:
	var table: Dictionary[Vector2i, Vector2i] = _close
	if pairs != null:
		table = pairs
	var near := _too_close(shaft, ignore_id, table, removing)
	if near.is_empty():
		return ActionResult.success("")
	var other := near[0]
	var shared := shared_floors(shaft, other)
	var floors := "floor %s" % Floors.label(shared.x) if shared.x == shared.y else "floors %s–%s" % [Floors.label(shared.x), Floors.label(shared.y)]
	var refused := ActionResult.failure(ActionResult.Code.LIFT_TOO_CLOSE,
			"Too close to %s (bays %d–%d) on %s: needs %d clear bays, has %d." % [
				rules.get_type(other.type_id).display_name, other.bay, other.end_bay() - 1, floors,
				rules.lift_min_gap_bays, clear_bays(shaft, other)])
	refused.blockers = near
	return refused


## Brings the pair table up to date with the layout: each range shrinks to the floors the pair
## shares now; pairs that no longer share a floor, are no longer close, or lost a shaft go.
func _normalise_close() -> void:
	var gap := rules.lift_min_gap_bays
	for k: Vector2i in _close.keys():
		var a: RoomInstance = _rooms.get(k.x, null)
		var b: RoomInstance = _rooms.get(k.y, null)
		if a == null or b == null:
			_close.erase(k)
			continue
		var shared := shared_floors(a, b)
		var clear := clear_bays(a, b)
		if shared.x > shared.y or clear < 0 or clear >= gap:
			_close.erase(k)
			continue
		var r := _close[k]
		var lo := maxi(r.x, shared.x)
		var hi := mini(r.y, shared.y)
		if lo > hi:
			_close.erase(k)
		else:
			_close[k] = Vector2i(lo, hi)


## Every pair of shafts on shared floors closer than the gap, with those floors (used on load:
## older layouts are grandfathered as they are, §6.2).
func grandfather_close_pairs() -> void:
	_close.clear()
	var gap := rules.lift_min_gap_bays
	var lifts: Array[RoomInstance] = []
	for r: RoomInstance in _rooms.values():
		if rules.get_type(r.type_id).is_lift():
			lifts.append(r)
	for i in lifts.size():
		for j in range(i + 1, lifts.size()):
			var a := lifts[i]
			var b := lifts[j]
			var shared := shared_floors(a, b)
			var clear := clear_bays(a, b)
			if shared.x <= shared.y and clear >= 0 and clear < gap:
				_close[_pair_key(a.id, b.id)] = shared


## Validates a stored pair list (format 9) against the loaded layout and the gap that was in
## force when it was written. Returns "" or the problem. The table itself is then rebuilt with
## grandfather_close_pairs() under today's gap (the explicit migration of a changed policy, §15.3).
func validate_close_pairs(list: Variant, stored_gap: int) -> String:
	if typeof(list) != TYPE_ARRAY:
		return "the lift spacing record is not a list"
	var seen: Dictionary[Vector2i, bool] = {}
	for entry: Variant in list:
		if typeof(entry) != TYPE_ARRAY or (entry as Array).size() != 4:
			return "a lift spacing entry is malformed"
		var v: Array[int] = []
		for item: Variant in entry:
			var n := JsonInt.to_int(item)
			if not n.ok:
				return "a lift spacing entry is malformed"
			v.append(n.value)
		if v[0] >= v[1]:
			return "a lift spacing entry is not in canonical order"
		var k := Vector2i(v[0], v[1])
		if seen.has(k):
			return "a lift spacing entry is repeated"
		seen[k] = true
		var a: RoomInstance = _rooms.get(v[0], null)
		var b: RoomInstance = _rooms.get(v[1], null)
		if a == null or b == null or not rules.get_type(a.type_id).is_lift() or not rules.get_type(b.type_id).is_lift():
			return "a lift spacing entry names a shaft that does not exist"
		if v[2] > v[3] or not rules.has_floor(v[2]) or not rules.has_floor(v[3]):
			return "a lift spacing entry has an invalid floor range"
		var shared := shared_floors(a, b)
		var clear := clear_bays(a, b)
		if shared.x > shared.y or clear < 0 or clear >= stored_gap:
			return "a lift spacing entry lists shafts that are not too close"
		if shared.x < v[2] or shared.y > v[3]:
			return "two lift shafts share floors beyond their recorded spacing exception"
	for r: RoomInstance in _rooms.values():
		if not rules.get_type(r.type_id).is_lift():
			continue
		for o: RoomInstance in _rooms.values():
			if o.id <= r.id or not rules.get_type(o.type_id).is_lift():
				continue
			var shared := shared_floors(r, o)
			var clear := clear_bays(r, o)
			if shared.x <= shared.y and clear >= 0 and clear < stored_gap and not seen.has(_pair_key(r.id, o.id)):
				return "two lift shafts are closer than %d bays without a recorded exception" % stored_gap
	return ""


## U3-E on the layout that would result from removing the `removing` ids and adding `adding`
## (new or changed structures): every connected lobby must keep at least one entrance.
func _entrance_check(removing: Dictionary, adding: Array[RoomInstance]) -> ActionResult:
	var lobbies: Array[RoomInstance] = []
	for r: RoomInstance in _rooms.values():
		if r.type_id == LOBBY_TYPE and not removing.has(r.id):
			lobbies.append(r)
	for r: RoomInstance in adding:
		if r.type_id == LOBBY_TYPE:
			lobbies.append(r)
	if lobbies.is_empty():
		return ActionResult.success("")
	lobbies.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool:
		return a.floor_index < b.floor_index or (a.floor_index == b.floor_index and a.bay < b.bay))
	var group: Array[RoomInstance] = []
	var open := false
	for i in lobbies.size() + 1:
		var r: RoomInstance = lobbies[i] if i < lobbies.size() else null
		var joins := r != null and not group.is_empty() and group[-1].floor_index == r.floor_index and group[-1].end_bay() == r.bay
		if not joins and not group.is_empty():
			if not open:
				return ActionResult.failure(ActionResult.Code.NO_ENTRANCE,
						"This would block every entrance of %s: leave %d free bays." % [lobby_title(group), ENTRANCE_MIN_BAYS])
			group = []
			open = false
		if r != null:
			group.append(r)
			open = open or _entrance_of(r, removing, adding).y > 0
	return ActionResult.success("")


## Every connected lobby the shaft stands in (one shaft can touch two across an empty bay),
## each sorted by bay, ordered by floor then first bay.
func lobby_groups_for_shaft(shaft_id: int) -> Array:
	var shaft := get_room(shaft_id)
	var groups: Array = []
	if shaft == null:
		return groups
	var seen: Dictionary[int, bool] = {}
	for c: Vector2i in _cells_of(shaft):
		var base := base_at(c.x, c.y)
		if base == null or base.type_id != LOBBY_TYPE:
			continue
		var group := lobby_group(base.id)
		if seen.has(group[0].id):
			continue
		seen[group[0].id] = true
		groups.append(group)
	groups.sort_custom(func(a: Array, b: Array) -> bool:
		var ra: RoomInstance = a[0]
		var rb: RoomInstance = b[0]
		return ra.floor_index < rb.floor_index or (ra.floor_index == rb.floor_index and ra.bay < rb.bay))
	return groups


## Every structure that stops `type_id` being placed over bays bay.., floors floor_index..top
## (the cells a lift could share with a lobby are not in the way), by floor, bay, then id. For
## the named, outlined blockers of a refused placement (§12.4).
func _occupants_in_way(type_id: String, bay: int, floor_index: int, top: int, ignore_id: int, allow_layers: bool) -> Array[RoomInstance]:
	var t := rules.get_type(type_id)
	var out: Array[RoomInstance] = []
	var seen: Dictionary[int, bool] = {}
	for f in range(floor_index, top + 1):
		for b in range(bay, bay + t.width_bays):
			var key := Vector2i(b, f)
			for id: int in [_cells.get(key, -1), _shaft_cells.get(key, -1), _stair_cells.get(key, -1)]:
				if id == -1 or id == ignore_id or seen.has(id):
					continue
				var r: RoomInstance = _rooms[id]
				if allow_layers and t.is_lift() and rules.get_type(r.type_id).shaft_may_pass:
					continue # a lift may pass through this room
				if allow_layers and t.is_stairs() and rules.get_type(r.type_id).stairs_may_pass:
					continue # IS1: a flight may pass through this room
				if allow_layers and t.shaft_may_pass and rules.get_type(r.type_id).is_lift():
					continue # this room may be laid around a lift
				seen[id] = true
				out.append(r)
	out.sort_custom(func(x: RoomInstance, y: RoomInstance) -> bool:
		return x.floor_index < y.floor_index or (x.floor_index == y.floor_index and (x.bay < y.bay or (x.bay == y.bay and x.id < y.id))))
	return out


## The connected lobbies a structure over bays bay..bay+width-1, floors floor_index.. would
## stand in, left first (each a lobby group). For the placement tip (§12.4).
func lobby_groups_in_span(bay: int, floor_index: int, width: int, height: int) -> Array:
	var groups: Array = []
	var seen: Dictionary[int, bool] = {}
	for f in range(floor_index, floor_index + height):
		for b in range(bay, bay + width):
			var base := base_at(b, f)
			if base == null or base.type_id != LOBBY_TYPE:
				continue
			var group := lobby_group(base.id)
			if seen.has(group[0].id):
				continue
			seen[group[0].id] = true
			groups.append(group)
	groups.sort_custom(func(x: Array, y: Array) -> bool:
		var rx: RoomInstance = x[0]
		var ry: RoomInstance = y[0]
		return rx.floor_index < ry.floor_index or (rx.floor_index == ry.floor_index and rx.bay < ry.bay))
	return groups


## The lift shafts with a cell in bays bay..bay+width-1 on floor floor_index, by bay (then id).
func shafts_in_span(bay: int, floor_index: int, width: int) -> Array[RoomInstance]:
	var out: Array[RoomInstance] = []
	var seen: Dictionary[int, bool] = {}
	for b in range(bay, bay + width):
		var shaft := shaft_at(b, floor_index)
		if shaft != null and not seen.has(shaft.id):
			seen[shaft.id] = true
			out.append(shaft)
	out.sort_custom(func(x: RoomInstance, y: RoomInstance) -> bool: return x.bay < y.bay or (x.bay == y.bay and x.id < y.id))
	return out


## The shafts standing in a lobby group, by bay (then id).
func shafts_in_group(group: Array[RoomInstance]) -> Array[RoomInstance]:
	var out: Array[RoomInstance] = []
	var seen: Dictionary[int, bool] = {}
	for r: RoomInstance in group:
		for c: Vector2i in _cells_of(r):
			var shaft := shaft_at(c.x, c.y)
			if shaft != null and not seen.has(shaft.id):
				seen[shaft.id] = true
				out.append(shaft)
	out.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool: return a.bay < b.bay or (a.bay == b.bay and a.id < b.id))
	return out


## Whole-lobby demolition check (L1): refused as a whole while anything is in the way; else the
## summed refund, checked against the money limit before anything changes.
func _check_demolish_lobby(group: Array[RoomInstance]) -> ActionResult:
	var title := lobby_title(group)
	var blockers := group_blockers(group)
	if not blockers.is_empty():
		var named: PackedStringArray = []
		var ordered := blockers.duplicate()
		ordered.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool:
			return a.floor_index > b.floor_index or (a.floor_index == b.floor_index and a.bay < b.bay))
		for b: RoomInstance in ordered:
			if named.size() == 3:
				named.append("%d more" % (ordered.size() - 3))
				break
			named.append("%s on floor %s" % [rules.get_type(b.type_id).display_name, Floors.label(b.floor_index)])
		var fail := ActionResult.failure(ActionResult.Code.SUPPORTS_ROOMS_ABOVE,
				"Cannot demolish this lobby: %s %s on it, in it or below it. Remove %s first." % [
					", ".join(named), "is" if blockers.size() == 1 else "are", "it" if blockers.size() == 1 else "them"])
		fail.blockers = blockers
		fail.rooms = group.duplicate()
		return fail
	var refund := 0
	for r: RoomInstance in group:
		refund += rules.refund_for(r.type_id, r.height)
	var limit := _account_limit(refund, 0, refund)
	if not limit.is_ok():
		limit.rooms = group.duplicate()
		return limit
	var ok := ActionResult.success("Demolish %s: refund %s" % [title, Money.format(refund)], refund, group[0])
	ok.rooms = group.duplicate()
	return ok


## Removes already-checked rooms as one change: one layout change, one ledger entry.
func _demolish_rooms(group: Array[RoomInstance], refund: int, message: String) -> ActionResult:
	var removed: Array[RoomInstance] = []
	for r: RoomInstance in group:
		var current := get_room(r.id)
		_erase(current)
		removed.append(current)
	balance += refund
	total_refunded += refund
	_after_mutation(true)
	for r: RoomInstance in removed:
		room_removed.emit(r)
	var result := ActionResult.success(message, refund, removed[0].copy())
	for r: RoomInstance in removed:
		result.rooms.append(r.copy())
	return result


## Structures (other than those being removed) whose support storey uses one of the given cells
## that would be left empty once every structure in `removing` (ids) is gone. A cell another
## structure still holds keeps supporting (actual support after the change, U3 R3).
func _dependents_on_cells(removing: Dictionary[int, bool], cells: Array[Vector2i]) -> Array[RoomInstance]:
	var result: Array[RoomInstance] = []
	var seen: Dictionary[int, bool] = {}
	# Candidates: whatever occupies the storey just above or below each cell.
	for c: Vector2i in cells:
		if _held_by_other(c, removing):
			continue
		for f: int in [c.y + 1, c.y - 1]:
			for other: RoomInstance in rooms_at(c.x, f):
				if removing.has(other.id) or seen.has(other.id):
					continue
				var sf := support_floor_for_span(other.floor_index, other.top_floor())
				if sf != c.y or c.x < other.bay or c.x >= other.end_bay():
					continue
				seen[other.id] = true
				result.append(other)
	return result


## True when a structure outside `removing` holds the cell in either layer.
func _held_by_other(c: Vector2i, removing: Dictionary[int, bool]) -> bool:
	var base: int = _cells.get(c, -1)
	if base != -1 and not removing.has(base):
		return true
	var shaft: int = _shaft_cells.get(c, -1)
	if shaft != -1 and not removing.has(shaft):
		return true
	var flight: int = _stair_cells.get(c, -1)
	return flight != -1 and not removing.has(flight)


static func _only(id: int) -> Dictionary[int, bool]:
	var d: Dictionary[int, bool] = {}
	d[id] = true
	return d


func _cells_of(room: RoomInstance) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for f in range(room.floor_index, room.top_floor() + 1):
		for b in range(room.bay, room.end_bay()):
			cells.append(Vector2i(b, f))
	return cells


# --- validation -----------------------------------------------------------------------------

## Checks whether a structure of `type_id` can be built with its lowest storey at (bay, floor),
## spanning `height` storeys (0 = the type's default). Never mutates state.
func check_build(type_id: String, bay: int, floor_index: int, height: int = 0) -> ActionResult:
	var t := rules.get_type(type_id)
	if t != null and height <= 0:
		height = t.default_height()
	# IS1: only a flight is retrofitted through rooms; a new room is never built over a flight.
	var geometry := _check_geometry(type_id, bay, floor_index, height, -1, true, t != null and t.is_stairs())
	if not geometry.is_ok():
		return geometry
	var limit_reached := _limit_check(t)
	if not limit_reached.is_ok():
		return limit_reached
	var planned: Array[RoomInstance] = [RoomInstance.new(-1, type_id, bay, floor_index, t.width_bays, height)]
	if t.is_lift():
		var spacing := _gap_check(planned[0])
		if not spacing.is_ok():
			return spacing
	if t.is_lift() or type_id == LOBBY_TYPE:
		var blocked := _entrance_check({}, planned)
		if not blocked.is_ok():
			return blocked
	if t.is_lift() or t.shaft_may_pass:
		var space := _floor_space_check({}, planned)
		if not space.is_ok():
			return space
	var crossed: Array[RoomInstance] = []
	if t.is_stairs():
		crossed = rooms_crossed_by(planned[0])
		var fit := _stairs_through_check(planned[0], {}, crossed)
		if not fit.is_ok():
			return fit
	var cost := build_cost(type_id, height, crossed.size())
	if balance < cost:
		return ActionResult.failure(ActionResult.Code.INSUFFICIENT_FUNDS,
				"Not enough money: %s needs %s, you have %s." % [t.display_name, Money.format(cost), Money.format(balance)])
	var limit := _account_limit(-cost, cost, 0)
	if not limit.is_ok():
		return limit
	var ok := ActionResult.success("%s: %s" % [t.display_name, Money.format(cost)], -cost)
	if not crossed.is_empty():
		ok.message = "%s: %s (%s + %s retrofit for each room it passes through: %s)" % [t.display_name, Money.format(cost),
				Money.format(t.cost_for(height)), Money.format(rules.stair_retrofit_fee), _describe_list(crossed)]
		ok.rooms = crossed
	return ok


## IS1: the price of a structure; a stair flight pays the retrofit fee for each room it passes
## through on top of its own price.
func build_cost(type_id: String, height: int, rooms_crossed: int) -> int:
	var t := rules.get_type(type_id)
	return t.cost_for(height) + (rooms_crossed * rules.stair_retrofit_fee if t.is_stairs() else 0)


## IS1: the distinct rooms (base layer) a stair flight placed as `flight` would share cells with,
## ordered by floor then bay. Rooms in `removing` are left out.
func rooms_crossed_by(flight: RoomInstance, removing: Dictionary = {}) -> Array[RoomInstance]:
	var out: Array[RoomInstance] = []
	var seen: Dictionary[int, bool] = {}
	for f in range(flight.floor_index, flight.top_floor() + 1):
		for b in range(flight.bay, flight.end_bay()):
			var id: int = _cells.get(Vector2i(b, f), -1)
			if id != -1 and id != flight.id and not removing.has(id) and not seen.has(id):
				seen[id] = true
				out.append(_rooms[id])
	out.sort_custom(func(a: RoomInstance, c: RoomInstance) -> bool:
		return a.floor_index < c.floor_index or (a.floor_index == c.floor_index and a.bay < c.bay))
	return out


## IS1 (§5 items 3-4): a flight `flight` passing through `crossed` must leave every one of them
## all its places at the normal furniture scale (compared with now: a room a lift already
## squeezes may take a flight that costs it nothing more), its access, and a lobby its entrance.
## `removing`: structures taken away first (the flight's old place when it moves).
func _stairs_through_check(flight: RoomInstance, removing: Dictionary, crossed: Array[RoomInstance]) -> ActionResult:
	if crossed.is_empty():
		return ActionResult.success("")
	var adding: Array[RoomInstance] = [flight]
	for r: RoomInstance in crossed:
		if r.type_id == LOBBY_TYPE:
			var blocked := _entrance_check(removing, adding)
			if not blocked.is_ok():
				return blocked
			break
	var reasons: Array[String] = []
	var losing: Array[RoomInstance] = []
	for r: RoomInstance in crossed:
		if r.type_id == LOBBY_TYPE:
			continue
		var before := places_kept(r, removing, [] as Array[RoomInstance])
		var after := places_kept(r, removing, adding)
		var no_access := _entrance_of(r, removing, adding, 1).z < 0
		if after.x < before.x or no_access:
			losing.append(r)
			reasons.append(_lost_places_text(r, after, no_access))
	if losing.is_empty():
		return ActionResult.success("")
	var res := ActionResult.failure(ActionResult.Code.ROOM_LOSES_PLACES,
			"The stairs would cost %s places: %s. Choose bays that leave %s room." % [
				"a room its" if losing.size() == 1 else "rooms their", "; ".join(reasons), "it" if losing.size() == 1 else "them"])
	res.blockers = losing
	return res


## IS1: restoring `adding` (history) around flights that stand in their space now must leave each
## of them every place, as a new flight would require. Checked on a copy; nothing changes.
func _flights_keep_places(adding: Array[RoomInstance]) -> ActionResult:
	var flights: Dictionary[int, bool] = {}
	for a: RoomInstance in adding:
		if rules.get_type(a.type_id).is_transport():
			continue
		for f in range(a.floor_index, a.top_floor() + 1):
			for b in range(a.bay, a.end_bay()):
				var id: int = _stair_cells.get(Vector2i(b, f), -1)
				if id != -1:
					flights[id] = true
	if flights.is_empty():
		return ActionResult.success("")
	var after := layout_copy()
	for a: RoomInstance in adding:
		after._insert(a.copy())
	for id: int in flights:
		var flight: RoomInstance = after._rooms[id]
		var res := after._stairs_through_check(flight, _only(id), after.rooms_crossed_by(flight))
		if not res.is_ok():
			res.message = "Cannot undo: " + res.message
			var mine: Array[RoomInstance] = []
			for r: RoomInstance in res.blockers:
				mine.append(_rooms[r.id] if _rooms.has(r.id) else r)
			res.blockers = mine
			return res
	return ActionResult.success("")


## IS1: Vector2i(places that fit at the normal scale, places the room has) on the layout after
## removing `removing` and adding `adding` (RoomFit; lobbies have none).
func places_kept(r: RoomInstance, removing: Dictionary, adding: Array[RoomInstance]) -> Vector2i:
	var covered: Array[bool] = []
	for b in range(r.bay, r.end_bay()):
		covered.append(_covered_by_shaft(b, r.floor_index, removing, adding))
	return RoomFit.places_kept(r.type_id, r.width, covered)


## IS2: what a room a flight passes through keeps, for the preview ("keeps all 6 desks").
func keeps_text(r: RoomInstance) -> String:
	var n := places_kept(r, {}, [] as Array[RoomInstance]).y
	match r.type_id:
		LOBBY_TYPE:
			return "keeps its entrance"
		"office":
			return "keeps all %d desks" % n
		"cafe":
			return "keeps all %d seats" % n
		"manager_office":
			return "keeps Shano's desk"
	return "keeps all %d home places" % n


func _lost_places_text(r: RoomInstance, kept: Vector2i, no_access: bool) -> String:
	var where := "%s, floor %d (bays %d–%d)" % [rules.get_type(r.type_id).display_name, r.floor_index, r.bay, r.end_bay() - 1]
	if no_access:
		return "%s would have no floor left to enter by" % where
	match r.type_id:
		"office":
			return "%s: room for %d of its %d desks" % [where, kept.x, kept.y]
		"cafe":
			return "%s: room for %d of its %d seats" % [where, kept.x, kept.y]
		"manager_office":
			return "%s would lose its desk" % where
	return "%s: room for %d of its %d home places" % [where, kept.x, kept.y]


## M3: a type limited to N per tower (the Manager's Office: one) is refused once N stand, with
## where the existing one is.
func _limit_check(t: RoomType) -> ActionResult:
	if t.max_per_tower <= 0:
		return ActionResult.success("")
	var found: Array[RoomInstance] = []
	for r: RoomInstance in _rooms.values():
		if r.type_id == t.id:
			found.append(r)
	if found.size() < t.max_per_tower:
		return ActionResult.success("")
	found.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool: return a.id < b.id)
	return ActionResult.failure(ActionResult.Code.LIMIT_REACHED,
			("Only one %s per tower: there is already one on floor %d." % [t.display_name, found[0].floor_index]) if t.max_per_tower == 1
			else "Only %d of %s per tower, and all are built." % [t.max_per_tower, t.display_name])


## Storage-limit policy: every money value (balance and each lifetime total) must stay within
## 0..GameRules.MAX_MONEY, the range a save can hold. A construction action that would breach it
## is refused before anything changes, with an explanation; settle() books only what fits.
func _account_limit(balance_delta: int, spent_delta: int, refunded_delta: int) -> ActionResult:
	var limit := GameRules.MAX_MONEY
	var after: Array[int] = [balance + balance_delta, total_spent + spent_delta, total_refunded + refunded_delta]
	for v: int in after:
		if v < 0 or v > limit:
			return ActionResult.failure(ActionResult.Code.ACCOUNT_LIMIT,
					"Cannot do this: the tower's accounts would pass %s, the largest amount the game can store and save." % Money.format(limit))
	return ActionResult.success("")


## `stairs_layer`: flights and rooms may share cells (false for saves older than format 18).
func _check_geometry(type_id: String, bay: int, floor_index: int, height: int = 1, ignore_id: int = -1,
		allow_layers: bool = true, stairs_layer: bool = true) -> ActionResult:
	var t := rules.get_type(type_id)
	if t == null:
		return ActionResult.failure(ActionResult.Code.UNKNOWN_TYPE, "Unknown room type '%s'." % type_id)
	var top := floor_index + height - 1
	if bay < 0 or bay + t.width_bays > rules.plot_width or not rules.has_floor(floor_index) or not rules.has_floor(top):
		return ActionResult.failure(ActionResult.Code.OUT_OF_BOUNDS, "%s does not fit inside the plot here." % t.display_name)
	if not t.allows_height(height):
		return ActionResult.failure(ActionResult.Code.OUT_OF_BOUNDS,
				"%s must span %d to %d floors." % [t.display_name, t.min_height, t.max_height])
	if not t.allows_span(floor_index, height):
		return ActionResult.failure(ActionResult.Code.FLOOR_NOT_ALLOWED,
				"%s: %s." % [t.display_name, t.floor_rule_text()])
	for f in range(floor_index, top + 1):
		for b in range(bay, bay + t.width_bays):
			var key := Vector2i(b, f)
			var base_id: int = _cells.get(key, -1)
			var shaft_id: int = _shaft_cells.get(key, -1)
			var stair_id: int = _stair_cells.get(key, -1)
			base_id = -1 if base_id == ignore_id else base_id
			shaft_id = -1 if shaft_id == ignore_id else shaft_id
			stair_id = -1 if stair_id == ignore_id else stair_id
			if base_id == -1 and shaft_id == -1 and stair_id == -1:
				continue
			# U3/U4: a lift shaft may share a cell with a room that lets shafts pass (lobby, café,
			# office, flat), in either build order. IS1: a stair flight likewise with a room that
			# lets stairs pass (in either order here; check_build refuses a new room over a
			# flight). Stairs and shafts, and two flights, never share.
			var shared_ok := false
			if allow_layers:
				if t.is_lift():
					shared_ok = shaft_id == -1 and stair_id == -1 and rules.get_type(_rooms[base_id].type_id).shaft_may_pass
				elif t.is_stairs():
					shared_ok = stairs_layer and stair_id == -1 and shaft_id == -1 and rules.get_type(_rooms[base_id].type_id).stairs_may_pass
				else:
					shared_ok = base_id == -1 and (shaft_id == -1 or t.shaft_may_pass) and (stair_id == -1 or (stairs_layer and t.stairs_may_pass))
			if not shared_ok:
				var order: Array[int] = [base_id, stair_id, shaft_id]
				if t.is_lift():
					order = [shaft_id, stair_id, base_id]
				elif t.is_stairs():
					order = [stair_id, shaft_id, base_id]
				var occupant: RoomInstance = null
				for id: int in order:
					if id != -1:
						occupant = _rooms[id]
						break
				var refused := ActionResult.failure(ActionResult.Code.OVERLAP,
						"Space is occupied by %s." % rules.get_type(occupant.type_id).display_name)
				refused.blockers = _occupants_in_way(type_id, bay, floor_index, top, ignore_id, allow_layers)
				return refused
	var support := support_floor_for_span(floor_index, top)
	if support != NO_SUPPORT_NEEDED:
		for b in range(bay, bay + t.width_bays):
			if not _held_by_other(Vector2i(b, support), _only(ignore_id)):
				return ActionResult.failure(ActionResult.Code.UNSUPPORTED,
						("Unsupported: every bay below %s must already be built." if floor_index > 0
						else "A basement room must be dug under built space: every bay above %s must be built.") % t.display_name)
	return ActionResult.success("")


## Checks whether a room can be demolished. Never mutates state.
func check_demolish(room_id: int) -> ActionResult:
	var room := get_room(room_id)
	if room == null:
		return ActionResult.failure(ActionResult.Code.NOT_FOUND, "There is no room there to demolish.")
	if room.type_id == LOBBY_TYPE:
		return _check_demolish_lobby(lobby_group(room_id))
	var above := rooms_supported_by(room)
	if not above.is_empty():
		return ActionResult.failure(ActionResult.Code.SUPPORTS_ROOMS_ABOVE,
				"Cannot demolish: %d room(s) above or below depend on this %s. Remove those first." % [
					above.size(), rules.get_type(room.type_id).display_name])
	var refund := rules.refund_for(room.type_id, room.height)
	var limit := _account_limit(refund, 0, refund)
	if not limit.is_ok():
		return limit
	return ActionResult.success("Demolish %s: refund %s" % [rules.get_type(room.type_id).display_name, Money.format(refund)], refund, room)


# --- mutations ------------------------------------------------------------------------------

func build(type_id: String, bay: int, floor_index: int, height: int = 0) -> ActionResult:
	var check := check_build(type_id, bay, floor_index, height)
	if not check.is_ok():
		return check
	var t := rules.get_type(type_id)
	if height <= 0:
		height = t.default_height()
	var cost := -check.money_delta
	var room := RoomInstance.new(_next_id, type_id, bay, floor_index, t.width_bays, height)
	_next_id += 1
	_insert(room)
	balance -= cost
	total_spent += cost
	_after_mutation(true)
	room_added.emit(room)
	return ActionResult.success("Built %s for %s." % [t.display_name, Money.format(cost)], -cost, room.copy())


func demolish(room_id: int) -> ActionResult:
	var check := check_demolish(room_id)
	if not check.is_ok():
		return check
	var room := get_room(room_id)
	if room.type_id == LOBBY_TYPE:
		return _demolish_rooms(check.rooms, check.money_delta, "Demolished %s. Refund %s." % [lobby_title(check.rooms), Money.format(check.money_delta)])
	var refund := rules.refund_for(room.type_id, room.height)
	_erase(room)
	balance += refund
	total_refunded += refund
	_after_mutation(true)
	room_removed.emit(room)
	return ActionResult.success("Demolished %s. Refund %s." % [rules.get_type(room.type_id).display_name, Money.format(refund)], refund, room.copy())


## Reverses a build exactly: removes the room and returns the full construction cost.
func revert_build(room: RoomInstance, cost: int, pairs: Variant = null) -> ActionResult:
	var existing := get_room(room.id)
	if existing == null or not existing.equals(room):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot undo: the room no longer matches.")
	if not rooms_supported_by(existing).is_empty():
		return ActionResult.failure(ActionResult.Code.SUPPORTS_ROOMS_ABOVE, "Cannot undo: other rooms rest on it.")
	if existing.type_id == LOBBY_TYPE:
		var none: Array[RoomInstance] = []
		var blocked := _entrance_check(_only(existing.id), none)
		if not blocked.is_ok():
			return blocked
	if total_spent < cost:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot undo: spending record mismatch.")
	var limit := _account_limit(cost, -cost, 0)
	if not limit.is_ok():
		return limit
	_erase(existing)
	if pairs != null:
		_close = (pairs as Dictionary[Vector2i, Vector2i]).duplicate()
	balance += cost
	total_spent -= cost
	_after_mutation(true)
	room_removed.emit(existing)
	return ActionResult.success("Undid construction of %s (%s returned)." % [rules.get_type(room.type_id).display_name, Money.format(cost)], cost, room.copy())


## Reverses a demolition exactly: restores the room (same id) and takes back the refund.
func revert_demolish(room: RoomInstance, refund: int) -> ActionResult:
	var rooms: Array[RoomInstance] = [room]
	return revert_demolish_group(rooms, refund)


## Reverses a demolition of one room or a whole connected lobby exactly: every room comes back
## with its id, and the summed refund is taken back. All rooms are validated before any is
## restored; if one cannot be, nothing changes.
## `pairs`: the close-pair table from before the demolition (restored exactly, §6.2).
func revert_demolish_group(rooms: Array[RoomInstance], refund: int, pairs: Variant = null) -> ActionResult:
	if rooms.is_empty():
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot undo: nothing recorded.")
	for room: RoomInstance in rooms:
		if _rooms.has(room.id):
			return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot undo: room id already in use.")
		var t := rules.get_type(room.type_id)
		if t == null or t.width_bays != room.width:
			return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot undo: room definition changed.")
		# The recorded rooms never overlap each other and stand on the ground or on built space
		# outside the group, so each can be checked against the tower as it is now.
		var geometry := _check_geometry(room.type_id, room.bay, room.floor_index, room.height)
		if not geometry.is_ok():
			return geometry
	for room: RoomInstance in rooms:
		if rules.get_type(room.type_id).is_lift():
			var spacing := _gap_check(room, -1, pairs)
			if not spacing.is_ok():
				return spacing
	var blocked := _entrance_check({}, rooms)
	if not blocked.is_ok():
		return blocked
	var space := _floor_space_check({}, rooms)
	if not space.is_ok():
		return space
	var around := _flights_keep_places(rooms)
	if not around.is_ok():
		return around
	if balance < refund or total_refunded < refund:
		return ActionResult.failure(ActionResult.Code.INSUFFICIENT_FUNDS, "Cannot undo: balance cannot cover the refund.")
	var restored: Array[RoomInstance] = []
	for room: RoomInstance in rooms:
		var copy := room.copy()
		_insert(copy)
		_next_id = maxi(_next_id, copy.id + 1)
		restored.append(copy)
	if pairs != null:
		_close = (pairs as Dictionary[Vector2i, Vector2i]).duplicate()
	balance -= refund
	total_refunded -= refund
	_after_mutation(true)
	for copy: RoomInstance in restored:
		room_added.emit(copy)
	var what := lobby_title(rooms) if rooms[0].type_id == LOBBY_TYPE else rules.get_type(rooms[0].type_id).display_name
	var result := ActionResult.success("Undid demolition of %s (%s refund reversed)." % [what, Money.format(refund)], -refund, rooms[0].copy())
	for room: RoomInstance in rooms:
		result.rooms.append(room.copy())
	return result


## Re-applies an undone build (redo), keeping the original room id so later history stays valid.
func reapply_build(room: RoomInstance, cost: int) -> ActionResult:
	if _rooms.has(room.id):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot redo: room id already in use.")
	var t := rules.get_type(room.type_id)
	if t == null or t.width_bays != room.width:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot redo: room definition changed.")
	var check := check_build(room.type_id, room.bay, room.floor_index, room.height)
	if not check.is_ok():
		return check
	if -check.money_delta != cost:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot redo: room definition changed.")
	var restored := room.copy()
	_insert(restored)
	_next_id = maxi(_next_id, restored.id + 1)
	balance -= cost
	total_spent += cost
	_after_mutation(true)
	room_added.emit(restored)
	return ActionResult.success("Redid construction of %s (%s)." % [t.display_name, Money.format(cost)], -cost, room.copy())


# --- lift shafts: extend and shorten ----------------------------------------------------------

## Checks resizing a lift shaft to span new_bottom..new_bottom + new_height - 1. Extending
## costs cost_per_floor per added storey; shortening refunds the refund percentage of
## cost_per_floor per removed storey. The shaft keeps its id and bays. Never mutates state.
func check_resize(room_id: int, new_bottom: int, new_height: int) -> ActionResult:
	var room := get_room(room_id)
	if room == null:
		return ActionResult.failure(ActionResult.Code.NOT_FOUND, "There is no lift shaft there.")
	var t := rules.get_type(room.type_id)
	if not t.is_lift():
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Only lift shafts can be extended or shortened.")
	if new_bottom == room.floor_index and new_height == room.height:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "The lift shaft already has that size.")
	var new_top := new_bottom + new_height - 1
	# The new span must contain at least one storey of the old one (resizing, not moving).
	if new_top < room.floor_index or new_bottom > room.top_floor():
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "A lift shaft can only be extended or shortened, not moved.")
	var geometry := _check_geometry(room.type_id, room.bay, new_bottom, new_height, room.id)
	if not geometry.is_ok():
		return geometry
	# Storeys being removed must not hold anything up.
	var removed: Array[Vector2i] = []
	for f in range(room.floor_index, room.top_floor() + 1):
		if f < new_bottom or f > new_top:
			for b in range(room.bay, room.end_bay()):
				removed.append(Vector2i(b, f))
	var dependents := _dependents_on_cells(_only(room.id), removed)
	if not dependents.is_empty():
		return ActionResult.failure(ActionResult.Code.SUPPORTS_ROOMS_ABOVE,
				"Cannot shorten: %d room(s) rest on or hang from the floors being removed." % dependents.size())
	var resized: Array[RoomInstance] = [RoomInstance.new(room.id, room.type_id, room.bay, new_bottom, room.width, new_height)]
	var spacing := _gap_check(resized[0], room.id)
	if not spacing.is_ok():
		return spacing
	var blocked := _entrance_check(_only(room.id), resized)
	if not blocked.is_ok():
		return blocked
	var space := _floor_space_check(_only(room.id), resized)
	if not space.is_ok():
		return space
	var added := _count_added(room, new_bottom, new_top)
	var removed_floors := _count_removed(room, new_bottom, new_top)
	var spend := t.cost_per_floor * added
	var refund := rules.shorten_refund_for(room.type_id, removed_floors)
	if balance < spend:
		return ActionResult.failure(ActionResult.Code.INSUFFICIENT_FUNDS,
				"Not enough money: extending needs %s, you have %s." % [Money.format(spend), Money.format(balance)])
	var limit := _account_limit(refund - spend, spend, refund)
	if not limit.is_ok():
		return limit
	return ActionResult.success("%s: %s" % [t.display_name, Money.format(refund - spend)], refund - spend)


func _count_added(room: RoomInstance, new_bottom: int, new_top: int) -> int:
	return maxi(room.floor_index - new_bottom, 0) + maxi(new_top - room.top_floor(), 0)


func _count_removed(room: RoomInstance, new_bottom: int, new_top: int) -> int:
	return maxi(new_bottom - room.floor_index, 0) + maxi(room.top_floor() - new_top, 0)


## Resizes a lift shaft (see check_resize). The result's `room` is the shaft after resizing and
## `money_delta` the net money change; `spent` and `refunded` record the ledger parts for undo.
func resize(room_id: int, new_bottom: int, new_height: int) -> ActionResult:
	var check := check_resize(room_id, new_bottom, new_height)
	if not check.is_ok():
		return check
	var room := get_room(room_id)
	var t := rules.get_type(room.type_id)
	var new_top := new_bottom + new_height - 1
	var spend := t.cost_per_floor * _count_added(room, new_bottom, new_top)
	var refund := rules.shorten_refund_for(room.type_id, _count_removed(room, new_bottom, new_top))
	var before := room.copy()
	var after := RoomInstance.new(room.id, room.type_id, room.bay, new_bottom, room.width, new_height)
	# B3.3: skipped floors still inside the span stay skipped; a floor that becomes an end is
	# served (and new floors are served).
	after.skip = skip_within(after, room.skip)
	_replace(before, after)
	balance += refund - spend
	total_spent += spend
	total_refunded += refund
	_after_mutation(true)
	var verb := "Extended" if new_height > before.height else "Shortened"
	var res := ActionResult.success("%s %s to floors %s–%s (%s)." % [verb, t.display_name,
			Floors.label(new_bottom), Floors.label(new_top), Money.format(refund - spend)], refund - spend, after.copy())
	res.spent = spend
	res.refunded = refund
	res.previous = before
	return res


## Undo/redo of a resize: puts the shaft back to `target` and reverses (or re-applies) the
## exact ledger amounts. `spent_delta`/`refunded_delta` are added to the totals (negative to
## reverse). Fully validated; nothing changes on failure.
## `pairs`: on undo, the close-pair table from before the change (restored exactly, §6.2).
func apply_resize(current: RoomInstance, target: RoomInstance, spent_delta: int, refunded_delta: int, pairs: Variant = null) -> ActionResult:
	var existing := get_room(current.id)
	if existing == null or not existing.equals(current):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot change the lift shaft: it no longer matches.")
	var t := rules.get_type(current.type_id)
	if t == null or t.width_bays != target.width or target.id != current.id:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot change the lift shaft: its definition changed.")
	var geometry := _check_geometry(target.type_id, target.bay, target.floor_index, target.height, current.id)
	if not geometry.is_ok():
		return geometry
	var removed: Array[Vector2i] = []
	for c: Vector2i in _cells_of(current):
		if not target.spans_floor(c.y):
			removed.append(c)
	if not _dependents_on_cells(_only(current.id), removed).is_empty():
		return ActionResult.failure(ActionResult.Code.SUPPORTS_ROOMS_ABOVE, "Cannot change the lift shaft: rooms depend on those floors.")
	var resized: Array[RoomInstance] = [target]
	var spacing := _gap_check(target, current.id, pairs)
	if not spacing.is_ok():
		return spacing
	var blocked := _entrance_check(_only(current.id), resized)
	if not blocked.is_ok():
		return blocked
	var space := _floor_space_check(_only(current.id), resized)
	if not space.is_ok():
		return space
	var delta := refunded_delta - spent_delta
	if total_spent + spent_delta < 0 or total_refunded + refunded_delta < 0:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot change the lift shaft: ledger record mismatch.")
	if balance + delta < 0:
		return ActionResult.failure(ActionResult.Code.INSUFFICIENT_FUNDS, "Not enough money to change the lift shaft back.")
	var limit := _account_limit(delta, spent_delta, refunded_delta)
	if not limit.is_ok():
		return limit
	_replace(existing, target.copy())
	if pairs != null:
		_close = (pairs as Dictionary[Vector2i, Vector2i]).duplicate()
	balance += delta
	total_spent += spent_delta
	total_refunded += refunded_delta
	_after_mutation(true)
	var res := ActionResult.success("%s now spans floors %s–%s." % [t.display_name, Floors.label(target.floor_index),
			Floors.label(target.top_floor())], delta, target.copy())
	res.previous = current.copy()
	return res


# --- B3.3: shaft zoning (which floors a lift shaft stops at) ------------------------------------

## The floors lift shaft `r` always stops at, ascending: its bottom and top floors, and the ground
## floor when it spans it (people enter and leave the tower through the lobby there).
func always_served(r: RoomInstance) -> Array[int]:
	var out: Array[int] = [r.floor_index, r.top_floor()]
	if r.spans_floor(0) and not out.has(0):
		out.append(0)
	out.sort()
	if out.size() == 3 and out[1] == out[2]:
		out.remove_at(2)
	return out


## `skip` reduced to the floors `r` may pass without stopping: inside its span and not always
## served. Ascending, no repeats.
func skip_within(r: RoomInstance, skip: PackedInt32Array) -> PackedInt32Array:
	var keep := always_served(r)
	var out := PackedInt32Array()
	for f: int in skip:
		if r.spans_floor(f) and not keep.has(f) and not out.has(f):
			out.append(f)
	out.sort()
	return out


## Whether shaft `room_id` may start (`serve`) or stop serving floor `floor`, without changing
## anything. Skipping is refused for the floors a shaft always serves, and when it would cut off a
## room people can reach now (the same check as moving a stair flight). Zoning is free.
func check_floor_service(room_id: int, floor: int, serve: bool) -> ActionResult:
	var room := get_room(room_id)
	if room == null or not rules.get_type(room.type_id).is_lift():
		return ActionResult.failure(ActionResult.Code.NOT_FOUND, "There is no lift shaft there.")
	if not room.spans_floor(floor):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "This shaft does not reach floor %s." % Floors.label(floor))
	if serve:
		if not room.skip.has(floor):
			return ActionResult.failure(ActionResult.Code.INVALID_STATE, "The shaft already stops at floor %s." % Floors.label(floor))
		return ActionResult.success("The shaft will stop at floor %s." % Floors.label(floor))
	if room.skip.has(floor):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "The shaft already passes floor %s." % Floors.label(floor))
	if floor == 0:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE,
				"A lift always stops at the ground floor: people enter and leave the tower there.")
	if floor == room.floor_index:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "A lift always stops at its lowest floor.")
	if floor == room.top_floor():
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "A lift always stops at its top floor.")
	var target := _zoned(room, floor, serve)
	var cut := cut_off_by(room, target)
	if not cut.is_empty():
		var res := ActionResult.failure(ActionResult.Code.CUTS_OFF,
				"Passing floor %s would cut off %s that people can reach now." % [Floors.label(floor), _describe_list(cut)])
		res.rooms = cut
		return res
	return ActionResult.success("The shaft will pass floor %s without stopping." % Floors.label(floor))


func _zoned(room: RoomInstance, floor: int, serve: bool) -> RoomInstance:
	var target := room.copy()
	var skip := room.skip.duplicate()
	if serve:
		skip.remove_at(skip.find(floor))
	else:
		skip.append(floor)
	target.skip = skip_within(target, skip)
	return target


## Makes shaft `room_id` stop at (`serve`) or pass `floor` (see check_floor_service). Costs nothing.
## The result's `room` is the shaft after, `previous` before (for undo).
func set_floor_service(room_id: int, floor: int, serve: bool) -> ActionResult:
	var check := check_floor_service(room_id, floor, serve)
	if not check.is_ok():
		return check
	var room := get_room(room_id)
	var before := room.copy()
	var after := _zoned(room, floor, serve)
	_replace(before, after)
	zoning_used = true
	_after_mutation(false)
	var res := ActionResult.success(check.message, 0, after.copy())
	res.previous = before
	return res


## Undo/redo of a zone change: puts shaft `current` back to `target` (same shaft, other skipped
## floors). Re-checked: refused if the tower changed so that it no longer matches, or if it would
## now cut off rooms people can reach. Nothing changes on failure.
func apply_floor_service(current: RoomInstance, target: RoomInstance) -> ActionResult:
	var existing := get_room(current.id)
	if existing == null or not existing.equals(current):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot change the lift's floors: the shaft no longer matches.")
	if target.id != current.id or target.bay != current.bay or target.floor_index != current.floor_index \
			or target.height != current.height or skip_within(target, target.skip) != target.skip:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot change the lift's floors: the shaft changed.")
	var cut := cut_off_by(existing, target)
	if not cut.is_empty():
		var refused := ActionResult.failure(ActionResult.Code.CUTS_OFF,
				"Cannot change the lift's floors: it would cut off %s that people can reach now." % _describe_list(cut))
		refused.rooms = cut
		return refused
	_replace(existing, target.copy())
	zoning_used = true
	_after_mutation(false)
	var res := ActionResult.success("The lift's floors are changed back.", 0, target.copy())
	res.previous = current.copy()
	return res


# --- U4d: moving a stair flight ---------------------------------------------------------------

## A room in words for messages: "Office Suite (floor 2, bays 4–11)".
func describe_room(r: RoomInstance) -> String:
	var t := rules.get_type(r.type_id)
	var floors := ("floor %s" % Floors.label(r.floor_index)) if r.height == 1 \
			else ("floors %s–%s" % [Floors.label(r.floor_index), Floors.label(r.top_floor())])
	return "%s (%s, bays %d–%d)" % [t.display_name if t != null else r.type_id, floors, r.bay, r.end_bay() - 1]


func _describe_list(list: Array[RoomInstance], most: int = 3) -> String:
	var names: Array[String] = []
	for i in mini(list.size(), most):
		names.append(describe_room(list[i]))
	var text := ", ".join(names)
	if list.size() > most:
		text += " and %d more" % (list.size() - most)
	return text


## The rooms people go to (everything but lobbies and transport), sorted by id.
func _destinations() -> Array[RoomInstance]:
	var out: Array[RoomInstance] = []
	for r: RoomInstance in rooms():
		var t := rules.get_type(r.type_id)
		if t.kind == RoomType.KIND_ROOM and r.type_id != LOBBY_TYPE:
			out.append(r)
	out.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool: return a.id < b.id)
	return out


## A copy of the layout only (no money, no clock), for asking "what if" without touching this
## tower: nothing is emitted and no check runs.
func layout_copy() -> TowerState:
	var c := TowerState.new(rules)
	for r: RoomInstance in _rooms.values():
		c._insert(r.copy())
	c._close = _close.duplicate()
	c._next_id = _next_id
	return c


## Rooms reachable now that would not be after `moving` is replaced by `target` (same id). Rooms
## already cut off are not counted. Uses the people simulation's own walkable floors, landings
## and lobby entrances (TransportNetwork), so it agrees with where people can actually go.
func cut_off_by(moving: RoomInstance, target: RoomInstance) -> Array[RoomInstance]:
	var now_net := TransportNetwork.new(self)
	var now_reach := now_net.reachable_segments()
	var after := layout_copy()
	after._erase(after._rooms[moving.id])
	after._insert(target.copy())
	var after_net := TransportNetwork.new(after)
	var after_reach := after_net.reachable_segments()
	var out: Array[RoomInstance] = []
	for r: RoomInstance in _destinations():
		var seg := now_net.segment_of(r.floor_index, arrival_point(r))
		if seg < 0 or not now_reach.has(seg):
			continue
		var a: RoomInstance = after._rooms[r.id]
		var seg_after := after_net.segment_of(a.floor_index, after.arrival_point(a))
		if seg_after < 0 or not after_reach.has(seg_after):
			out.append(r)
	return out


## Every conflict of putting flight `current` at `target` (same id, type and storeys), first code
## first: overlap, support, rooms resting on the old place, rooms cut off. Bounds end the check
## at once (nothing else is meaningful off the plot). Never mutates state.
func _stairs_move_conflicts(current: RoomInstance, target: RoomInstance) -> ActionResult:
	var t := rules.get_type(current.type_id)
	var geometry := _check_geometry(target.type_id, target.bay, target.floor_index, target.height, current.id)
	if geometry.code in [ActionResult.Code.OUT_OF_BOUNDS, ActionResult.Code.FLOOR_NOT_ALLOWED, ActionResult.Code.UNKNOWN_TYPE]:
		return geometry
	var codes: Array[ActionResult.Code] = []
	var reasons: Array[String] = []
	var blockers: Array[RoomInstance] = []
	var cut: Array[RoomInstance] = []
	var in_way := _occupants_in_way(target.type_id, target.bay, target.floor_index, target.top_floor(), current.id, true)
	if not in_way.is_empty():
		codes.append(ActionResult.Code.OVERLAP)
		reasons.append("Space is occupied by %s." % _describe_list(in_way))
		blockers.append_array(in_way)
	var support := support_floor_for_span(target.floor_index, target.top_floor())
	if support != NO_SUPPORT_NEEDED:
		for b in range(target.bay, target.end_bay()):
			if not _held_by_other(Vector2i(b, support), _only(current.id)):
				codes.append(ActionResult.Code.UNSUPPORTED)
				reasons.append(("Unsupported: every bay below the %s must already be built." if target.floor_index > 0
						else "Unsupported: a basement flight must be dug under built space.") % t.display_name.to_lower())
				break
	var released: Array[Vector2i] = []
	var new_cells := _cells_of(target)
	for c: Vector2i in _cells_of(current):
		if not new_cells.has(c):
			released.append(c)
	var resting := _dependents_on_cells(_only(current.id), released)
	if not resting.is_empty():
		codes.append(ActionResult.Code.SUPPORTS_ROOMS_ABOVE)
		reasons.append("%s rest%s on the flight where it stands." % [_describe_list(resting), "s" if resting.size() == 1 else ""])
		blockers.append_array(resting)
	if in_way.is_empty():
		# IS1: through rooms only as a new flight may go (places, access, entrances).
		var through := _stairs_through_check(target, _only(current.id), rooms_crossed_by(target, _only(current.id)))
		if not through.is_ok():
			codes.append(through.code)
			reasons.append(through.message)
			blockers.append_array(through.blockers)
	if in_way.is_empty():
		cut = cut_off_by(current, target)
		if not cut.is_empty():
			codes.append(ActionResult.Code.CUTS_OFF)
			reasons.append("It would cut off %s that people can reach now." % _describe_list(cut))
	if codes.is_empty():
		return ActionResult.success("")
	var r := ActionResult.failure(codes[0], " ".join(reasons))
	r.blockers = blockers
	r.rooms = cut
	return r


## Checks moving stair flight `room_id` to start at `new_bay`, on the same storeys, for
## rules.stair_move_fee (U4d). Reports every conflict (see _stairs_move_conflicts); `blockers`
## holds what is in the way or rests on it, `rooms` the rooms it would cut off. Never mutates.
## Whether anyone is on the flight is for the caller to ask the simulation (ConstructionHistory
## does, through its flight_guard).
func check_move_stairs(room_id: int, new_bay: int) -> ActionResult:
	var room := get_room(room_id)
	if room == null:
		return ActionResult.failure(ActionResult.Code.NOT_FOUND, "There is no stair flight there.")
	var t := rules.get_type(room.type_id)
	if not t.is_stairs():
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Only a stair flight can be moved.")
	if new_bay == room.bay:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "The flight is already there.")
	var target := RoomInstance.new(room.id, room.type_id, new_bay, room.floor_index, room.width, room.height)
	var conflicts := _stairs_move_conflicts(room, target)
	if not conflicts.is_ok():
		return conflicts
	var fee := move_stairs_fee(target)
	if balance < fee:
		return ActionResult.failure(ActionResult.Code.INSUFFICIENT_FUNDS,
				"Not enough money: moving the flight costs %s, you have %s." % [Money.format(fee), Money.format(balance)])
	var limit := _account_limit(-fee, fee, 0)
	if not limit.is_ok():
		return limit
	return ActionResult.success("Move %s: %s" % [t.display_name, Money.format(fee)], -fee, target)


## IS1: the move fee plus the retrofit fee for each room the flight passes through at `target`.
func move_stairs_fee(target: RoomInstance) -> int:
	return rules.stair_move_fee + rooms_crossed_by(target, _only(target.id)).size() * rules.stair_retrofit_fee


## Moves the flight (see check_move_stairs). `room` is the flight after the move, `previous`
## before it, and `spent` the fee booked (for exact undo).
func move_stairs(room_id: int, new_bay: int) -> ActionResult:
	var check := check_move_stairs(room_id, new_bay)
	if not check.is_ok():
		return check
	var before := get_room(room_id).copy()
	var fee := -check.money_delta
	var res := apply_stairs_move(before, check.room, fee)
	if res.is_ok():
		res.message = "Moved %s to bays %d–%d (floors %s–%s) for %s." % [rules.get_type(before.type_id).display_name,
				new_bay, new_bay + before.width - 1, Floors.label(before.floor_index), Floors.label(before.top_floor()),
				Money.format(fee)]
	return res


## Puts flight `current` at `target` and books `spent_delta` as spending (the fee; negative on
## undo, which returns it). Revalidated in full; nothing changes on failure.
func apply_stairs_move(current: RoomInstance, target: RoomInstance, spent_delta: int) -> ActionResult:
	var existing := get_room(current.id)
	if existing == null or not existing.equals(current):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot move the flight: it no longer matches.")
	if target.id != current.id or target.type_id != current.type_id or target.floor_index != current.floor_index \
			or target.height != current.height or target.width != current.width:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot move the flight: a flight keeps its storeys.")
	var conflicts := _stairs_move_conflicts(existing, target)
	if not conflicts.is_ok():
		return conflicts
	if total_spent + spent_delta < 0:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot move the flight: spending record mismatch.")
	if balance - spent_delta < 0:
		return ActionResult.failure(ActionResult.Code.INSUFFICIENT_FUNDS, "Not enough money to move the flight.")
	var limit := _account_limit(-spent_delta, spent_delta, 0)
	if not limit.is_ok():
		return limit
	_replace(existing, target.copy())
	balance -= spent_delta
	total_spent += spent_delta
	_after_mutation(true)
	var res := ActionResult.success("%s now stands at bays %d–%d." % [rules.get_type(target.type_id).display_name,
			target.bay, target.end_bay() - 1], -spent_delta, target.copy())
	res.previous = current.copy()
	res.spent = spent_delta
	return res


# --- restoration (used by the save codec) ---------------------------------------------------

## Adds a room during load. Applies the full geometry rules, but no money changes.
## Rooms must be restored in floor order so support can be verified.
## `allow_layers` is false for saves older than format 8, which can never hold a shared cell.
## The entrance rule is checked once the whole layout is in place (verify_integrity).
## `stairs_layer`: a flight may share cells with a room (format 18 and later).
func restore_room(room: RoomInstance, allow_layers: bool = true, stairs_layer: bool = true) -> ActionResult:
	if room.id < 1 or _rooms.has(room.id):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Duplicate or invalid room id %d." % room.id)
	var t := rules.get_type(room.type_id)
	if t == null:
		return ActionResult.failure(ActionResult.Code.UNKNOWN_TYPE, "Unknown room type '%s'." % room.type_id)
	if room.width != t.width_bays:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Room %d has the wrong width." % room.id)
	if not t.allows_height(room.height):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Room %d has an invalid height." % room.id)
	var geometry := _check_geometry(room.type_id, room.bay, room.floor_index, room.height, -1, allow_layers, stairs_layer)
	if not geometry.is_ok():
		return geometry
	_insert(room.copy())
	return ActionResult.success("")


## Sets money/id counters during load (after rooms are restored). Values are validated by the codec.
func restore_counters(p_balance: int, p_spent: int, p_refunded: int, p_next_id: int,
		p_income: int = 0, p_expenses: int = 0, p_clock_seconds: int = SimClock.START_SECONDS) -> void:
	balance = p_balance
	total_spent = p_spent
	total_refunded = p_refunded
	total_income = p_income
	total_expenses = p_expenses
	clock.seconds = p_clock_seconds
	_next_id = p_next_id
	revision = 0


# --- simulation money -----------------------------------------------------------------------

## Books income and expenses from the running simulation in one step. Expenses are capped so
## the balance never goes negative; the unpaid remainder is returned so the caller can report it.
## Negative amounts are treated as zero, and income that would push the balance or a lifetime
## total past GameRules.MAX_MONEY is not booked, so every value stays loadable.
func settle(income: int, expenses: int) -> int:
	income = maxi(income, 0)
	expenses = maxi(expenses, 0)
	var limit := GameRules.MAX_MONEY
	income = mini(income, mini(limit - balance, limit - total_income))
	var available := balance + income
	var paid := mini(mini(expenses, available), limit - total_expenses)
	balance = available - paid
	total_income += income
	total_expenses += paid
	if income != 0 or paid != 0:
		_after_mutation(true)
	return expenses - paid


## The ledger identity every valid state satisfies.
func ledger_balanced() -> bool:
	return balance == rules.starting_balance - total_spent + total_refunded + total_income - total_expenses


# --- internals ------------------------------------------------------------------------------

func _layer(room: RoomInstance) -> Dictionary[Vector2i, int]:
	var t := rules.get_type(room.type_id)
	if t.is_lift():
		return _shaft_cells
	return _stair_cells if t.is_stairs() else _cells


## Adds a room to its own layer only; the other layer is never touched.
func _insert(room: RoomInstance) -> void:
	layout_revision += 1
	_rooms[room.id] = room
	var layer := _layer(room)
	for c: Vector2i in _cells_of(room):
		layer[c] = room.id


## Removes a room from its own layer only, so a structure sharing its cells keeps them.
func _erase(room: RoomInstance) -> void:
	layout_revision += 1
	_rooms.erase(room.id)
	var layer := _layer(room)
	for c: Vector2i in _cells_of(room):
		if layer.get(c, -1) == room.id:
			layer.erase(c)


## Swaps a structure for a resized copy with the same id (emits removed + added so views redraw).
func _replace(old_room: RoomInstance, new_room: RoomInstance) -> void:
	var current: RoomInstance = _rooms[old_room.id]
	_erase(current)
	room_removed.emit(current)
	_insert(new_room)
	room_added.emit(new_room)


func _after_mutation(money: bool) -> void:
	if not _close.is_empty():
		_normalise_close()
	revision += 1
	if money:
		money_changed.emit(balance)
	changed.emit()


## Full consistency check used by tests and after loading. Returns problems found (empty = OK).
func verify_integrity() -> PackedStringArray:
	var problems := PackedStringArray()
	if balance < 0:
		problems.append("Negative balance.")
	var base_count := 0
	var shaft_count := 0
	var stair_count := 0
	for r: RoomInstance in _rooms.values():
		var t := rules.get_type(r.type_id)
		if t == null or not t.allows_height(r.height):
			problems.append("Room %d has an invalid type or height." % r.id)
			continue
		var own := _layer(r)
		if t.is_lift():
			shaft_count += r.width * r.height
		elif t.is_stairs():
			stair_count += r.width * r.height
		else:
			base_count += r.width * r.height
		for c: Vector2i in _cells_of(r):
			if own.get(c, -1) != r.id:
				problems.append("Cell map mismatch for room %d." % r.id)
			for other: Dictionary[Vector2i, int] in [_cells, _shaft_cells, _stair_cells]:
				if other != own and other.get(c, -1) == r.id:
					problems.append("Room %d is in the wrong layer." % r.id)
		var sf := support_floor_for_span(r.floor_index, r.top_floor())
		if sf != NO_SUPPORT_NEEDED:
			for b in range(r.bay, r.end_bay()):
				if not _held_by_other(Vector2i(b, sf), _only(r.id)):
					problems.append("Room %d is unsupported." % r.id)
		if r.id >= _next_id:
			problems.append("Room id %d is not below next id." % r.id)
		if r.bay < 0 or r.end_bay() > rules.plot_width or not rules.has_floor(r.floor_index) or not rules.has_floor(r.top_floor()):
			problems.append("Room %d is out of bounds." % r.id)
		if not r.skip.is_empty() and (not t.is_lift() or skip_within(r, r.skip) != r.skip):
			problems.append("Room %d has invalid skipped floors." % r.id)
	var per_type := count_by_type()
	for tid: String in per_type:
		var lt := rules.get_type(tid)
		if lt != null and lt.max_per_tower > 0 and per_type[tid] > lt.max_per_tower:
			problems.append(("There is more than one %s." if lt.max_per_tower == 1 else "There are too many of %s.") % lt.display_name)
	if base_count != _cells.size() or shaft_count != _shaft_cells.size() or stair_count != _stair_cells.size():
		problems.append("Cell count mismatch (overlap or stale cells).")
	for c: Vector2i in _stair_cells:
		if _shaft_cells.has(c):
			problems.append("A stair flight shares a cell with a lift shaft.")
			break
		if _cells.has(c):
			var base: RoomInstance = _rooms.get(_cells[c], null)
			if base == null or not rules.get_type(base.type_id).stairs_may_pass:
				problems.append("A stair flight shares a cell with something stairs may not pass.")
				break
	# IS1: every flight inside rooms leaves each of them all the places it would have without it.
	for r: RoomInstance in _rooms.values():
		var rt := rules.get_type(r.type_id)
		if rt == null or not rt.is_stairs():
			continue
		var crossed := rooms_crossed_by(r)
		if crossed.is_empty():
			continue
		var without := _only(r.id)
		var why := _stairs_through_check(r, without, crossed)
		if not why.is_ok():
			problems.append(why.message)
			break
	for c: Vector2i in _shaft_cells:
		if _cells.has(c):
			var base: RoomInstance = _rooms.get(_cells[c], null)
			if base == null or not rules.get_type(base.type_id).shaft_may_pass:
				problems.append("A lift shaft shares a cell with something a shaft may not pass.")
				break
	for r: RoomInstance in _rooms.values():
		if rules.get_type(r.type_id) != null and rules.get_type(r.type_id).is_lift() and not _too_close(r, -1, _close).is_empty():
			problems.append("Lift shaft %d is closer than %d bays to another without a recorded exception." % [r.id, rules.lift_min_gap_bays])
			break
	for k: Vector2i in _close:
		var a: RoomInstance = _rooms.get(k.x, null)
		var b: RoomInstance = _rooms.get(k.y, null)
		if a == null or b == null or k.x >= k.y:
			problems.append("A lift spacing exception names a missing shaft.")
			break
		var shared := shared_floors(a, b)
		var clear := clear_bays(a, b)
		if shared.x > shared.y or clear < 0 or clear >= rules.lift_min_gap_bays or _close[k] != shared:
			problems.append("A lift spacing exception does not match the layout.")
			break
	var space := _floor_space_check({}, [] as Array[RoomInstance], true)
	if not space.is_ok():
		problems.append("A room has no floor space: %s" % space.message)
	var entrances := _entrance_check({}, [] as Array[RoomInstance])
	if not entrances.is_ok():
		problems.append("A lobby has no entrance: %s" % entrances.message)
	var money: Array[int] = [balance, total_spent, total_refunded, total_income, total_expenses]
	for m: int in money:
		if m < 0 or m > GameRules.MAX_MONEY:
			problems.append("A money value is outside the storable range.")
			break
	if not ledger_balanced():
		problems.append("Money ledger does not balance.")
	if clock.seconds < 0:
		problems.append("Negative clock.")
	return problems
