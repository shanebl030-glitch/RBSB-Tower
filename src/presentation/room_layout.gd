## U4b (docs/RETROFIT-PROPOSAL.md §7 and §15.1): how a room crossed by lift shafts is furnished.
##
## The room keeps every place (office desks, home places, café seats). Its furniture is made of
## units with a nominal width, laid out over the uncovered stretches only:
## - the units are shared between the stretches so that the most squeezed one is as roomy as
##   possible (which follows the stretches' widths), keeping each unit at no less than MIN_SCALE;
## - a stretch that gets no unit is a plant niche, and its places sit in the other stretches;
## - if no arrangement fits at MIN_SCALE, the room uses its documented compact layout in its
##   widest stretch: a bench row of desks, a standing ledge for café guests, a studio sofa for a
##   flat, with every place on it (they may look crowded; that is honest).
## Rooms with no shaft (and lobbies, which keep their U3 layout) use the classic drawing: build()
## returns null for them. Pure presentation: the simulation never reads this.
## Created By Shane BlackbuRn
class_name RoomLayout
extends RefCounted

const MIN_SCALE := 0.7
## Kept clear beside a shaft and beside the room's own end walls (local px).
const MARGIN := 2.0
## A stretch narrower than this shows no plant either (just wall).
const NICHE_MIN := 14.0
## Stage 2: how far a seated person's knees reach forward of their hips, for the tallest Classic figure (px).
const KNEE_REACH := (FurnitureAnchors.H_MAX * FurnitureAnchors.THIGH) + 0.5
## Café: places past the seats stand along the counter in two rows, this far apart.
const STAND_PITCH := 9.0

const NOMINAL := {
	"desk": 52.0, # an office desk column: a front desk and the back desk behind it
	"table": 40.0, # a café table with a chair on each side
	"stool": 12.0, # a counter stool
	"living": 140.0, # sofa (two places), coffee table, TV
	"kitchen": 84.0, # cabinets, hob, fridge (one standing place)
	"bedroom": 110.0, # bed, side table, wardrobe
}


class Item:
	var kind: String
	## The nth unit of its kind (office desk column j holds desks j and j + 3).
	var index: int
	## Centre (local px) and scale; the unit spans x ± nominal * scale / 2.
	var x: float
	var scale: float
	var nominal: float
	## Which stretch it stands in.
	var stretch: int

	func equals(o: Item) -> bool:
		return kind == o.kind and index == o.index and is_equal_approx(x, o.x) and is_equal_approx(scale, o.scale) and stretch == o.stretch


var type_id: String = ""
var size: Vector2 = Vector2.ZERO
## Shaft spans across the room (local px, from, to), left to right.
var cover: Array[Vector2] = []
## Uncovered stretches (local px, from, to), left to right.
var stretches: Array[Vector2] = []
var items: Array[Item] = []
## Stretches holding no unit (a plant niche when wide enough).
var niches: Array[Vector2] = []
## True when the documented compact layout is used (in stretches[compact_stretch]).
var compact: bool = false
var compact_stretch: int = -1
## Where people arrive and leave (local px): the entrance sign is drawn there; -1 for none.
var entry_x: float = -1.0
## Café tables in this layout (seats 2i and 2i + 1 are table i; the rest are stools).
var tables: int = 0


## The layout of a `type_id` room of `size` with shafts over `cover` (local px spans), or null
## for the classic drawing (no shaft over it, or a type that is not re-laid).
static func build(p_type_id: String, p_size: Vector2, p_cover: Array[Vector2], p_entry_x: float) -> RoomLayout:
	if p_cover.is_empty() or not p_type_id in ["office", "cafe", "apartment"]:
		return null
	var l := RoomLayout.new()
	l.type_id = p_type_id
	l.size = p_size
	l.entry_x = p_entry_x
	for c: Vector2 in p_cover:
		var a := clampf(c.x, 0.0, p_size.x)
		var b := clampf(c.y, 0.0, p_size.x)
		if b > a:
			l.cover.append(Vector2(a, b))
	l.cover.sort_custom(func(p: Vector2, q: Vector2) -> bool: return p.x < q.x)
	var x := 0.0
	for c: Vector2 in l.cover:
		if c.x > x:
			l.stretches.append(Vector2(x, c.x))
		x = maxf(x, c.y)
	if x < p_size.x:
		l.stretches.append(Vector2(x, p_size.x))
	l._lay_out()
	return l


