## TI1 (approved 31 December 2026, docs/B4-TRANSITIONS-INTEGRATION-PROPOSAL.md): captured start
## and stop takes for the sprite people, chosen by distance like the walk loop, so travel times,
## the simulation and saves never change. These tests use small synthetic atlases (the real ones
## are private). Fixture: stride 1.5 m, height 1.75 m; start take 2.0 m, stop take 1.5 m; the loop
## has 8 cells; the start hands over at loop phase 0.25 and the stop takes over at phase 0.625.
## Created By Shane BlackbuRn
extends TestCase

const H := 47.0
const INF_D := INF


func check_near(actual: float, expected: float, tolerance: float, message: String) -> bool:
	return check(absf(actual - expected) <= tolerance, "%s (got %s, expected %s ± %s)" % [message, actual, expected, tolerance])


func _sheet() -> SpritePeople:
	return SpritePeople.load_from(B1Fixtures.write_transition_atlas())


func _k() -> float:
	return H / 1.75


## Loop phase (cycles) shown by a loop cell; -1 for take cells.
func _loop_phase_of(sp: SpritePeople, cell: int) -> float:
	return (float(cell) + 0.5) / float(sp.frames) if cell < sp.frames else -1.0


func test_an_old_format_set_loads_unchanged_without_transitions() -> void:
	var sp := SpritePeople.load_from(B1Fixtures.write_atlas(8, 3))
	check(sp != null, "format-1 set still loads")
	check(not sp.has_transitions(), "no takes in an old set")
	check_eq(sp.stand_cell(), 3, "standing keeps the held frame of an old set")
	var abs_ph := sp.abs_phase(100.0, 1.0, H, 0.0)
	var plan := sp.plan_walk(abs_ph, H, 10.0, 30.0, true, true)
	check_eq(plan.y, SpritePeople.MODE_LOOP, "an old set always walks with the loop")
	check_eq(plan.x, sp.walk_frame(100.0, 1.0, H), "same cell as before TI1")


func test_a_grid_set_loads_its_takes_and_cells() -> void:
	var sp := _sheet()
	check(sp != null, "format-2 set loads")
	check(sp.has_transitions(), "takes read")
	check_eq(sp.transitions_reason, "", "no reason recorded for a valid set")
	check_eq(sp.frames, 8, "loop length unchanged")
	check_eq(sp.stand_cell(), 8, "standing uses the captured first frame of the start take")
	# Cell 9 sits in row 1, column 1 of an 8-column grid.
	var q := sp.quad(Vector2(100, 200), 1.0, H, 9, 1.0)
	var cell: Vector2 = sp.tier_meta(q.tier)["cell"] if false else Vector2(sp.tier_meta(q.tier)["cell"][0], sp.tier_meta(q.tier)["cell"][1])
	check_near(q.src.position.x, cell.x * 1.0, 0.001, "column 1")
	check_near(q.src.position.y, cell.y * 1.0, 0.001, "row 1")


func test_invalid_tables_keep_the_walk_but_drop_the_takes() -> void:
	var bad_cases: Array = [
		{"start": {"first": 8, "dist_m": [0.0, 1.0, 0.5, 2.0, 2.1, 2.2], "exit_phase": 0.25},
			"stop": {"first": 14, "remain_m": [1.5, 1.0, 0.6, 0.3, 0.0], "entry_phase": 0.6}, "stand_cell": 8},
		{"start": {"first": 8, "dist_m": [0.0, 0.4, 0.8, 1.2, 1.6, 2.0], "exit_phase": 1.5},
			"stop": {"first": 14, "remain_m": [1.5, 1.0, 0.6, 0.3, 0.0], "entry_phase": 0.6}, "stand_cell": 8},
		{"start": {"first": 8, "dist_m": [0.0, 0.4, 0.8, 1.2, 1.6, 2.0], "exit_phase": 0.25},
			"stop": {"first": 17, "remain_m": [1.5, 1.0, 0.6, 0.3, 0.0], "entry_phase": 0.6}, "stand_cell": 8},
		{"start": {"first": 8, "dist_m": [0.0, 0.4, 0.8, 1.2, 1.6, 2.0], "exit_phase": 0.25}, "stand_cell": 8},
		{"start": {"first": 8, "dist_m": [0.0, 0.4, 0.8, 1.2, 1.6, 2.0], "exit_phase": 0.25},
			"stop": {"first": 14, "remain_m": [1.5, 1.0, 0.6, 0.3, 0.2], "entry_phase": 0.6}, "stand_cell": 8},
		"not a dictionary",
	]
	for i in bad_cases.size():
		var sp := SpritePeople.load_from(B1Fixtures.write_transition_atlas(8, 6, 5, 8, bad_cases[i]))
		check(sp != null, "case %d: the walk still loads" % i)
		if sp == null:
			continue
		check(not sp.has_transitions(), "case %d: invalid takes are dropped" % i)
		check(sp.transitions_reason != "", "case %d: the reason is recorded for diagnostics" % i)
		check_eq(sp.stand_cell(), 3, "case %d: standing falls back to the held frame" % i)


