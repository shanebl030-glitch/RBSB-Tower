## ST2: someone on a stair flight is drawn on a continuous path: from the lower landing point
## (where the simulation puts them, a little way into the drawn flight) back to the foot of the
## flight, up the treads, and on to the upper landing point. Both ends meet the floor exactly, so
## stepping on or off the stairs never jumps (the two-building day exposed an 18 px jump).
## Created By Shane BlackbuRn
extends TestCase

const FLIGHT := Vector2(200.0, 242.0)
const LO_Y := -8.0
const HI_Y := -104.0


func _at(up: float) -> Vector2:
	return SimLayer.stairs_path_point(208.0, 240.0, FLIGHT, LO_Y, HI_Y, up)


func test_the_ends_are_the_landing_points_on_the_floors() -> void:
	check_eq(_at(0.0), Vector2(208.0, LO_Y), "at the start: the lower landing point, on the lower floor")
	check_eq(_at(1.0), Vector2(240.0, HI_Y), "at the end: the upper landing point, on the upper floor")


func test_the_middle_is_on_the_treads() -> void:
	for i in range(1, 20):
		var p := _at(i / 20.0)
		if p.x >= FLIGHT.x and p.x <= FLIGHT.y and p.y < LO_Y - 0.01 and p.y > HI_Y + 0.01:
			var tread_y := lerpf(LO_Y, HI_Y, inverse_lerp(FLIGHT.x, FLIGHT.y, p.x))
			check(absf(p.y - tread_y) < 0.01, "at %.2f the feet are on the flight (%.1f vs %.1f)" % [i / 20.0, p.y, tread_y])
	check(_at(0.5).y < LO_Y - 20.0 and _at(0.5).y > HI_Y + 20.0, "half way, half way up")


func test_the_path_is_continuous_and_rises_steadily() -> void:
	var prev := _at(0.0)
	var worst := 0.0
	for i in range(1, 241):
		var p := _at(i / 240.0)
		worst = maxf(worst, p.distance_to(prev))
		check(p.y <= prev.y + 0.001, "never goes down on the way up")
		prev = p
	check(worst < 1.0, "small steps only (largest %.2f px in 1/240)" % worst)


func test_without_a_flight_a_straight_line() -> void:
	var p := SimLayer.stairs_path_point(208.0, 240.0, Vector2.ZERO, LO_Y, HI_Y, 0.5)
	check(p.is_equal_approx(Vector2(224.0, (LO_Y + HI_Y) / 2.0)), "half way along the line: %s" % p)
