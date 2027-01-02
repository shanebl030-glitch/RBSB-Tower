## TI2 (approved "stop then pivot", 31 December 2026, docs/B4-TRANSITIONS-INTEGRATION-PROPOSAL.md): an
## optional on-the-spot pivot in the sprite set, played by time like the settle: from the standing pose
## (facing along the corridor) to facing away from the camera, held there, and played backwards to turn back.
## Synthetic atlases (the real ones are private). Fixture: height 1.75 m; pivot 4 cells over 0.9 m of
## walking time. Created By Shane BlackbuRn
extends TestCase

const H := 47.0
const PIVOT := {"walk_m": [0.0, 0.3, 0.6, 0.9]}


func _k() -> float:
	return H / 1.75


func _pivoting() -> SpritePeople:
	return SpritePeople.load_from(B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "", null, PIVOT))


func _plain() -> SpritePeople:
	return SpritePeople.load_from(B1Fixtures.write_transition_atlas())


func test_a_set_with_a_pivot_loads_it() -> void:
	var sp := _pivoting()
	check(sp != null and sp.has_transitions(), "the takes load")
	check(sp.has_pivot(), "the pivot loads (%s)" % sp.pivot_reason)
	check_eq(sp.pivot_first, 8 + 6 + 5, "after the stop's cells")
	check_eq(sp.pivot_away_cell(), 8 + 6 + 5 + 3, "its last cell faces away from the camera")
	check(is_equal_approx(sp.pivot_px(H), 0.9 * _k()), "it lasts 0.9 m of walking time, in px (%f)" % sp.pivot_px(H))


func test_the_pivot_plays_forwards_by_time_then_holds_facing_away() -> void:
	var sp := _pivoting()
	var k := _k()
	check_eq(sp.pivot_cell(-1.0, H), -1, "not begun: none")
	check_eq(sp.pivot_cell(0.0, H), sp.pivot_first, "begins at its first cell")
	check_eq(sp.pivot_cell(0.29 * k, H), sp.pivot_first, "still the first cell")
	check_eq(sp.pivot_cell(0.3 * k, H), sp.pivot_first + 1, "then the second")
	check_eq(sp.pivot_cell(0.9 * k, H), sp.pivot_away_cell(), "at its end: facing away")
	check_eq(sp.pivot_cell(50.0 * k, H), sp.pivot_away_cell(), "and holds facing away")
	var last := -1
	for i in 120:
		var c := sp.pivot_cell(float(i) * 0.01 * k, H)
		check(c >= last, "never steps backwards")
		last = c


func test_turning_back_plays_it_backwards_then_ends() -> void:
	var sp := _pivoting()
	var k := _k()
	check_eq(sp.pivot_back_cell(0.0, H), sp.pivot_away_cell(), "turning back begins facing away")
	check_eq(sp.pivot_back_cell(0.3 * k, H), sp.pivot_first + 2, "then steps back through the turn")
	check_eq(sp.pivot_back_cell(0.89 * k, H), sp.pivot_first, "nearly round: its first cell")
	check_eq(sp.pivot_back_cell(0.9 * k + 0.01, H), -1, "then it is over (the walk takes over)")
	check_eq(sp.pivot_back_cell(-1.0, H), -1, "not begun: none")


func test_an_invalid_pivot_is_dropped_and_the_takes_kept() -> void:
	var bad := [
		{"walk_m": [0.0, 0.3, 0.2, 0.9]},
		{"walk_m": [0.1, 0.3, 0.6, 0.9]},
		{"walk_m": [0.0]},
		{"walk_m": [0.0, 0.3, 0.6, 0.9], "first": 3},
		{"walk_m": [0.0, 0.3, 0.6, 0.9], "first": 100},
		{"walk_m": [0.0, 0.3, 0.6, 1.0e9]},  # (JSON cannot hold INF; an absurd value tests the same bound)
		{"walk_m": "x"},
	]
	for pv: Dictionary in bad:
		var sp := SpritePeople.load_from(B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "", null, pv))
		check(sp != null and sp.has_transitions(), "the takes stay (%s)" % str(pv))
		check(sp != null and not sp.has_pivot() and sp.pivot_reason != "", "the pivot is dropped with a reason (%s)" % str(pv))


func test_a_set_without_a_pivot_has_none() -> void:
	var sp := _plain()
	check(not sp.has_pivot(), "no pivot")
	check_eq(sp.pivot_reason, "", "and nothing to report")
	check_eq(sp.pivot_cell(0.0, H), -1, "nothing to play")
	check_eq(sp.pivot_back_cell(0.0, H), -1, "nor to turn back")


## TI2 timing (Shano's beta 9 playtest, James 8273331650): the set may carry the motion's real
## duration (`times_s`, seconds per cell, rising from 0, one per walk_m entry). The turn is then played
## at that real pace at 1x instead of at walking pace. Without it, the walking pace stays.
func test_the_pivot_reads_its_real_duration() -> void:
	var sp := SpritePeople.load_from(B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "", null,
			{"walk_m": [0.0, 0.3, 0.6, 0.9], "times_s": [0.0, 0.4, 0.8, 1.2]}))
	check(sp.has_pivot(), "loads (%s)" % sp.pivot_reason)
	check(is_equal_approx(sp.pivot_seconds(), 1.2), "its real duration is the last time (%f)" % sp.pivot_seconds())
	check_eq(_pivoting().pivot_seconds(), 0.0, "without times_s: none (walking pace is used)")
	check_eq(_plain().pivot_seconds(), 0.0, "no pivot: none")


func test_invalid_times_drop_the_pivot_with_a_reason() -> void:
	var bad := [
		{"walk_m": [0.0, 0.3, 0.6, 0.9], "times_s": [0.0, 0.4, 0.8]},
		{"walk_m": [0.0, 0.3, 0.6, 0.9], "times_s": [0.1, 0.4, 0.8, 1.2]},
		{"walk_m": [0.0, 0.3, 0.6, 0.9], "times_s": [0.0, 0.8, 0.4, 1.2]},
		{"walk_m": [0.0, 0.3, 0.6, 0.9], "times_s": [0.0, 0.4, 0.8, 1.0e9]},
		{"walk_m": [0.0, 0.3, 0.6, 0.9], "times_s": "x"},
	]
	for pv: Dictionary in bad:
		var sp := SpritePeople.load_from(B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "", null, pv))
		check(sp != null and sp.has_transitions(), "the takes stay (%s)" % str(pv))
		check(sp != null and not sp.has_pivot() and sp.pivot_reason != "", "the pivot is dropped with a reason (%s)" % str(pv))