func test_a_grid_image_of_the_wrong_size_rejects_the_whole_set() -> void:
	var dir := B1Fixtures.write_transition_atlas()
	var img := Image.create(10, 10, false, Image.FORMAT_RGBA8)
	img.save_png(dir.path_join("walk_96.png"))
	check(SpritePeople.load_from(dir) == null, "a damaged atlas is refused, so Classic is used")


func test_setting_off_plays_the_start_by_distance_then_joins_the_loop_in_step() -> void:
	var sp := _sheet()
	var ls := 2.0 * _k()
	var remain_total := 400.0
	var prev := -1
	for i in 54:
		var s := ls * float(i) / 53.0 * 0.999
		var plan := sp.plan_walk(sp.abs_phase(s, 1.0, H, 0.3), H, s, remain_total - s, true, false)
		check_eq(plan.y, SpritePeople.MODE_START, "start take while within its distance (%.1f px)" % s)
		check(plan.x >= 8 and plan.x < 14, "a start cell")
		check(plan.x >= prev, "start cells never step backwards")
		prev = plan.x
	check_eq(sp.plan_walk(0.0, H, 0.0, remain_total, true, false).x, 8, "at the standstill: the captured first frame")
	# Just past the take the loop continues from the hand-off phase (0.25 -> cell 2), no jump.
	var after := sp.plan_walk(sp.abs_phase(ls + 0.5, 1.0, H, 0.3), H, ls + 0.5, remain_total - ls - 0.5, true, false)
	check(after.y != SpritePeople.MODE_START, "past the take: the loop")
	check_eq(after.x, 2, "the loop resumes at the take's hand-off phase")


func test_arriving_plays_the_stop_and_the_loop_lines_up_before_it() -> void:
	var sp := _sheet()
	var le := 1.5 * _k()
	var st := sp.stride_px(H)
	# A long known walk from the door (no standstill behind): only the approach is adjusted.
	var walk_from := 0.0
	var dest := 600.0
	var prev := -1
	var prev_phase := -1.0
	var max_scale_dev := 0.0
	var last_loop_phase := 0.0
	var x := walk_from
	while x < dest:
		var remain := dest - x
		var plan := sp.plan_walk(sp.abs_phase(x, 1.0, H, 0.0), H, INF_D, remain, false, true, dest - walk_from - le)
		if remain <= le:
			check_eq(plan.y, SpritePeople.MODE_STOP, "stop take within its distance (%.1f px left)" % remain)
			check(plan.x >= 14 and plan.x < 19, "a stop cell")
			check(plan.x >= prev, "stop cells never step backwards")
			prev = plan.x
		else:
			check(plan.y == SpritePeople.MODE_LOOP or plan.y == SpritePeople.MODE_ADJUSTED, "loop before the take")
			last_loop_phase = _loop_phase_of(sp, plan.x)
		x += 0.25
	# At the threshold the loop has reached the stop's entry phase (0.625 -> cell 5).
	var before := sp.plan_walk(sp.abs_phase(dest - le - 0.3, 1.0, H, 0.0), H, INF_D, le + 0.3, false, true, dest - walk_from - le)
	# 0.625 is the boundary of cells 4 and 5: just before it the loop shows cell 4, never further off.
	check(before.x == 4 or before.x == 5, "the loop arrives at the stop take's entry phase (got %d)" % before.x)
	check_near(fposmod(0.625 - 0.3 / st * 1.0, 1.0), _loop_phase_of(sp, before.x), 0.5 / 8.0 + 0.01, "within the cell before the take")
	check_eq(sp.plan_walk(0.0, H, INF_D, 0.0, false, true, dest - le).x, 18, "at the destination: the stop's last frame")
	check(st > 0.0, "stride known")


