## P2-DESIGN 3.2 / 4.9: sixteen rider slots in three staggered depth rows, every one inside the
## car interior, no two at the same position. Created By Shane BlackbuRn
extends TestCase


func test_sixteen_slots_fit_the_car_in_three_rows() -> void:
	var shaft := Vector2(3 * WorldGrid.BAY_W, 7 * WorldGrid.FLOOR_H)
	var car := TransportArt.car_rect(shaft, 3.0)
	var seen: Dictionary[Vector2, int] = {}
	var rows := [0, 0, 0]
	for slot in 16:
		var f := TransportArt.rider_slot_foot(car, slot)
		rows[int(f.z)] += 1
		# A figure is about 9 px wide: its centre must keep 3 px from each car wall.
		check(f.x >= car.position.x + 3.0 and f.x <= car.end.x - 3.0, "slot %d inside the car (x %.1f)" % [slot, f.x])
		check(f.y <= car.end.y and f.y >= car.end.y - 12.0, "slot %d stands on the car floor (y %.1f)" % [slot, f.y])
		var key := Vector2(snappedf(f.x, 0.1), snappedf(f.y, 0.1))
		check(not seen.has(key), "slot %d has its own position (shared with %d)" % [slot, seen.get(key, -1)])
		seen[key] = slot
	check_eq(rows, [6, 5, 5], "6 front, 5 middle, 5 back")
	# Heads stay visible: within a row figures are at least 7 px apart; rows differ in height.
	for row: int in 3:
		var xs: Array[float] = []
		for slot in 16:
			var f := TransportArt.rider_slot_foot(car, slot)
			if int(f.z) == row:
				xs.append(f.x)
		xs.sort()
		for i in range(1, xs.size()):
			check(xs[i] - xs[i - 1] >= 7.0, "row %d: neighbours %.1f px apart" % [row, xs[i] - xs[i - 1]])
