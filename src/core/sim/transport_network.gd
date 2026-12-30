## Walkable floors, stair and lift landings, and deterministic routing between points in the
## tower (see docs/SIMULATION.md). Built from a TowerState; rebuild it after the tower changes.
## Positions are (floor, x) with x in tenths of a bay.
class_name TransportNetwork
extends RefCounted

const X_UNITS_PER_BAY := 10
const WALK_UNITS_PER_TICK := 1
const STAIR_TICKS_PER_FLOOR := 60
## Route planning estimates for a lift trip (the real time depends on traffic).
const LIFT_WAIT_ESTIMATE := 60
const LIFT_DOOR_ESTIMATE := 30
const INF := 1 << 60

## ST1: lobbies stand on the ground floor only, so this is where the street is.
const GROUND := 0

enum LegKind { WALK, STAIRS, LIFT, STREET }


## One part of a route. WALK: along `floor` to `x`. STAIRS/LIFT: with structure `link_id`
## from `floor` to `to_floor`, arriving at `x` on the new floor. STREET (ST1): out of one
## building's ground-floor entrance, along the pavement to another building's entrance at `x`
## (lobby `link_id`); `floor` and `to_floor` are GROUND. While on it someone may stand over open
## ground; it costs ordinary walking time.
class Leg:
	var kind: LegKind
	var floor: int
	var to_floor: int
	var x: int
	var link_id: int

	func _init(p_kind: LegKind, p_floor: int, p_to_floor: int, p_x: int, p_link: int = -1) -> void:
		kind = p_kind
		floor = p_floor
		to_floor = p_to_floor
		x = p_x
		link_id = p_link

	func to_array() -> Array:
		return [int(kind), floor, to_floor, x, link_id]

	func equals(o: Leg) -> bool:
		return o != null and kind == o.kind and floor == o.floor and to_floor == o.to_floor and x == o.x and link_id == o.link_id


## A found route: `legs` in order, the chosen start and end points, and the planned ticks.
class Route:
	var legs: Array[Leg] = []
	var start: Vector2i
	var end: Vector2i
	var cost: int = 0


## A landing: where a stair flight or a lift shaft meets a floor. ST1: or a street door, a
## ground-floor lobby entrance (`link_id` = the lobby), present only when the tower has a street.
class Stop:
	var floor: int
	var x: int
	var link_id: int
	var is_lift: bool
	var is_door: bool

	func _init(p_floor: int, p_x: int, p_link: int, p_lift: bool, p_door: bool = false) -> void:
		floor = p_floor
		x = p_x
		link_id = p_link
		is_lift = p_lift
		is_door = p_door


var rules: GameRules
## floor -> PackedInt32Array of segment ids per bay (-1 = not walkable).
var _segment_at: Dictionary[int, PackedInt32Array] = {}
var _stops: Array[Stop] = []
## Stop indices per segment id.
var _stops_in_segment: Dictionary[int, PackedInt32Array] = {}
## Edges: stop index -> Array of [to_stop, cost].
var _edges: Array[Array] = []
## Lift id -> seconds per floor, for cost estimates.
var _lift_speed: Dictionary[int, int] = {}
var _cache: Dictionary = {}
var lobby_points: Array[Vector2i] = []
## ST1: street door x -> its lobby id (empty without a street).
var _doors: Dictionary[int, int] = {}
var _street_width: int = 0


func _init(state: TowerState) -> void:
	rules = state.rules
	_build(state)


static func bay_center_x(bay: int, width: int) -> int:
	return bay * X_UNITS_PER_BAY + width * X_UNITS_PER_BAY / 2


## Lift landing x (middle of the shaft).
static func lift_x(room: RoomInstance) -> int:
	return bay_center_x(room.bay, room.width)


## Stair landings: lower floor at the left bay, upper floor at the right bay.
static func stairs_lower_x(room: RoomInstance) -> int:
	return room.bay * X_UNITS_PER_BAY + X_UNITS_PER_BAY / 2


static func stairs_upper_x(room: RoomInstance) -> int:
	return (room.end_bay() - 1) * X_UNITS_PER_BAY + X_UNITS_PER_BAY / 2


