## Stair walking (Shano, 31 December 2026: "some people walk up and down the stairs correctly but
## others still slide"). Going down, the walk cycle hardly advanced (the old formula added height
## climbed, which shrinks on the way down) and on the bottom landing people faced against their
## motion. The cycle now follows the length walked along the stair path, in every direction and
## below ground. Each part of the path at least half a stride long is walked facing the way the feet
## go; the short steps back between a landing point and the end of the flight (8 px at the foot,
## 2 px at the top here: 1-4 frames at 1x) are taken facing the flight with the feet planted (a
## small step back), rather than turning round and back again.
## Presentation only. Created By Shane BlackbuRn
extends TestCase

## The drawn flight of a one-bay stair core (as in test_st2_stair_path): the lower landing point
## lies 8 px past the foot of the flight, so the path first runs back to it; the upper one 2 px short
## of its top.
const FLIGHT := Vector2(200.0, 242.0)
const LOWER_X := 208.0
const UPPER_X := 240.0
const STRIDE := 40.0


func _walk(up_or_down: bool, k: float, lo_y: float = -8.0, hi_y: float = -104.0) -> Array:
	return SimLayer.stairs_walk(LOWER_X, UPPER_X, FLIGHT, lo_y, hi_y, k, up_or_down, STRIDE)


func test_the_point_is_the_stair_path_point() -> void:
	for k: float in [0.0, 0.1, 0.4, 0.75, 1.0]:
		var up: Vector2 = _walk(true, k)[0]
		var down: Vector2 = _walk(false, k)[0]
		check(up.is_equal_approx(SimLayer.stairs_path_point(LOWER_X, UPPER_X, FLIGHT, -8.0, -104.0, k)), "up at %.2f on the path" % k)
		check(down.is_equal_approx(SimLayer.stairs_path_point(LOWER_X, UPPER_X, FLIGHT, -8.0, -104.0, 1.0 - k)), "down at %.2f on the path" % k)


## The walk cycle (loop distance, as frame_for reads it: x * facing) keeps pace with the feet,
## whichever way and on whatever floor: never standing still while they move (sliding). It runs
## forwards whenever they move the way they face, and backwards with them only on a short step
## back (feet planted).
func test_the_cycle_keeps_pace_with_the_feet_both_ways_and_below_ground() -> void:
	for floors: Array in [[-8.0, -104.0, "above ground"], [184.0, 88.0, "below ground"], [88.0, -8.0, "basement to ground"]]:
		for going_up: bool in [true, false]:
			var name := "%s %s" % [floors[2], "up" if going_up else "down"]
			var moved := 0.0
			var paced := 0.0
			var back := 0.0
			var last: Array = _walk(going_up, 0.0, floors[0], floors[1])
			for i in range(1, 801):
				var k := i / 800.0
				var now: Array = _walk(going_up, k, floors[0], floors[1])
				# Totals over consecutive samples.
				moved += (now[0] as Vector2).distance_to(last[0])
				paced += absf(float(now[2]) - float(last[2]))
				last = now
				# The rate at this point, over a tiny step (no sample straddles a corner of the path).
				var prev: Array = _walk(going_up, k - 1e-5, floors[0], floors[1])
				var a: Vector2 = prev[0]
				var b: Vector2 = now[0]
				var step := b.distance_to(a)
				var adv: float = float(now[2]) - float(prev[2])
				if step > 1e-7:
					check(absf(adv) > 0.5 * step and absf(adv) < 1.5 * step, "%s at %d: the cycle keeps pace (%.6f for %.6f px)" % [name, i, adv, step])
					var with_facing := signf(b.x - a.x) == float(now[1]) or absf(b.y - a.y) > 1e-7
					if with_facing:
						check(adv > 0.0, "%s at %d: forwards when moving the way they face" % [name, i])
					else:
						check(adv < 0.0, "%s at %d: a step back runs the cycle back (feet planted)" % [name, i])
						back += 1.0
			# Lining up with the walk before and after may stretch the cycle by at most half a stride.
			check(absf(paced - moved) <= STRIDE / 2.0 + 0.01, "%s: the cycle covers the path (%.1f for %.1f px)" % [name, paced, moved])
			# The path is walked at an even pace, so samples measure length: only the 8 + 2 px steps back.
			check(back / 800.0 * moved <= 10.5, "%s: only the short steps back are backwards (%.1f px)" % [name, back / 800.0 * moved])


func test_the_flight_is_climbed_facing_up_it_without_turning_round() -> void:
	for going_up: bool in [true, false]:
		for i in range(0, 401):
			var w: Array = _walk(going_up, i / 400.0)
			check_eq(float(w[1]), 1.0 if going_up else -1.0, "%s at %.3f: facing along the flight" % ["up" if going_up else "down", i / 400.0])


## With long stretches to the landing points (a wide stair core), each is walked facing its way.
func test_long_stretches_are_walked_facing_their_way() -> void:
	var flight := Vector2(200.0, 242.0)
	for going_up: bool in [true, false]:
		var turns := 0
		var last := 0.0
		for i in range(1, 801):
			var k := i / 800.0
			var now: Array = SimLayer.stairs_walk(300.0, 120.0, flight, -8.0, -104.0, k, going_up, STRIDE)
			var before: Array = SimLayer.stairs_walk(300.0, 120.0, flight, -8.0, -104.0, k - 1e-4, going_up, STRIDE)
			var dx := (now[0] as Vector2).x - (before[0] as Vector2).x
			if absf(dx) > 1e-6:
				check_eq(float(now[1]), signf(dx), "%s at %.3f: facing the way they move" % ["up" if going_up else "down", k])
			if last != 0.0 and float(now[1]) != last:
				turns += 1
			last = float(now[1])
		check_eq(turns, 2, "%s: back to the foot of the flight, up it, back along the landing" % ("up" if going_up else "down"))


## Where the climb starts and ends, the cycle matches the ordinary walk on the floor (x * facing,
## modulo a stride), so stepping on and off the stairs keeps the step.
func test_the_cycle_meets_the_floor_walk_at_both_ends() -> void:
	for going_up: bool in [true, false]:
		var first: Array = _walk(going_up, 0.0)
		var last: Array = _walk(going_up, 1.0)
		var a: Vector2 = first[0]
		var b: Vector2 = last[0]
		check(absf(_wrap(float(first[2]) - a.x * float(first[1]))) < 0.01, "%s: on at the floor walk's phase" % ("up" if going_up else "down"))
		check(absf(_wrap(float(last[2]) - b.x * float(last[1]))) < 0.01, "%s: off at the floor walk's phase" % ("up" if going_up else "down"))


func _wrap(v: float) -> float:
	return fposmod(v + STRIDE / 2.0, STRIDE) - STRIDE / 2.0