func test_the_stride_adjustment_is_small_and_has_no_jump_where_it_begins() -> void:
	var sp := _sheet()
	var le := 1.5 * _k()
	var st := sp.stride_px(H)
	for id_phase: float in [0.0, 0.17, 0.43, 0.5, 0.71, 0.93]:
		var dest := 700.0
		var info := sp.walk_fit(sp.abs_phase(100.0, 1.0, H, id_phase), H, INF_D, dest - 100.0, false, true, INF)
		check(info["ok"], "a long approach can always line up (phase %s)" % id_phase)
		check(absf(float(info["warp"])) <= SpritePeople.WARP_CAP + 1e-6, "stride change within the cap (%s)" % info["warp"])
		var a := float(info["region_px"])
		check(a <= SpritePeople.APPROACH_STRIDES * st + 1e-3, "approach at most %d strides" % SpritePeople.APPROACH_STRIDES)
		# Continuity where the adjustment begins: the cell just outside equals the plain loop.
		var r0 := le + a
		var x_out := dest - r0 - 0.01
		var out_plan := sp.plan_walk(sp.abs_phase(x_out, 1.0, H, id_phase), H, INF_D, dest - x_out, false, true, INF)
		check_eq(out_plan.x, sp.loop_cell(sp.abs_phase(x_out, 1.0, H, id_phase)), "outside the approach: plain loop")
		var x_in := dest - r0 + 0.01
		var in_plan := sp.plan_walk(sp.abs_phase(x_in, 1.0, H, id_phase), H, INF_D, dest - x_in, false, true, INF)
		check(posmod(in_plan.x - out_plan.x, 8) <= 1, "entering the approach moves at most one cell")


func test_a_short_approach_that_cannot_line_up_falls_back_to_todays_walk() -> void:
	var sp := _sheet()
	var le := 1.5 * _k()
	var st := sp.stride_px(H)
	# Need almost half a cycle of correction over a tiny approach: not allowed.
	var dest := 300.0
	var x := dest - le - 2.0
	var want := 0.625
	# Choose an id phase so the plain loop arrives half a cycle away from the entry phase.
	var base := sp.abs_phase(x, 1.0, H, 0.0) + 2.0 / st
	var id_phase := fposmod(want + 0.5 - base, 1.0)
	var plan := sp.plan_walk(sp.abs_phase(x, 1.0, H, id_phase), H, INF_D, dest - x, false, true, 2.0)
	check_eq(plan.y, SpritePeople.MODE_LOOP, "cannot line up in 2 px: today's loop")
	check_eq(plan.x, sp.loop_cell(sp.abs_phase(x, 1.0, H, id_phase)), "exactly the plain loop cell")
	var at := sp.plan_walk(sp.abs_phase(dest - 1.0, 1.0, H, id_phase), H, INF_D, 1.0, false, true, 2.0)
	check_eq(at.y, SpritePeople.MODE_LOOP, "and no stop take on the way in")


func test_a_known_walk_from_standing_to_standing_uses_both_takes() -> void:
	var sp := _sheet()
	var ls := 2.0 * _k()
	var le := 1.5 * _k()
	var w := 260.0
	var modes := {}
	var prev_phase := -1.0
	var s := 0.0
	while s <= w:
		var plan := sp.plan_walk(sp.abs_phase(50.0 + s, 1.0, H, 0.2), H, s, w - s, true, true)
		modes[plan.y] = true
		if s < ls:
			check_eq(plan.y, SpritePeople.MODE_START, "start first")
		elif w - s <= le:
			check_eq(plan.y, SpritePeople.MODE_STOP, "stop last")
		s += 0.5
	check(modes.has(SpritePeople.MODE_ADJUSTED) or modes.has(SpritePeople.MODE_LOOP), "loop in between")
	var fit := sp.walk_fit(sp.abs_phase(50.0, 1.0, H, 0.2), H, 0.0, w, true, true, INF)
	check(fit["ok"] and fit["start"] and fit["stop"], "both takes fit a 260 px walk")
	check(absf(float(fit["warp"])) <= SpritePeople.WARP_CAP + 1e-6, "within the cap")