func segment_of(floor_index: int, x: int) -> int:
	var row: PackedInt32Array = _segment_at.get(floor_index, PackedInt32Array())
	var bay := x / X_UNITS_PER_BAY
	if x < 0 or bay >= row.size():
		return -1
	return row[bay]


func is_walkable(floor_index: int, x: int) -> bool:
	return segment_of(floor_index, x) >= 0


func stop_count() -> int:
	return _stops.size()


## ST1: whether the tower has a street: ground-floor lobby entrances on at least two separate
## stretches of ground floor (separate buildings). One building, or buildings joined along the
## ground floor, has none, and its network is exactly as before.
static func has_street(state: TowerState) -> bool:
	return _street_doors(state).size() > 0


## ST1: the lobby whose street door is at `x` on the ground floor, or -1 (none, or no street).
func door_at(x: int) -> int:
	return _doors.get(x, -1)


## ST1: the x of every street door, ascending (empty without a street).
func door_xs() -> Array[int]:
	var out: Array[int] = []
	out.assign(_doors.keys())
	out.sort()
	return out


## ST1: whether someone on the street may stand at (floor, x): the ground floor, inside the plot.
func is_street_point(floor_index: int, x: int) -> bool:
	return not _doors.is_empty() and floor_index == GROUND and x >= 0 and x < _street_width


## Whether a route can start at (floor, x): on a built floor, or (ST1) out on the street.
func can_route_from(floor_index: int, x: int) -> bool:
	return is_walkable(floor_index, x) or is_street_point(floor_index, x)


## ST1: [x, lobby id] of every ground-floor entrance when there is a street, in room-id order;
## empty otherwise. An entrance covered by shafts has no point (U3), so it is no door either.
static func _street_doors(state: TowerState) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var runs: Dictionary[int, bool] = {}
	var rooms := state.rooms()
	rooms.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool: return a.id < b.id)
	for r: RoomInstance in rooms:
		if r.type_id != "lobby" or r.floor_index != GROUND:
			continue
		var x := state.entrance_point(r)
		if x < 0:
			continue
		out.append(Vector2i(x, r.id))
		# The stretch of ground floor it opens from: its leftmost built bay.
		var b := x / X_UNITS_PER_BAY
		while b > 0 and state.is_occupied(b - 1, GROUND):
			b -= 1
		runs[b] = true
	if runs.size() < 2:
		out.clear()
	return out


func _build(state: TowerState) -> void:
	var w := rules.plot_width
	var next_segment := 0
	for f in range(rules.lowest_floor(), rules.top_floor() + 1):
		var row := PackedInt32Array()
		row.resize(w)
		var in_run := false
		for b in w:
			if state.is_occupied(b, f):
				if not in_run:
					in_run = true
					next_segment += 1
				row[b] = next_segment - 1
			else:
				row[b] = -1
				in_run = false
		_segment_at[f] = row
	# Landings, in a stable order (room id, then floor) so ties always resolve the same way.
	var rooms := state.rooms()
	rooms.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool: return a.id < b.id)
	for r: RoomInstance in rooms:
		var t := rules.get_type(r.type_id)
		if t.is_stairs():
			var lo := _add_stop(Stop.new(r.floor_index, stairs_lower_x(r), r.id, false))
			var hi := _add_stop(Stop.new(r.top_floor(), stairs_upper_x(r), r.id, false))
			_link(lo, hi, STAIR_TICKS_PER_FLOOR)
			_link(hi, lo, STAIR_TICKS_PER_FLOOR)
		elif t.is_lift():
			_lift_speed[r.id] = t.seconds_per_floor
			# B3.3: landings only where the shaft stops; a skipped floor has none (the car passes it).
			var first := _stops.size()
			var floors: Array[int] = []
			for f in range(r.floor_index, r.top_floor() + 1):
				if r.stops_at(f):
					floors.append(f)
					_add_stop(Stop.new(f, lift_x(r), r.id, true))
			for i in floors.size():
				for j in floors.size():
					if i != j:
						# B3.2: lift edges also carry the shaft and floors, so a live wait can replace
						# the fixed estimate ([to, cost, link id, from floor, to floor]).
						_edges[first + i].append([first + j, LIFT_WAIT_ESTIMATE + LIFT_DOOR_ESTIMATE + absi(floors[i] - floors[j]) * t.seconds_per_floor,
								r.id, floors[i], floors[j]])
	# Entrances (U3 §12.15 R2): an uncovered lobby section keeps its centre exactly as before; a
	# section whose centre a shaft covers uses the middle of its nearest free 2-bay run, and a
	# fully covered one contributes no point. Room-id order, as always.
	for r: RoomInstance in rooms:
		if r.type_id == "lobby":
			var x := state.entrance_point(r)
			if x >= 0:
				lobby_points.append(Vector2i(r.floor_index, x))
	# ST1: street doors, after every landing (so landing indices, and with them tie-breaks, are
	# unchanged), each joined by the street to every door in another building.
	var doors := _street_doors(state)
	_street_width = rules.plot_width * X_UNITS_PER_BAY
	var door_stops: Array[int] = []
	for d: Vector2i in doors:
		_doors[d.x] = d.y
		door_stops.append(_add_stop(Stop.new(GROUND, d.x, d.y, false, true)))
	for a: int in door_stops:
		for b: int in door_stops:
			if a != b and segment_of(GROUND, _stops[a].x) != segment_of(GROUND, _stops[b].x):
				_link(a, b, walk_ticks(_stops[a].x, _stops[b].x))
	# Walking between landings on the same segment.
	for seg: int in _stops_in_segment:
		var ids := _stops_in_segment[seg]
		for a in ids:
			for b in ids:
				if a != b:
					_link(a, b, walk_ticks(_stops[a].x, _stops[b].x))


