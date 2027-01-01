## TI3 (look approved by Shano, 1 January 2027; docs/B4-TI3-SOURCE-REVIEW.md §5-6): an optional authored
## 180-degree standing turn in the sprite set, played by real time: from the standing pose facing one way to
## standing facing the other way (its last cell matches the mirrored standing cell). Synthetic atlases (the real
## ones are private). Fixture: turn 5 cells over 2.0 s. Created By Shane BlackbuRn
extends TestCase

const TURN := {"times_s": [0.0, 0.5, 1.0, 1.5, 2.0], "turn_deg": 180}


func _turning(pivot: Variant = null) -> SpritePeople:
	return SpritePeople.load_from(B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "", null, pivot, TURN))


func test_a_set_with_a_turn_loads_it() -> void:
	var sp := _turning()
	check(sp != null and sp.has_transitions(), "the takes load")
	check(sp.has_turn(), "the turn loads (%s)" % sp.turn_reason)
	check_eq(sp.turn_first, 8 + 6 + 5, "after the stop's cells")
	check(is_equal_approx(sp.turn_seconds(), 2.0), "it lasts its last time (%f)" % sp.turn_seconds())


func test_it_follows_a_pivot_when_both_are_there() -> void:
	var sp := _turning({"walk_m": [0.0, 0.3, 0.6, 0.9]})
	check(sp.has_pivot() and sp.has_turn(), "both load (%s / %s)" % [sp.pivot_reason, sp.turn_reason])
	check_eq(sp.turn_first, 8 + 6 + 5 + 4, "after the pivot's cells")


func test_the_turn_plays_by_real_time_then_is_over() -> void:
	var sp := _turning()
	var f := sp.turn_first
	check_eq(sp.turn_cell(-0.01), -1, "not begun: none")
	check_eq(sp.turn_cell(0.0), f, "begins at its first cell (the standing pose)")
	check_eq(sp.turn_cell(0.49), f, "still the first cell")
	check_eq(sp.turn_cell(0.5), f + 1, "then the second")
	check_eq(sp.turn_cell(1.99), f + 3, "the last step before the end")
	check_eq(sp.turn_cell(2.0), -1, "at its end it is over: they stand facing the other way")
	var last := -1
	for i in 200:
		var c := sp.turn_cell(float(i) * 0.01)
		check(c >= last, "never steps backwards")
		last = c


func test_an_invalid_turn_is_dropped_and_the_takes_kept() -> void:
	var bad := [
		{"times_s": [0.0, 0.5, 0.4, 2.0], "turn_deg": 180},
		{"times_s": [0.1, 0.5, 1.0, 2.0], "turn_deg": 180},
		{"times_s": [0.0], "turn_deg": 180},
		{"times_s": [0.0, 0.5, 1.0, 2.0], "turn_deg": 90},
		{"times_s": [0.0, 0.5, 1.0, 2.0]},
		{"times_s": [0.0, 0.5, 1.0, 2.0], "turn_deg": 180, "first": 3},
		{"times_s": [0.0, 0.5, 1.0, 2.0], "turn_deg": 180, "first": 100},
		{"times_s": [0.0, 0.5, 1.0, 1.0e9], "turn_deg": 180},
		{"times_s": "x", "turn_deg": 180},
	]
	for tv: Dictionary in bad:
		var sp := SpritePeople.load_from(B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "", null, null, tv))
		check(sp != null and sp.has_transitions(), "the takes stay (%s)" % str(tv))
		check(sp != null and not sp.has_turn() and sp.turn_reason != "", "the turn is dropped with a reason (%s)" % str(tv))


func test_a_set_without_a_turn_has_none() -> void:
	var sp := SpritePeople.load_from(B1Fixtures.write_transition_atlas())
	check(not sp.has_turn(), "no turn")
	check_eq(sp.turn_reason, "", "and nothing to report")
	check_eq(sp.turn_seconds(), 0.0, "no length")
	check_eq(sp.turn_cell(0.0), -1, "nothing to play")
