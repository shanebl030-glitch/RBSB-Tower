## Numbered lift shafts (docs/SHAFT-FLOOR-NUMBERS.md): a large grey floor number on the shaft's
## rear panel at every landing, aligned with its floor, covered by the car as it passes. Drawing
## only: nothing in the simulation or the saves changes. Created By Shane BlackbuRn
extends TestCase

const H := WorldGrid.FLOOR_H


func _shaft(storeys: int) -> Vector2:
	return Vector2(3 * WorldGrid.BAY_W, storeys * H)


func test_landings_are_named_with_the_tower_convention_top_first() -> void:
	check_eq(TransportArt.landing_labels(-2, 5), PackedStringArray(["2", "1", "G", "B1", "B2"]), "B2..2")
	check_eq(TransportArt.landing_labels(0, 1), PackedStringArray(["G"]), "one storey")
	check_eq(TransportArt.landing_labels(-3, 33), PackedStringArray(Array(range(29, -4, -1)).map(func(f: int) -> String: return Floors.label(f))),
			"the whole plot, B3..29")


func test_every_number_sits_centred_inside_its_own_storey() -> void:
	var s := _shaft(6)
	for k in 6:
		var r := TransportArt.floor_number_rect(s, k)
		check(absf(r.get_center().x - s.x * 0.5) < 0.01, "storey %d: centred across the shaft" % k)
		check(r.position.y >= k * H + TransportArt.CEIL and r.end.y <= (k + 1) * H - WorldGrid.SLAB,
				"storey %d: between its ceiling and its floor slab (%s)" % [k, r])
		check(r.size.y >= H * 0.38, "storey %d: large (%.0f px of a %d px storey)" % [k, r.size.y, H])
		check(r.position.x >= 14.0 and r.end.x <= s.x - 14.0, "storey %d: clear of the guide rails" % k)


func test_the_widest_labels_fit_the_panel() -> void:
	var s := _shaft(4)
	var box := TransportArt.floor_number_rect(s, 0)
	for t: String in ["G", "1", "8", "B1", "B3", "10", "29", "88"]:
		var w := ShaftGlyphs.text_width(t, box.size.y)
		check(w <= box.size.x + 0.01, "'%s' fits (%.1f of %.1f px)" % [t, w, box.size.x])
		check(ShaftGlyphs.has_all(t), "'%s' has glyphs" % t)
	# Neighbouring letters never touch: the gap is wider than a stroke.
	var sw := box.size.y * ShaftGlyphs.STROKE
	var u := (box.size.y - sw) / ShaftGlyphs.GRID_H
	check(ShaftGlyphs.GAP * u - sw >= 2.5, "clear space between letters (%.1f px)" % (ShaftGlyphs.GAP * u - sw))


func test_the_car_covers_the_number_of_its_storey_and_reveals_the_others() -> void:
	var s := _shaft(5)
	for k in 5:
		var car := TransportArt.car_rect(s, float(k))
		check(car.encloses(TransportArt.floor_number_rect(s, k)), "car at storey %d hides that number" % k)
		for j in 5:
			if j != k:
				check(not car.intersects(TransportArt.floor_number_rect(s, j)), "car at storey %d leaves storey %d's number visible" % [k, j])
	# Half way between two storeys it covers part of each and neither completely.
	var mid := TransportArt.car_rect(s, 1.5)
	for k: int in [1, 2]:
		var n := TransportArt.floor_number_rect(s, k)
		check(mid.intersects(n) and not mid.encloses(n), "moving: number %d partly covered" % k)


func test_the_car_carries_its_lit_floor_indicator() -> void:
	var s := _shaft(5)
	for kf: float in [0.0, 1.5, 4.0]:
		var car := TransportArt.car_rect(s, kf)
		var ind := TransportArt.car_indicator_rect(car)
		check(ind.end.y <= car.position.y and ind.position.y >= car.position.y - 20.0, "at %.1f: just above the car" % kf)
		check(absf(ind.get_center().x - car.get_center().x) < 0.01, "at %.1f: centred on the car" % kf)


func test_the_shaft_drawing_has_a_number_per_landing() -> void:
	# draw_lift returns how many landing numbers it drew.
	for storeys: int in [1, 4, 9]:
		var rec := ArtMesh.new()
		var n := TransportArt.draw_lift(rec, _shaft(storeys), Paint.rng_for(7), -1)
		check_eq(n, storeys, "%d storeys: %d numbers" % [storeys, storeys])
		check(rec.vertex_count() > 0, "drawn")