func _door_stops() -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in _stops.size():
		if _stops[i].is_door:
			out.append(i)
	return out


func _add_stop(s: Stop) -> int:
	_stops.append(s)
	_edges.append([])
	var idx := _stops.size() - 1
	var seg := segment_of(s.floor, s.x)
	if seg >= 0:
		var arr: PackedInt32Array = _stops_in_segment.get(seg, PackedInt32Array())
		arr.append(idx)
		_stops_in_segment[seg] = arr
	return idx


func _link(a: int, b: int, cost: int) -> void:
	_edges[a].append([b, cost])


static func walk_ticks(x0: int, x1: int) -> int:
	return (absi(x1 - x0) + WALK_UNITS_PER_TICK - 1) / WALK_UNITS_PER_TICK


## U4d: the floor segments someone can reach from a lobby entrance (walking, climbing and
## riding; every link here works both ways). A point is reachable exactly when find_route from
## the lobby points to it would find a route.
func reachable_segments() -> Dictionary[int, bool]:
	var reached: Dictionary[int, bool] = {}
	var seen := PackedByteArray()
	seen.resize(_stops.size())
	var queue: Array[int] = []
	for p: Vector2i in lobby_points:
		var seg := segment_of(p.x, p.y)
		if seg < 0 or reached.has(seg):
			continue
		reached[seg] = true
		for idx: int in _stops_in_segment.get(seg, PackedInt32Array()):
			if seen[idx] == 0:
				seen[idx] = 1
				queue.append(idx)
	var head := 0
	while head < queue.size():
		var u := queue[head]
		head += 1
		for e: Array in _edges[u]:
			var v: int = e[0]
			if seen[v] != 0:
				continue
			seen[v] = 1
			queue.append(v)
			var seg := segment_of(_stops[v].floor, _stops[v].x)
			if seg >= 0:
				reached[seg] = true
	return reached


## Cheapest route from any of `sources` to any of `targets` (points as Vector2i(floor, x)).
## Returns null when no target is reachable. Results are cached until the network is rebuilt.
## `lift_wait` (B3.2): Callable(link id, from floor, to floor) -> ticks, the live wait to use for
## each lift leg in place of LIFT_WAIT_ESTIMATE. Routes found with it depend on the moment, so
## they are never cached; without it, routes are cached exactly as before.
##
## ST2: `from_street`: the sources are people already out on the street (walking a STREET leg).
## They go along it to an entrance and in there, even where the ground floor of a building is
## beside them (they are on the pavement in front of it, not inside it).
func find_route(sources: Array[Vector2i], targets: Array[Vector2i], lift_wait: Callable = Callable(), from_street: bool = false) -> Route:
	if lift_wait.is_valid():
		return _search(sources, targets, lift_wait, from_street)
	var key := [sources, targets, from_street]
	if _cache.has(key):
		return _cache[key]
	var route := _search(sources, targets, Callable(), from_street)
	_cache[key] = route
	return route


