## SU2b-3 / T9: the save plan (SAFE-UPDATES-DESIGN §6.5). Pure decisions from the classifications of
## the current files (C), the snapshot (S) and, on a re-update, the set-aside copies; every row of
## the §6.5 table. Created By Shane BlackbuRn
extends TestCase

const S1 := "saves/slot_1.rbsbsave"
const S2 := "saves/slot_2.rbsbsave"
const S3 := "saves/slot_3.rbsbsave"


func _ok(day: String) -> Dictionary:
	return {"day_time": day, "format": 9, "status": "openable"}


func _plan(cur: Dictionary, snap: Dictionary, direction := "older", aside := {}, choices := {}) -> UpdaterResult:
	return SavePlan.build({"aside": aside, "current": cur, "direction": direction, "snapshot": snap,
			"snapshot_label": "before 0.2.0-beta2", "target": "0.2.0-beta1"}, choices)


func _row(plan: Dictionary, file: String) -> Dictionary:
	for r: Dictionary in plan.rows:
		if r.file == file:
			return r
	return {}


func _ops(plan: Dictionary) -> Array:
	return (plan.ops as Array).map(func(o: Dictionary) -> String:
		return "%s %s%s" % [o.op, o.file, (" <- %s:%s" % [o.from, o.source_file]) if o.op == "restore" else ""])


func test_openable_current_files_are_kept() -> void:
	var r := _plan({S1: _ok("Day 19 09:00"), S1 + ".bak": {}}, {S1: _ok("Day 12 14:05")})
	check(r.ok, r.error)
	check_eq(_row(r.value, S1).action, "keep", "C openable by the target: newer progress kept")
	check_eq(_row(r.value, S1 + ".bak").action, "keep", ".bak follows its slot")
	check_eq(_ops(r.value), [], "nothing to do")


func test_not_openable_current_with_an_openable_snapshot_is_restored_and_kept_aside() -> void:
	var cur := {S1: {"format": 10, "status": "unsupported"}, S1 + ".bak": {}}
	var r := _plan(cur, {S1: _ok("Day 12 14:05"), S1 + ".bak": {}})
	check(r.ok, r.error)
	var row := _row(r.value, S1)
	check_eq(row.action, "restore", "restored from S")
	check(row.text.contains("restore Day 12 14:05 (before 0.2.0-beta2)") and row.text.contains("kept aside"), row.text)
	check_eq(_ops(r.value), ["aside saves/slot_1.rbsbsave", "aside saves/slot_1.rbsbsave.bak",
			"restore saves/slot_1.rbsbsave <- snapshot:saves/slot_1.rbsbsave", "restore saves/slot_1.rbsbsave.bak <- snapshot:saves/slot_1.rbsbsave.bak"],
			"C and its .bak set aside first, then S's slot and .bak restored")


func test_a_slot_made_in_the_newer_version_is_kept_aside_and_left_empty() -> void:
	var r := _plan({S2: {"format": 10, "status": "unsupported"}}, {S1: _ok("Day 3 08:00")})
	check(r.ok, r.error)
	var row := _row(r.value, S2)
	check_eq(row.action, "set_aside", "no openable S")
	check(row.text.contains("kept aside") and row.text.contains("opens again after updating"), row.text)
	check_eq(_ops(r.value), ["aside saves/slot_2.rbsbsave"], "set aside; the slot is empty in the target")


func test_a_slot_deleted_in_the_newer_version_asks_and_defaults_to_empty() -> void:
	var snap := {S3: _ok("Day 7 10:00")}
	var r := _plan({}, snap)
	check(r.ok, r.error)
	var row := _row(r.value, S3)
	check_eq(row.action, "ask", "asked")
	check_eq(row.default, "leave_empty", "default: leave empty")
	check_eq(row.options, ["leave_empty", "restore"], "options")
	check_eq(_ops(r.value), [], "the default changes nothing (S stays in the snapshot)")
	var chosen := _plan({}, snap, "older", {}, {3: "restore"})
	check(chosen.ok, chosen.error)
	check_eq(_ops(chosen.value), ["restore saves/slot_3.rbsbsave <- snapshot:saves/slot_3.rbsbsave"], "restored when chosen")