func test_walks_too_short_for_the_takes_keep_todays_walk() -> void:
	var sp := _sheet()
	var ls := 2.0 * _k()
	var le := 1.5 * _k()
	# Shorter than the stop alone: nothing fits, the walk is today's loop.
	var w := le * 0.8
	var plan := sp.plan_walk(sp.abs_phase(10.0, 1.0, H, 0.4), H, 5.0, w - 5.0, true, true)
	check_eq(plan.y, SpritePeople.MODE_LOOP, "a shuffle keeps today's loop")
	check_eq(plan.x, sp.loop_cell(sp.abs_phase(10.0, 1.0, H, 0.4)), "exactly today's cell")
	var fit := sp.walk_fit(sp.abs_phase(10.0, 1.0, H, 0.4), H, 5.0, w - 5.0, true, true, INF)
	check(not fit["ok"], "reported as not fitting (counted in diagnostics)")


func test_a_start_into_an_ongoing_walk_rejoins_the_ordinary_step_by_the_end() -> void:
	var sp := _sheet()
	var ls := 2.0 * _k()
	var st := sp.stride_px(H)
	# Leaving a room: from standing to the door, then walking on (the corridor uses the plain loop).
	var w := 220.0
	var x0 := 40.0
	var fit := sp.walk_fit(sp.abs_phase(x0, 1.0, H, 0.6), H, 0.0, w, true, false, INF)
	check(fit["ok"] and fit["start"] and not fit["stop"], "start, then rejoin the walk")
	var end_plan := sp.plan_walk(sp.abs_phase(x0 + w - 0.01, 1.0, H, 0.6), H, w - 0.01, 0.01, true, false)
	check_eq(end_plan.x, sp.loop_cell(sp.abs_phase(x0 + w - 0.01, 1.0, H, 0.6)), "at the door the step matches the corridor's")
	# Unknown finish: a start would leave the step out of line for good, so it is not used.
	var unknown := sp.plan_walk(sp.abs_phase(x0 + 3.0, 1.0, H, 0.6), H, 3.0, INF_D, true, false)
	check_eq(unknown.y, SpritePeople.MODE_LOOP, "no start without a known finish")


func test_frames_depend_only_on_where_people_are_so_every_speed_matches() -> void:
	var sp := _sheet()
	# Pause, 1x, 3x and 10x only change how far people have got; the same place gives the same cell.
	for s: float in [0.0, 13.0, 60.0, 140.0, 250.0]:
		var a := sp.plan_walk(sp.abs_phase(20.0 + s, 1.0, H, 0.1), H, s, 260.0 - s, true, true)
		var b := sp.plan_walk(sp.abs_phase(20.0 + s, 1.0, H, 0.1), H, s, 260.0 - s, true, true)
		check_eq(a, b, "deterministic at %.0f px" % s)


func test_walking_left_uses_the_same_takes_mirrored() -> void:
	var sp := _sheet()
	var right := sp.plan_walk(sp.abs_phase(100.0, 1.0, H, 0.2), H, 10.0, 200.0, true, true)
	var left := sp.plan_walk(sp.abs_phase(-100.0, -1.0, H, 0.2), H, 10.0, 200.0, true, true)
	check_eq(right, left, "distances, not directions, choose the cell")
	check(sp.quad(Vector2(0, 0), -1.0, H, right.x, 1.0).flip, "drawn mirrored when facing left")


func test_the_settings_note_says_what_the_installed_set_does() -> void:
	var old := SpritePeople.load_from(B1Fixtures.write_atlas(8, 3))
	check_eq(old.style_note(), SpritePeople.PLACEHOLDER_NOTE, "old set: the placeholder note as before")
	var sp := _sheet()
	check(sp.style_note().contains("start and stop"), "with takes: says people start and stop with captured motion")
	check(sp.style_note().contains("held pose"), "and that standing is still one held pose")
	check(not sp.style_note().contains("placeholder pose until"), "no longer claims the walk-frame placeholder")