## The layout `room` is drawn with in `state`: its shaft spans and arrival point (the same
## function the simulation uses), or null for the classic drawing.
static func for_room(state: TowerState, room: RoomInstance) -> RoomLayout:
	if room == null or room.height != 1 or room.type_id == TowerState.LOBBY_TYPE:
		return null
	if not room.type_id in ["office", "cafe", "apartment"]:
		return null
	var bay := float(WorldGrid.BAY_W)
	var cover: Array[Vector2] = []
	var prev := room.bay
	for st: Vector2i in state.free_stretches(room):
		if st.x > prev:
			cover.append(Vector2((prev - room.bay) * bay, (st.x - room.bay) * bay))
		prev = st.x + st.y
	if prev < room.end_bay():
		cover.append(Vector2((prev - room.bay) * bay, (room.end_bay() - room.bay) * bay))
	if cover.is_empty():
		return null
	var unit := float(TransportNetwork.X_UNITS_PER_BAY)
	var entry := (state.arrival_point(room) - room.bay * unit) * bay / unit
	return build(room.type_id, Vector2(room.width * bay, WorldGrid.FLOOR_H), cover, entry)


## Usable width of stretch i (its margins removed).
func usable(i: int) -> Vector2:
	var s := stretches[i]
	return Vector2(s.x + MARGIN, s.y - MARGIN)


func _lay_out() -> void:
	match type_id:
		"office":
			if _try(_units(["desk", "desk", "desk"]), false):
				return
		"apartment":
			if _try(_units(["living", "kitchen", "bedroom"]), true):
				return
		"cafe":
			# As many tables as the classic café of this width has, then fewer, stools making up
			# the eight seats.
			var most := maxi(1, int((size.x * 0.5) / 44.0))
			for t in range(most, -1, -1):
				var kinds: Array[String] = []
				for i in t:
					kinds.append("table")
				for i in RoomSpots.CAFE_SEATS - 2 * t:
					kinds.append("stool")
				if _try(_units(kinds), false):
					tables = t
					return
	_use_compact()


func _units(kinds: Array) -> Array[Item]:
	var out: Array[Item] = []
	var counts: Dictionary[String, int] = {}
	for k: String in kinds:
		var it := Item.new()
		it.kind = k
		it.index = counts.get(k, 0)
		counts[k] = it.index + 1
		it.nominal = NOMINAL[k]
		out.append(it)
	return out


## Shares `units` (in this order, or in any order when `permute`) between the stretches, keeping
## each stretch's units in a row. Picks the arrangement whose most squeezed stretch is roomiest;
## ties keep the first found. False when no arrangement keeps every unit at MIN_SCALE.
func _try(units: Array[Item], permute: bool) -> bool:
	var orders: Array = [units]
	if permute:
		orders = _permutations(units)
	var best_score := -1.0
	var best_order: Array = []
	var best_split: Array[int] = []
	for order: Array in orders:
		for split: Array[int] in _splits(order.size(), stretches.size()):
			var score := _score(order, split)
			if score > best_score + 0.000001:
				best_score = score
				best_order = order
				best_split = split
	if best_score < MIN_SCALE - 0.000001:
		return false
	_place(best_order, best_split)
	return true


## The smallest scale over the stretches that hold units, or -1 when one cannot hold its units.
func _score(order: Array, split: Array[int]) -> float:
	var worst := 1.0
	var k := 0
	for i in split.size():
		var n := split[i]
		if n == 0:
			continue
		var total := 0.0
		for j in range(k, k + n):
			total += (order[j] as Item).nominal
		k += n
		var u := usable(i)
		var w := u.y - u.x
		if w <= 0.0:
			return -1.0
		worst = minf(worst, minf(1.0, w / total))
	return worst