func test_a_corrupt_current_slot_is_left_in_place_and_restore_is_only_by_choice() -> void:
	for st: String in ["damaged", "unreadable", "empty"]:
		var cur := {S1: {"reason": "x", "status": st}}
		var r := _plan(cur, {S1: _ok("Day 12 14:05")})
		check(r.ok, r.error)
		var row := _row(r.value, S1)
		check_eq(row.action, "leave", "%s: left untouched and reported" % st)
		check_eq(row.options, ["leave", "restore_from_backup"], "%s: restore offered" % st)
		check_eq(_ops(r.value), [], "%s: nothing moved by default" % st)
		var c := _plan(cur, {S1: _ok("Day 12 14:05")}, "older", {}, {1: "restore_from_backup"})
		check_eq(_ops(c.value), ["aside saves/slot_1.rbsbsave", "restore saves/slot_1.rbsbsave <- snapshot:saves/slot_1.rbsbsave"], "%s: by choice" % st)
	var none := _plan({S1: {"status": "damaged"}}, {})
	check_eq(_row(none.value, S1).options, ["leave"], "no backup to offer without an openable S")


func test_tmp_is_set_aside_and_numbered_copies_and_unknown_files_are_never_moved() -> void:
	var cur := {S1: _ok("Day 2 07:00"), S1 + ".tmp": {}, "saves/slot_1.v7-1.rbsbsave": {}, "saves/slot_1.pre-9-2.rbsbsave": {},
			"saves/notes.txt": {}}
	var r := _plan(cur, {})
	check(r.ok, r.error)
	check_eq(_row(r.value, S1 + ".tmp").action, "set_aside", ".tmp always set aside")
	for f: String in ["saves/slot_1.v7-1.rbsbsave", "saves/slot_1.pre-9-2.rbsbsave", "saves/notes.txt"]:
		check_eq(_row(r.value, f).action, "untouched", "%s never moved" % f)
	check_eq(_ops(r.value), ["aside saves/slot_1.rbsbsave.tmp"], "only the .tmp moves")


func test_settings_go_back_to_the_snapshot_only_when_switching_to_an_older_version() -> void:
	var cur := {"settings.cfg": {}}
	var snap := {"settings.cfg": {}}
	var older := _plan(cur, snap, "older")
	check_eq(_row(older.value, "settings.cfg").action, "restore", "older: restored from S")
	check_eq(_ops(older.value), ["aside settings.cfg", "restore settings.cfg <- snapshot:settings.cfg"], "current settings kept aside")
	var newer := _plan(cur, snap, "newer")
	check_eq(_row(newer.value, "settings.cfg").action, "keep", "newer: current settings kept")
	check_eq(_ops(newer.value), [], "nothing moved")
	check_eq(_ops(_plan({}, snap, "older").value), ["restore settings.cfg <- snapshot:settings.cfg"], "no current settings: restored")


func test_re_updating_with_progress_on_both_timelines_never_overwrites_silently() -> void:
	var cur := {S1: _ok("Day 15 11:00"), S2: _ok("Day 4 06:00")}
	var aside := {S1: _ok("Day 19 09:00")}
	var r := _plan(cur, {}, "newer", aside)
	check(r.ok, r.error)
	var row := _row(r.value, S1)
	check_eq(row.action, "choose", "Shano chooses which tower opens")
	check_eq(row.default, "keep", "default keeps the current tower")
	check_eq(row.options, ["keep", "swap", "to_slot:3"], "keep, swap, or bring the newer one into the free slot 3")
	check(row.text.contains("Day 19 09:00") and row.text.contains("Day 15 11:00"), row.text)
	check_eq(_ops(r.value), [], "the default moves nothing")
	var swap := _plan(cur, {}, "newer", aside, {1: "swap"})
	check_eq(_ops(swap.value), ["aside saves/slot_1.rbsbsave", "restore saves/slot_1.rbsbsave <- aside:saves/slot_1.rbsbsave"],
			"swap: the current tower is set aside again before the other comes back")
	var free := _plan(cur, {}, "newer", aside, {1: "to_slot:3"})
	check_eq(_ops(free.value), ["restore saves/slot_3.rbsbsave <- aside:saves/slot_1.rbsbsave"], "into the free slot; both kept")
	check(not _plan(cur, {}, "newer", aside, {1: "to_slot:2"}).ok, "an occupied slot is refused")