func test_the_about_credit_names_every_captured_subject_in_use() -> void:
	var old := SpritePeople.load_from(B1Fixtures.write_atlas(8, 3))
	check_eq(old.attribution(), SpritePeople.ATTRIBUTION, "old set: the walk's credit as before")
	var sp := _sheet()
	var a := sp.attribution()
	check(a.begins_with(SpritePeople.ATTRIBUTION), "keeps the walk's credit")
	check(a.contains("subject 69") and a.contains("subject 16"), "adds the start (69) and stop (16) subjects")
	check(a.contains("NSF EIA-0196217"), "keeps the NSF acknowledgement")


# --- TI1 refinement: the stop's settle, played by time after arrival (accepted 31 December 2026) ---

## Stop cells 0..4 at 1.5, 1.125, 0.75, 0.375, 0 m; cells 3 and 4 form the settle, over 0.3 m of walking time.
func _settled() -> SpritePeople:
	return SpritePeople.load_from(B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "", {"from": 3, "walk_m": [0.0, 0.3]}))


func test_a_set_with_a_settle_table_loads_it() -> void:
	var sp := _settled()
	check(sp.has_transitions(), "takes kept")
	check(sp.has_settle(), "settle loaded (%s)" % sp.settle_reason)
	var h := 47.0
	var k := h / sp.char_height_m
	check(is_equal_approx(sp.settle_px(h), 0.3 * k), "settle lasts 0.3 m of walking time, in px (%f)" % sp.settle_px(h))
	check(not _sheet().has_settle(), "a set without a settle has none")
	check_eq(_sheet().settle_cell(0.0, h), -1, "no settle: nothing to play after arrival")


func test_the_last_centimetres_hold_the_first_settle_cell() -> void:
	var h := 47.0
	var k := h / 1.75
	var dest := 600.0
	var le := 1.5 * k
	# A real approach from the door (phases consistent with the walk), as in the arrival test.
	for pair: Array in [[_settled(), true], [_sheet(), false]]:
		var sp: SpritePeople = pair[0]
		var settles: bool = pair[1]
		for r: float in [0.5, 0.37, 0.2, 0.05, 0.001]:
			var x := dest - r * k
			var c := sp.plan_walk(sp.abs_phase(x, 1.0, h, 0.0), h, INF, r * k, false, true, dest - le)
			check_eq(c.y, SpritePeople.MODE_STOP, "stop take %.3f m before the end" % r)
			var by_distance := sp.stop_first + SpritePeople._falling_index(sp.stop_remain, r)
			if settles and r < 0.375:
				check_eq(c.x, sp.stop_first + 3, "with a settle, remain %.3f m holds settle cell 3" % r)
			else:
				check_eq(c.x, by_distance, "by distance as before (remain %.3f m, settle %s)" % [r, settles])


func test_after_arriving_the_settle_plays_by_time_then_standing() -> void:
	var sp := _settled()
	var h := 47.0
	var k := h / sp.char_height_m
	check_eq(sp.settle_cell(0.0, h), sp.stop_first + 3, "just arrived: first settle cell")
	check_eq(sp.settle_cell(0.29 * k, h), sp.stop_first + 3, "still the first cell")
	check_eq(sp.settle_cell(0.3 * k, h), sp.stop_first + 4, "then the last cell")
	check_eq(sp.settle_cell(0.3 * k + 1.0, h), -1, "after the settle: standing")
	check_eq(sp.settle_cell(-1.0, h), -1, "not arrived yet: no settle")
	var last := -1
	for i in 40:
		var c: int = sp.settle_cell(float(i) * 0.01 * k, h)
		if c < 0:
			break
		check(c >= last, "settle never steps backwards")
		last = c


func test_an_invalid_settle_is_dropped_and_the_takes_kept() -> void:
	for bad: Variant in [{"from": 0, "walk_m": [0.0, 0.1, 0.2, 0.3, 0.4]}, {"from": 5, "walk_m": [0.0]}, {"from": 3, "walk_m": [0.0, 0.3, 0.2]},
			{"from": 3, "walk_m": [0.1, 0.3]}, {"from": 3, "walk_m": [0.0, 0.2, 0.3]}, {"from": 3}, "settle"]:
		var sp := SpritePeople.load_from(B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "", bad))
		check(sp != null and sp.has_transitions(), "takes kept with settle %s" % [bad])
		check(not sp.has_settle() and sp.settle_reason != "", "settle %s dropped with a reason" % [bad])
		check_eq(sp.settle_cell(0.0, 47.0), -1, "dropped settle plays nothing")
