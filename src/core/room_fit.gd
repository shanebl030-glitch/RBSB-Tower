## IS1 (docs/INTERIOR-STAIRS-PROPOSAL.md §5 item 3): how many of a room's places still fit at the
## normal furniture scale when parts of it are covered (by lift shafts or stair flights). The same
## units, margins and minimum scale as RoomLayout (presentation), which draws the furniture; a test
## keeps the two in agreement. Pure arithmetic: no state, no drawing.
## Created By Shane BlackbuRn
class_name RoomFit
extends RefCounted

## Room width per bay in the furniture's units (WorldGrid.BAY_W; checked by a test).
const BAY_PX := 32.0
const MIN_SCALE := 0.7
const MARGIN := 2.0
const CAFE_SEATS := RoomSpots.CAFE_SEATS
## Furniture units: [nominal width, places on it].
const UNITS := {
	"desk": [52.0, 2], # an office desk column: a front desk and the back desk behind it
	"table": [40.0, 2],
	"stool": [12.0, 1],
	"living": [140.0, 2],
	"kitchen": [84.0, 1],
	"bedroom": [110.0, 0],
}
## Manager's Office: its desk and chair stand on these bays, counted from the room's right end
## (RoomArt draws the desk 32-84 px from the right of a 6-bay room).
const MANAGER_DESK_FROM_RIGHT := [2, 3]


## The usable stretches (local px, from, to) of a room `width` bays wide whose bays `covered`
## (true = covered) are taken, each with the margins removed.
static func usable_stretches(width: int, covered: Array[bool]) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var start := -1
	for b in range(width + 1):
		var free := b < width and not covered[b]
		if free and start == -1:
			start = b
		elif not free and start != -1:
			var a := start * BAY_PX + MARGIN
			var z := b * BAY_PX - MARGIN
			out.append(Vector2(a, z))
			start = -1
	return out


## Vector2i(places kept, places the room has) for `type_id` with `covered` bays. Rooms without
## places (lobbies) keep 0 of 0. Uncovered rooms keep all.
static func places_kept(type_id: String, width: int, covered: Array[bool]) -> Vector2i:
	var any := false
	for c: bool in covered:
		any = any or c
	match type_id:
		"office":
			if not any:
				return Vector2i(6, 6)
			var st := usable_stretches(width, covered)
			for k in range(3, -1, -1):
				var units: Array[String] = []
				for i in k:
					units.append("desk")
				if fits(units, st, false):
					return Vector2i(2 * k, 6)
			return Vector2i(0, 6)
		"cafe":
			if not any:
				return Vector2i(CAFE_SEATS, CAFE_SEATS)
			var st := usable_stretches(width, covered)
			var most := maxi(1, int((width * BAY_PX * 0.5) / 44.0))
			var best := 0
			for t in range(most, -1, -1):
				for s in range(CAFE_SEATS - 2 * t, -1, -1):
					if 2 * t + s <= best:
						break
					var units: Array[String] = []
					for i in t:
						units.append("table")
					for i in s:
						units.append("stool")
					if fits(units, st, false):
						best = 2 * t + s
						break
			return Vector2i(best, CAFE_SEATS)
		"apartment":
			if not any:
				return Vector2i(3, 3)
			var st := usable_stretches(width, covered)
			var best := 0
			var kinds: Array[String] = ["living", "kitchen", "bedroom"]
			for mask in range(6, -1, -1):
				var units: Array[String] = []
				var places := 0
				for i in 3:
					if mask & (1 << i):
						units.append(kinds[i])
						places += int(UNITS[kinds[i]][1])
				if places > best and fits(units, st, true):
					best = places
			# The bedroom holds no place of its own, but a flat keeps its places only with all three
			# units: short of that it reports fewer than all, never "3 of 3".
			return Vector2i(3 if fits(kinds, st, true) else mini(best, 2), 3)
		"manager_office":
			for from_right: int in MANAGER_DESK_FROM_RIGHT:
				var b := width - from_right
				if b >= 0 and b < width and covered[b]:
					return Vector2i(0, 1)
			return Vector2i(1, 1)
	return Vector2i.ZERO


## Whether `units` (in this order, or any order when `permute`) can be shared between the
## stretches, each stretch's units in a row, with every unit at MIN_SCALE or more. No units fit
## anywhere.
static func fits(units: Array[String], stretches: Array[Vector2], permute: bool) -> bool:
	if units.is_empty():
		return true
	if stretches.is_empty():
		return false
	var orders: Array = [units]
	if permute:
		orders = _permutations(units)
	for order: Array in orders:
		if _fits_in_order(order, stretches, 0, 0):
			return true
	return false


static func _fits_in_order(order: Array, stretches: Array[Vector2], unit: int, stretch: int) -> bool:
	if unit == order.size():
		return true
	if stretch == stretches.size():
		return false
	var w := stretches[stretch].y - stretches[stretch].x
	var total := 0.0
	# Put the next n units in this stretch (n = 0 leaves it a niche), then the rest further on.
	for n in range(0, order.size() - unit + 1):
		if n > 0:
			total += float(UNITS[order[unit + n - 1]][0])
			if w <= 0.0 or w / total < MIN_SCALE - 0.000001:
				break
		if _fits_in_order(order, stretches, unit + n, stretch + 1):
			return true
	return false


static func _permutations(units: Array) -> Array:
	if units.size() <= 1:
		return [units.duplicate()]
	var out: Array = []
	for i in units.size():
		var rest := units.duplicate()
		var head: Variant = rest.pop_at(i)
		for tail: Array in _permutations(rest):
			out.append([head] + tail)
	return out