func test_invalid_choices_and_requests_are_refused() -> void:
	var cur := {S1: _ok("Day 2 07:00")}
	for bad: Dictionary in [{1: "restore"}, {1: "nonsense"}, {7: "keep"}, {"1": "keep"}]:
		var r := _plan(cur, {}, "older", {}, bad)
		check(not r.ok and r.code == "bad_choice", "refused: %s (%s)" % [bad, r.code])
	check_eq(_plan(cur, {}, "sideways").code, "bad_request", "unknown direction")
	check_eq(_plan({"../x": {}}, {}).code, "bad_request", "a path outside the protected set")
	check_eq(_plan({S1: {"status": "weird"}}, {}).code, "bad_request", "an unknown classification")


func test_two_choices_cannot_fill_the_same_slot() -> void:
	var cur := {S1: _ok("Day 15 11:00")}
	var snap := {S3: _ok("Day 7 10:00")}
	var aside := {S1: _ok("Day 19 09:00")}
	var r := _plan(cur, snap, "newer", aside, {1: "to_slot:3", 3: "restore"})
	check(not r.ok and r.code == "bad_choice", "two towers into slot 3 is refused: %s" % r.code)
	check(_plan(cur, snap, "newer", aside, {1: "to_slot:2", 3: "restore"}).ok, "different slots are fine")


func test_an_empty_slot_with_a_tower_kept_aside_offers_it_back() -> void:
	var aside := {S2: _ok("Day 19 09:00"), S2 + ".bak": {}}
	var r := _plan({S1: _ok("Day 15 11:00")}, {}, "newer", aside)
	check(r.ok, r.error)
	var row := _row(r.value, S2)
	check_eq(row.action, "ask", "asked")
	check_eq(row.options, ["leave_empty", "restore_aside"], "bring it back or leave the slot empty")
	check_eq(_ops(r.value), [], "default changes nothing")
	var c := _plan({S1: _ok("Day 15 11:00")}, {}, "newer", aside, {2: "restore_aside"})
	check_eq(_ops(c.value), ["restore saves/slot_2.rbsbsave <- aside:saves/slot_2.rbsbsave", "restore saves/slot_2.rbsbsave.bak <- aside:saves/slot_2.rbsbsave.bak"],
			"brought back with its .bak")


## The rows are what Shano consents to, so a choice must show as what will happen.
func test_rows_describe_the_chosen_action_not_the_default() -> void:
	var c := _plan({S1: {"reason": "checksum", "status": "damaged"}}, {S1: _ok("Day 30 18:20")}, "older", {}, {1: "restore_from_backup"})
	var row := _row(c.value, S1)
	check_eq(row.action, "restore", "chosen restore shows as restore")
	check(row.text.contains("restore Day 30 18:20") and row.text.contains("kept aside") and not row.text.contains("left untouched"), row.text)
	var a := _plan({}, {S3: _ok("Day 7 10:00")}, "older", {}, {3: "restore"})
	check_eq(_row(a.value, S3).action, "restore", "a deleted slot restored by choice")
	var cur := {S1: _ok("Day 15 11:00")}
	var aside := {S1: _ok("Day 19 09:00")}
	var sw := _row(_plan(cur, {}, "newer", aside, {1: "swap"}).value, S1)
	check_eq(sw.action, "swap", "swap shown")
	check(sw.text.contains("Day 19 09:00 opens") and sw.text.contains("Day 15 11:00 kept aside"), sw.text)
	var mv := _row(_plan(cur, {}, "newer", aside, {1: "to_slot:3"}).value, S1)
	check_eq(mv.action, "to_slot:3", "moving to a free slot shown")
	check(mv.text.contains("slot 3"), mv.text)
	var back := _row(_plan(cur, {}, "newer", {S2: _ok("Day 19 09:00")}, {2: "restore_aside"}).value, S2)
	check_eq(back.action, "restore_aside", "bringing a tower back shown")
	for r: Dictionary in [row, sw, mv, back]:
		check(r.has("choice"), "the row records the choice")