## B3.2: the planned ticks of `legs` from index `from_index`, starting at `start` (floor, x):
## walks, climbs, and rides with their wait (`lift_wait` if valid, else LIFT_WAIT_ESTIMATE), doors
## and travel; the same costs find_route adds up.
func legs_cost(start: Vector2i, legs: Array[Leg], from_index: int, lift_wait: Callable = Callable()) -> int:
	var total := 0
	var x := start.y
	for i in range(from_index, legs.size()):
		var l := legs[i]
		match l.kind:
			LegKind.WALK, LegKind.STREET:
				total += walk_ticks(x, l.x)
			LegKind.STAIRS:
				total += STAIR_TICKS_PER_FLOOR
			LegKind.LIFT:
				var wait := int(lift_wait.call(l.link_id, l.floor, l.to_floor)) if lift_wait.is_valid() else LIFT_WAIT_ESTIMATE
				total += wait + LIFT_DOOR_ESTIMATE + absi(l.to_floor - l.floor) * int(_lift_speed.get(l.link_id, 0))
		x = l.x
	return total


func _search(sources: Array[Vector2i], targets: Array[Vector2i], lift_wait: Callable = Callable(), from_street: bool = false) -> Route:
	var best: Route = null
	# ST2: with no street left (no entrances joined by it), someone who was on it simply walks on.
	from_street = from_street and not _doors.is_empty()
	# Direct walks (same segment) first; never from the street (in by an entrance first).
	for si in sources.size():
		var s := sources[si]
		var seg := segment_of(s.x, s.y)
		if seg < 0 or from_street:
			continue
		for t: Vector2i in targets:
			if segment_of(t.x, t.y) == seg:
				var c := walk_ticks(s.y, t.y)
				if best == null or c < best.cost:
					best = Route.new()
					best.cost = c
					best.start = s
					best.end = t
					best.legs = [Leg.new(LegKind.WALK, s.x, s.x, t.y)]
	var n := _stops.size()
	if n == 0:
		return best
	var dist := PackedInt64Array()
	dist.resize(n)
	dist.fill(INF)
	var prev := PackedInt32Array()
	prev.resize(n)
	prev.fill(-1)
	var origin := PackedInt32Array() # source index that reached each stop first (for starts)
	origin.resize(n)
	origin.fill(-1)
	# B3.2: the shaft each stop was reached by riding (-1 = not by lift). A route never rides the
	# same shaft twice in a row (up to an empty landing, then back down): with live waits that
	# could look cheaper, but it is one ride. (With the fixed estimate it never is.)
	var via_lift := PackedInt32Array()
	via_lift.resize(n)
	via_lift.fill(-1)
	var heap := _Heap.new()
	for si in sources.size():
		var s := sources[si]
		var seg := segment_of(s.x, s.y)
		var seeds: PackedInt32Array = _stops_in_segment.get(seg, PackedInt32Array())
		if (seg < 0 or from_street) and is_street_point(s.x, s.y):
			seeds = _door_stops() # ST1: out on the street: along it to any entrance
		elif from_street:
			seeds = PackedInt32Array()
		for idx in seeds:
			var c := walk_ticks(s.y, _stops[idx].x)
			if c < dist[idx]:
				dist[idx] = c
				origin[idx] = si
				heap.push(c, idx)
	while not heap.is_empty():
		var top := heap.pop()
		var d: int = top[0]
		var u: int = top[1]
		if d > dist[u]:
			continue
		if best != null and d >= best.cost:
			break
		# Can we finish from here?
		var useg := segment_of(_stops[u].floor, _stops[u].x)
		for t: Vector2i in targets:
			if segment_of(t.x, t.y) == useg:
				var total := d + walk_ticks(_stops[u].x, t.y)
				if best == null or total < best.cost:
					best = _reconstruct(u, prev, origin, sources, t, total, from_street)
		for e: Array in _edges[u]:
			var v: int = e[0]
			var nd: int = d + e[1]
			var lift_link := -1
			if e.size() > 2:
				lift_link = e[2]
				if lift_link == via_lift[u]:
					continue
				if lift_wait.is_valid():
					nd += int(lift_wait.call(e[2], e[3], e[4])) - LIFT_WAIT_ESTIMATE
			if nd < dist[v]:
				dist[v] = nd
				prev[v] = u
				origin[v] = origin[u]
				via_lift[v] = lift_link
				heap.push(nd, v)
	return best