func _place(order: Array, split: Array[int]) -> void:
	var k := 0
	for i in split.size():
		var n := split[i]
		if n == 0:
			niches.append(stretches[i])
			continue
		var group: Array[Item] = []
		var total := 0.0
		for j in range(k, k + n):
			group.append(order[j])
			total += (order[j] as Item).nominal
		k += n
		var u := usable(i)
		var w := u.y - u.x
		var s := minf(1.0, w / total)
		var gap := (w - total * s) / (n + 1)
		var x := u.x + gap
		for it: Item in group:
			it.scale = s
			it.stretch = i
			it.x = x + it.nominal * s * 0.5
			x += it.nominal * s + gap
			items.append(it)
	items.sort_custom(func(a: Item, b: Item) -> bool: return a.x < b.x)


## Every way to put `n` units in a row into `k` stretches in order: units per stretch.
static func _splits(n: int, k: int) -> Array:
	var out: Array = []
	var cur: Array[int] = []
	cur.resize(k)
	_split_rec(n, 0, k, cur, out)
	return out


static func _split_rec(left: int, i: int, k: int, cur: Array[int], out: Array) -> void:
	if i == k - 1:
		cur[i] = left
		out.append(cur.duplicate())
		return
	for take in range(left, -1, -1):
		cur[i] = take
		_split_rec(left - take, i + 1, k, cur, out)


static func _permutations(units: Array[Item]) -> Array:
	if units.size() <= 1:
		return [units.duplicate()]
	var out: Array = []
	for i in units.size():
		var rest := units.duplicate()
		var head: Item = rest.pop_at(i)
		for tail: Array in _permutations(rest):
			out.append([head] + tail)
	return out


## The documented compact layout, in the widest stretch.
func _use_compact() -> void:
	compact = true
	items.clear()
	niches.clear()
	var widest := 0
	for i in stretches.size():
		if stretches[i].y - stretches[i].x > stretches[widest].y - stretches[widest].x:
			widest = i
	compact_stretch = widest
	for i in stretches.size():
		if i != widest:
			niches.append(stretches[i])


## How many places the compact layout spreads along its stretch.
func _compact_places() -> int:
	match type_id:
		"office":
			return 6
		"apartment":
			return 3
	return RoomSpots.CAFE_SEATS


## Spot `spot` in room-local coordinates: [feet, facing, seat height (0 standing), shade], the
## same contract as RoomArt.spot_place.
func spot(spot_index: int) -> Array:
	if compact:
		var u := usable(compact_stretch)
		var n := _compact_places()
		var row := (spot_index / n) % 2
		var i := spot_index % n
		var x := u.x + (u.y - u.x) * (i + 0.5 + row * 0.5) / (n + (0.5 if row == 1 else 0.0))
		match type_id:
			"office":
				# Stage 2: pairs face each other along the bench, so the end places face inwards, and nobody sits so
				# near an end that their knees would be past it (in a very narrow stretch they crowd up, honestly).
				var f := 1.0 if i % 2 == 0 else -1.0
				var reach := KNEE_REACH + 1.0 # the bench runs u.x + 1 .. u.y - 1
				x = maxf(x, u.x + reach) if f < 0.0 else minf(x, u.y - reach)
				return [Vector2(x, RoomArt.FLOOR_Y), f, RoomArt.OFFICE_SEAT_H, 1.0]
			"apartment":
				return [Vector2(x, RoomArt.FLOOR_Y), 1.0, RoomArt.SOFA_SEAT_H, 1.0]
		return [Vector2(x, RoomArt.FLOOR_Y - row * 2.0), -1.0 if i % 2 == 0 else 1.0, 0.0, 1.0 - row * 0.1]
	match type_id:
		"office":
			var col := find("desk", spot_index % 3)
			if col == null:
				return _fallback_spot()
			var back := spot_index >= 3
			var dx := col.x + (-10.5 if back else 10.5) * col.scale
			var lift := RoomArt.OFFICE_BACK_RISE * col.scale if back else 0.0
			return [Vector2(dx + 9.0 * col.scale, RoomArt.FLOOR_Y - lift), -1.0, RoomArt.OFFICE_SEAT_H * col.scale,
					RoomArt.OFFICE_BACK_SHADE if back else 1.0]
		"apartment":
			if spot_index == 0 or spot_index == 1:
				var lv := find("living", 0)
				var sx := -48.0 if spot_index == 0 else -22.0
				return [Vector2(lv.x + sx * lv.scale, RoomArt.FLOOR_Y), 1.0, RoomArt.SOFA_SEAT_H * lv.scale, 1.0]
			var kt := find("kitchen", 0)
			return [Vector2(kt.x - 14.0 * kt.scale, RoomArt.FLOOR_Y), -1.0, 0.0, 1.0]
		"cafe":
			if spot_index < 2 * tables:
				var tb := find("table", spot_index / 2)
				var side := -1.0 if spot_index % 2 == 0 else 1.0
				return [Vector2(tb.x + side * 14.0 * tb.scale, RoomArt.FLOOR_Y), -side, RoomArt.CAFE_SEAT_H * tb.scale, 1.0]
			if spot_index < RoomSpots.CAFE_SEATS:
				var st := find("stool", spot_index - 2 * tables)
				return [Vector2(st.x, RoomArt.FLOOR_Y), -1.0 if (spot_index - 2 * tables) % 2 == 0 else 1.0,
						RoomArt.STOOL_SEAT_H * st.scale, 1.0]
			# Standing places along the longest counter run, two rows, repeating if very crowded.
			var run := counter_runs()[0] as Vector2
			var k := spot_index - RoomSpots.CAFE_SEATS
			var per := maxi(1, int((run.y - run.x - 4.0) / STAND_PITCH))
			var row := (k / per) % 2
			var x := run.x + 2.0 + STAND_PITCH * 0.5 + (k % per) * STAND_PITCH + row * STAND_PITCH * 0.5
			x = minf(x, run.y - 2.0)
			return [Vector2(x, RoomArt.FLOOR_Y - 4.0 - row * 2.0), -1.0, 0.0, 0.88 - row * 0.06]
	return _fallback_spot()