# --- James 8080338494 #2: a tower and its .bak always come from the same timeline ---

func test_bringing_a_tower_back_into_a_slot_with_an_orphan_bak() -> void:
	var cur := {S1: _ok("Day 15 11:00"), S2 + ".bak": {}}
	var with_bak := _plan(cur, {}, "newer", {S2: _ok("Day 19 09:00"), S2 + ".bak": {}}, {2: "restore_aside"})
	check(with_bak.ok, with_bak.error)
	check_eq(_ops(with_bak.value), ["aside saves/slot_2.rbsbsave.bak", "restore saves/slot_2.rbsbsave <- aside:saves/slot_2.rbsbsave",
			"restore saves/slot_2.rbsbsave.bak <- aside:saves/slot_2.rbsbsave.bak"], "the orphan .bak is set aside; the tower's own .bak comes with it")
	check(_row(with_bak.value, S2 + ".bak").text.contains("aside"), _row(with_bak.value, S2 + ".bak").text)
	var no_bak := _plan(cur, {}, "newer", {S2: _ok("Day 19 09:00")}, {2: "restore_aside"})
	check_eq(_ops(no_bak.value), ["aside saves/slot_2.rbsbsave.bak", "restore saves/slot_2.rbsbsave <- aside:saves/slot_2.rbsbsave"],
			"without an incoming .bak the orphan is still set aside, never paired with the wrong tower")
	var row := _row(no_bak.value, S2 + ".bak")
	check_eq(row.action, "set_aside", "shown as set aside")
	check(row.text.contains("not paired"), "says why: %s" % row.text)


func test_restoring_a_deleted_slot_from_the_snapshot_with_an_orphan_bak() -> void:
	var r := _plan({S3 + ".bak": {}}, {S3: _ok("Day 7 10:00")}, "older", {}, {3: "restore"})
	check(r.ok, r.error)
	check_eq(_ops(r.value), ["aside saves/slot_3.rbsbsave.bak", "restore saves/slot_3.rbsbsave <- snapshot:saves/slot_3.rbsbsave"],
			"the orphan .bak goes aside; S has no .bak to bring")


func test_moving_a_tower_to_a_free_slot_brings_its_own_bak() -> void:
	var cur := {S1: _ok("Day 15 11:00"), S1 + ".bak": {}, S3 + ".bak": {}}
	var aside := {S1: _ok("Day 19 09:00"), S1 + ".bak": {}}
	var r := _plan(cur, {}, "newer", aside, {1: "to_slot:3"})
	check(r.ok, r.error)
	check_eq(_ops(r.value), ["aside saves/slot_3.rbsbsave.bak", "restore saves/slot_3.rbsbsave <- aside:saves/slot_1.rbsbsave",
			"restore saves/slot_3.rbsbsave.bak <- aside:saves/slot_1.rbsbsave.bak"],
			"slot 3's orphan .bak set aside; the moved tower's .bak becomes slot 3's; slot 1 and its .bak untouched")
	check_eq(_row(r.value, S1 + ".bak").action, "keep", "slot 1's own .bak stays with slot 1")
	var r2 := _plan({S1: _ok("Day 15 11:00")}, {}, "newer", {S1: _ok("Day 19 09:00")}, {1: "to_slot:3"})
	check_eq(_ops(r2.value), ["restore saves/slot_3.rbsbsave <- aside:saves/slot_1.rbsbsave"], "no .bak anywhere: none invented")


func test_an_orphan_bak_with_nothing_placed_stays_and_is_reported() -> void:
	var r := _plan({S1: _ok("Day 15 11:00"), S2 + ".bak": {}}, {}, "older")
	check(r.ok, r.error)
	check_eq(_ops(r.value), [], "nothing moves")
	var row := _row(r.value, S2 + ".bak")
	check_eq(row.action, "keep", "kept")
	check(row.text.contains("no tower"), "reported as an orphan: %s" % row.text)