func _reconstruct(last: int, prev: PackedInt32Array, origin: PackedInt32Array, sources: Array[Vector2i],
		target: Vector2i, total: int, from_street: bool = false) -> Route:
	var chain: Array[int] = []
	var cur := last
	while cur != -1:
		chain.push_front(cur)
		cur = prev[cur]
	var route := Route.new()
	route.cost = total
	route.start = sources[origin[last]]
	route.end = target
	var legs: Array[Leg] = []
	var here_floor := route.start.x
	var here_x := route.start.y
	var i := 0
	while i < chain.size():
		var s := _stops[chain[i]]
		if i == 0 and s.is_door and (from_street or not is_walkable(here_floor, here_x)):
			# ST1: starting out on the street: along it to this entrance (already there: in).
			if s.x != here_x:
				legs.append(Leg.new(LegKind.STREET, GROUND, GROUND, s.x, s.link_id))
		elif s.x != here_x or s.floor != here_floor:
			legs.append(Leg.new(LegKind.WALK, s.floor, s.floor, s.x))
		here_floor = s.floor
		here_x = s.x
		# ST1: out of this building's entrance and along the street to another building's.
		if s.is_door and i + 1 < chain.size() and _stops[chain[i + 1]].is_door \
				and segment_of(GROUND, _stops[chain[i + 1]].x) != segment_of(GROUND, s.x):
			var door := _stops[chain[i + 1]]
			legs.append(Leg.new(LegKind.STREET, GROUND, GROUND, door.x, door.link_id))
			here_x = door.x
			i += 1
			continue
		here_floor = s.floor
		here_x = s.x
		# Ride or climb to the next landing of the same structure.
		if i + 1 < chain.size() and _stops[chain[i + 1]].link_id == s.link_id and _stops[chain[i + 1]].floor != s.floor:
			var nxt := _stops[chain[i + 1]]
			legs.append(Leg.new(LegKind.LIFT if s.is_lift else LegKind.STAIRS, s.floor, nxt.floor, nxt.x, s.link_id))
			here_floor = nxt.floor
			here_x = nxt.x
			i += 2
			continue
		i += 1
	if target.y != here_x or target.x != here_floor:
		legs.append(Leg.new(LegKind.WALK, here_floor, here_floor, target.y))
	route.legs = legs
	return route


## Minimal binary heap of [cost, stop] pairs; ties broken by stop index for determinism.
class _Heap:
	var _items: Array[Array] = []

	func is_empty() -> bool:
		return _items.is_empty()

	func push(cost: int, idx: int) -> void:
		_items.append([cost, idx])
		var i := _items.size() - 1
		while i > 0:
			var p := (i - 1) / 2
			if _less(_items[i], _items[p]):
				var tmp: Array = _items[i]
				_items[i] = _items[p]
				_items[p] = tmp
				i = p
			else:
				break

	func pop() -> Array:
		var top: Array = _items[0]
		var last: Array = _items.pop_back()
		if not _items.is_empty():
			_items[0] = last
			var i := 0
			var n := _items.size()
			while true:
				var l := i * 2 + 1
				var r := l + 1
				var m := i
				if l < n and _less(_items[l], _items[m]):
					m = l
				if r < n and _less(_items[r], _items[m]):
					m = r
				if m == i:
					break
				var tmp: Array = _items[i]
				_items[i] = _items[m]
				_items[m] = tmp
				i = m
		return top

	static func _less(a: Array, b: Array) -> bool:
		return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1])