func _fallback_spot() -> Array:
	var u := usable(0)
	return [Vector2((u.x + u.y) * 0.5, RoomArt.FLOOR_Y), 1.0, 0.0, 1.0]


func find(kind: String, index: int) -> Item:
	for it: Item in items:
		if it.kind == kind and it.index == index:
			return it
	return null


## Café: the spans of consecutive stools in one stretch (each drawn with one counter), longest
## first; the compact ledge when compact.
func counter_runs() -> Array[Vector2]:
	var out: Array[Vector2] = []
	if compact:
		out.append(usable(compact_stretch))
		return out
	var cur := Vector2(-1, -1)
	var cur_stretch := -1
	for it: Item in items:
		if it.kind != "stool":
			continue
		var half := it.nominal * it.scale * 0.5
		if cur_stretch == it.stretch and cur.x >= 0.0:
			cur.y = it.x + half
		else:
			if cur.x >= 0.0:
				out.append(cur)
			cur = Vector2(it.x - half, it.x + half)
			cur_stretch = it.stretch
	if cur.x >= 0.0:
		out.append(cur)
	out.sort_custom(func(a: Vector2, b: Vector2) -> bool: return (a.y - a.x) > (b.y - b.x) + 0.0001 or (is_equal_approx(a.y - a.x, b.y - b.x) and a.x < b.x))
	return out


## Maps a point drawn for a unit centred at x = 0 (y as in the room) onto unit `it`: scaled
## about its centre and the floor line.
static func map(it: Item, p: Vector2) -> Vector2:
	return Vector2(it.x + p.x * it.scale, RoomArt.FLOOR_Y + (p.y - RoomArt.FLOOR_Y) * it.scale)


## A flat's window glass (local px): living room and bedroom (none in the compact studio).
func windows() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if type_id != "apartment" or compact:
		return out
	for spec: Array in [["living", Rect2(-60, RoomArt.CEIL + 10, 70, 40)], ["bedroom", Rect2(-30, RoomArt.CEIL + 10, 51, 36)]]:
		var it := find(spec[0], 0)
		if it == null:
			continue
		var r: Rect2 = spec[1]
		var a := map(it, r.position)
		var b := map(it, r.end)
		out.append(Rect2(a, b - a))
	return out


func equals(o: RoomLayout) -> bool:
	if o == null or o.type_id != type_id or o.size != size or o.cover != cover or o.compact != compact \
			or o.items.size() != items.size() or not is_equal_approx(o.entry_x, entry_x):
		return false
	for i in items.size():
		if not items[i].equals(o.items[i]):
			return false
	return true
