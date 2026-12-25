## U4b (docs/RETROFIT-PROPOSAL.md §7, §15.1): a room crossed by lift shafts keeps every place
## (desk, home place, café seat) and lays its furniture out over the uncovered stretches only, at
## no less than 70 % scale, with a plant niche where a stretch is too narrow and a documented
## compact layout when nothing else fits. Pure layout (no scene).
## Created By Shane BlackbuRn
extends TestCase

const BAY := WorldGrid.BAY_W


func _size(width_bays: int) -> Vector2:
	return Vector2(width_bays * BAY, WorldGrid.FLOOR_H)


## Shaft spans in local pixels from bay offsets (first bay, bays).
func _cover(spans: Array) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for s: Array in spans:
		out.append(Vector2(s[0] * BAY, (s[0] + s[1]) * BAY))
	return out


func _spots(type_id: String) -> int:
	return {"office": 6, "apartment": 3, "cafe": RoomSpots.CAFE_SEATS}[type_id]


func _inside_any(x: float, spans: Array[Vector2]) -> bool:
	for s: Vector2 in spans:
		if x > s.x and x < s.y:
			return true
	return false


func test_an_uncovered_room_keeps_the_classic_drawing() -> void:
	for id: String in ["office", "apartment", "cafe", "lobby"]:
		check(RoomLayout.build(id, _size(8), [] as Array[Vector2], -1.0) == null, "%s with no shaft: classic" % id)
	check(RoomLayout.build("lobby", _size(6), _cover([[0, 3]]), -1.0) == null, "lobbies keep their own U3 layout")


## Every offset of a 3-bay shaft through each room type: every place is kept, drawn on floor
## that is not covered, at 70 % scale or more (or in the documented compact layout), and nothing
## overlaps a shaft.
func test_every_offset_keeps_every_place_on_uncovered_floor() -> void:
	var widths := {"cafe": 6, "office": 8, "apartment": 12}
	for id: String in widths:
		var w: int = widths[id]
		for off in range(-2, w):
			var first := maxi(off, 0)
			var bays := mini(off + 3, w) - first
			if bays <= 0 or bays >= w:
				continue
			var cover := _cover([[first, bays]])
			var l := RoomLayout.build(id, _size(w), cover, -1.0)
			check(l != null, "%s offset %d: re-laid" % [id, off])
			if l == null:
				continue
			check(not l.compact, "%s offset %d: one 3-bay shaft never needs the compact layout" % [id, off])
			for spot in _spots(id):
				var p: Array = l.spot(spot)
				var foot: Vector2 = p[0]
				check(not _inside_any(foot.x, cover), "%s offset %d spot %d at x %.1f is not under the shaft" % [id, off, spot, foot.x])
				check(foot.x >= 0.0 and foot.x <= w * BAY, "%s offset %d spot %d inside the room" % [id, off, spot])
			for it: RoomLayout.Item in l.items:
				check(l.compact or it.scale >= RoomLayout.MIN_SCALE - 0.0001, "%s offset %d: %s at %.2f scale" % [id, off, it.kind, it.scale])
				check(it.scale <= 1.0001, "never enlarged")
				var half := it.nominal * it.scale * 0.5
				check(not _inside_any(it.x - half + 0.5, cover) and not _inside_any(it.x + half - 0.5, cover)
						and not _covers_any(it.x - half, it.x + half, cover),
						"%s offset %d: %s (%.1f–%.1f) clear of the shaft" % [id, off, it.kind, it.x - half, it.x + half])


func _covers_any(a: float, b: float, spans: Array[Vector2]) -> bool:
	for s: Vector2 in spans:
		if a < s.y and b > s.x and not (a >= s.y or b <= s.x):
			if minf(b, s.y) - maxf(a, s.x) > 0.5:
				return true
	return false


func test_items_in_one_stretch_never_overlap_each_other() -> void:
	for id: String in ["cafe", "office", "apartment"]:
		var w: int = {"cafe": 6, "office": 8, "apartment": 12}[id]
		for first in range(0, w - 3 + 1):
			var l := RoomLayout.build(id, _size(w), _cover([[first, 3]]), -1.0)
			var spans: Array = []
			for it: RoomLayout.Item in l.items:
				var half := it.nominal * it.scale * 0.5
				spans.append(Vector2(it.x - half, it.x + half))
			spans.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
			for i in range(1, spans.size()):
				check(spans[i].x >= (spans[i - 1] as Vector2).y - 0.01, "%s shaft at %d: items %d and %d overlap" % [id, first, i - 1, i])


func test_a_stretch_too_narrow_for_any_item_is_a_niche_and_its_places_move() -> void:
	# An 8-bay office with a shaft at bays 1-3: bay 0 alone (32 px) cannot hold a desk column at
	# 70 %, so it is a plant niche and all six desks sit in bays 4-7.
	var cover := _cover([[1, 3]])
	var l := RoomLayout.build("office", _size(8), cover, -1.0)
	check(not l.compact, "the normal layout fits")
	check_eq(l.niches.size(), 1, "one niche")
	check(l.niches[0].y <= BAY + 0.01, "the niche is bay 0")
	for spot in 6:
		check((l.spot(spot)[0] as Vector2).x > 4 * BAY, "desk %d in bays 4-7" % spot)


func test_places_are_shared_between_stretches_in_proportion_to_width() -> void:
	# A 12-bay flat with a shaft at bays 4-6: 4 bays left, 5 right. Both stretches are used.
	var l := RoomLayout.build("apartment", _size(12), _cover([[4, 3]]), -1.0)
	var used: Dictionary[int, bool] = {}
	for it: RoomLayout.Item in l.items:
		used[it.stretch] = true
	check_eq(used.size(), 2, "both stretches are furnished")
	check(l.niches.is_empty(), "no niche")


func test_a_crossed_cafe_keeps_its_eight_seats_and_a_counter() -> void:
	for first in range(0, 4):
		var l := RoomLayout.build("cafe", _size(6), _cover([[first, 3]]), -1.0)
		var stools := 0
		var tables := 0
		for it: RoomLayout.Item in l.items:
			if it.kind == "stool":
				stools += 1
			elif it.kind == "table":
				tables += 1
		check_eq(stools + 2 * tables, RoomSpots.CAFE_SEATS, "shaft at %d: eight seats" % first)
		check_eq(l.tables, tables, "the layout reports its tables (steam follows them)")
		check(stools > 0, "a counter with stools remains")
		# Standing places past the seats stay on uncovered floor too.
		for k in range(8, 40):
			var x: float = (l.spot(k)[0] as Vector2).x
			check(not _inside_any(x, l.cover), "shaft at %d: standing place %d clear" % [first, k])


func test_when_nothing_fits_the_documented_compact_layout_keeps_every_place() -> void:
	# Grandfathered close shafts (gap 0) through an 8-bay office leave bays 6-7 only (64 px): six
	# desk columns cannot fit at 70 %, so the office uses its bench row; no place is omitted.
	var cover := _cover([[0, 3], [3, 3]])
	var l := RoomLayout.build("office", _size(8), cover, -1.0)
	check(l.compact, "compact bench row")
	var xs: Array[float] = []
	for spot in 6:
		var x: float = (l.spot(spot)[0] as Vector2).x
		check(x > 6 * BAY and x < 8 * BAY, "desk %d on the bench in bays 6-7: %.1f" % [spot, x])
		check(not xs.has(x), "distinct places")
		xs.append(x)
	var cafe := RoomLayout.build("cafe", _size(6), _cover([[0, 3], [3, 2]]), -1.0)
	check(cafe.compact, "a café with one bay left stands its guests at a ledge")
	for spot in 12:
		check((cafe.spot(spot)[0] as Vector2).x > 5 * BAY, "café place %d in bay 5" % spot)


func test_the_entrance_sign_sits_at_the_arrival_point() -> void:
	var l := RoomLayout.build("office", _size(8), _cover([[0, 3]]), 5.5 * BAY)
	check_eq(l.entry_x, 5.5 * BAY, "the sign is drawn where people arrive")


func test_layouts_are_deterministic_and_comparable() -> void:
	var a := RoomLayout.build("apartment", _size(12), _cover([[2, 3]]), 200.0)
	var b := RoomLayout.build("apartment", _size(12), _cover([[2, 3]]), 200.0)
	var c := RoomLayout.build("apartment", _size(12), _cover([[3, 3]]), 200.0)
	check(a.equals(b), "the same inputs, the same layout")
	check(not a.equals(c), "a moved shaft changes the layout")


func test_flat_windows_follow_the_relaid_rooms_and_avoid_the_shaft() -> void:
	var cover := _cover([[4, 3]])
	var l := RoomLayout.build("apartment", _size(12), cover, -1.0)
	check_eq(l.windows().size(), 2, "living room and bedroom windows")
	for w: Rect2 in l.windows():
		check(not _covers_any(w.position.x, w.end.x, cover), "window %s clear of the shaft" % w)


## Spots are what the people painter uses: RoomArt.spot_place with a layout answers from it.
func test_spot_place_uses_the_layout() -> void:
	var cover := _cover([[0, 3]])
	var l := RoomLayout.build("office", _size(8), cover, -1.0)
	for spot in 6:
		var p := RoomArt.spot_place("office", _size(8), 7, spot, l)
		check_eq(p[0], l.spot(spot)[0], "desk %d from the layout" % spot)
	var classic := RoomArt.spot_place("office", _size(8), 7, 0)
	check(classic.size() == 4, "the classic contract is unchanged")


## The re-laid drawing records without errors for every offset (no self-intersecting polygons).
func test_relaid_rooms_draw_cleanly_at_every_offset() -> void:
	var widths := {"cafe": 6, "office": 8, "apartment": 12}
	for id: String in widths:
		var w: int = widths[id]
		for first in range(0, w - 2):
			var l := RoomLayout.build(id, _size(w), _cover([[first, 3]]), -1.0)
			var m := ArtMesh.new()
			RoomArt.draw_static(m, id, _size(w), Paint.rng_for(first), 0, null, l)
			check(m.vertex_count() > 300, "%s shaft at %d draws its interior (%d vertices)" % [id, first, m.vertex_count()])
			var a := ArtMesh.new()
			RoomArt.draw_animated(a, id, _size(w), 99, 1.5, 0, null, null, l)
