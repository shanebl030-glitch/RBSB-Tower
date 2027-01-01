## B1 test fixtures: a small synthetic sprite-people atlas set (the real atlases are private
## files outside the repository). Created By Shane BlackbuRn
class_name B1Fixtures
extends RefCounted


## Writes `frames` cells per tier (`sizes`, default 48/96/192 px) and people_atlas.json into a new folder under
## the test run folder; returns the folder. `subject` "founder" marks the founder's own set (FS1).
static func write_atlas(frames: int = 8, held: int = 3, sizes: Array = [48, 96, 192], subject: String = "") -> String:
	var dir := TestCase.run_dir().path_join("people_atlas_%d" % randi())
	DirAccess.make_dir_recursive_absolute(dir)
	var tiers := {}
	for px: int in sizes:
		var cw := int(px * 0.7)
		var ch := int(px * 1.1)
		var img := Image.create(cw * frames, ch, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		for k in frames:
			img.fill_rect(Rect2i(k * cw + cw / 3, ch - px - 2, cw / 3, px), Color(0.8, 0.2, 0.2, 1))
		img.save_png(dir.path_join("walk_%d.png" % px))
		tiers[str(px)] = {"file": "walk_%d.png" % px, "cell": [cw, ch], "sole_y": ch - 2, "char_px": px, "centre_x": cw / 2.0}
	var meta := {"frames": frames, "held_frame": held, "stride_m": 1.5, "char_height_m": 1.75, "tiers": tiers,
			"kind": "walk_profile_facing_right"}
	if subject != "":
		meta["subject"] = subject
	var f := FileAccess.open(dir.path_join("people_atlas.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(meta))
	f.close()
	return dir


## TI1: a format-2 set: one grid atlas per tier holding the walk loop (`frames` cells), then a start
## take (`start_cells`) and a stop take (`stop_cells`), `columns` cells per row, with the takes'
## distance tables and hand-off phases. `takes_override` replaces the "takes" entry (invalid tables).
static func write_transition_atlas(frames: int = 8, start_cells: int = 6, stop_cells: int = 5, columns: int = 8,
		takes_override: Variant = null, sizes: Array = [48, 96, 192], subject: String = "", settle: Variant = null,
		pivot: Variant = null, turn: Variant = null) -> String:
	var dir := TestCase.run_dir().path_join("people_atlas_ti1_%d" % randi())
	DirAccess.make_dir_recursive_absolute(dir)
	var cells := frames + start_cells + stop_cells
	# Optional TI2 pivot: {"walk_m": [...]} appended after the stop (its cells counted in), "first" optional.
	var pivot_n := 0
	if pivot is Dictionary and typeof((pivot as Dictionary).get("walk_m")) == TYPE_ARRAY:
		pivot_n = ((pivot as Dictionary)["walk_m"] as Array).size()
	cells += pivot_n
	# Optional TI3 turn: {"times_s": [...]} appended after the pivot (its cells counted in), "first" optional.
	var turn_n := 0
	if turn is Dictionary and typeof((turn as Dictionary).get("times_s")) == TYPE_ARRAY:
		turn_n = ((turn as Dictionary)["times_s"] as Array).size()
	cells += turn_n
	var rows := ceili(float(cells) / float(columns))
	var tiers := {}
	for px: int in sizes:
		var cw := int(px * 0.7)
		var ch := int(px * 1.1)
		var img := Image.create(cw * columns, ch * rows, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		for k in cells:
			img.fill_rect(Rect2i((k % columns) * cw + cw / 3, (k / columns) * ch + ch - px - 2, cw / 3, px), Color(0.2, 0.6, 0.8, 1))
		img.save_png(dir.path_join("walk_%d.png" % px))
		tiers[str(px)] = {"file": "walk_%d.png" % px, "cell": [cw, ch], "sole_y": ch - 2, "char_px": px, "centre_x": cw / 2.0}
	# Start: 0 .. 2.0 m (frames at even spacing); stop: 1.5 m .. 0 m.
	var start_d: Array = []
	for k in start_cells:
		start_d.append(2.0 * float(k) / float(start_cells - 1))
	var stop_r: Array = []
	for k in stop_cells:
		stop_r.append(1.5 * float(stop_cells - 1 - k) / float(stop_cells - 1))
	var takes: Variant = {
		"start": {"first": frames, "dist_m": start_d, "exit_phase": 0.25},
		"stop": {"first": frames + start_cells, "remain_m": stop_r, "entry_phase": 0.625},
		"stand_cell": frames,
	}
	# Optional TI1 settle: the stop's last cells played by time after arrival (walk_m: metres of
	# walking time from the first settle cell).
	if settle != null:
		(takes["stop"] as Dictionary)["settle"] = settle
	if pivot is Dictionary:
		var pv: Dictionary = (pivot as Dictionary).duplicate()
		if not pv.has("first"):
			pv["first"] = frames + start_cells + stop_cells
		takes["pivot"] = pv
	if turn is Dictionary:
		var tv: Dictionary = (turn as Dictionary).duplicate()
		if not tv.has("first"):
			tv["first"] = frames + start_cells + stop_cells + pivot_n
		takes["turn"] = tv
	if takes_override != null:
		takes = takes_override
	var meta := {"format": 2, "frames": frames, "held_frame": 3, "cells": cells, "columns": columns, "stride_m": 1.5,
			"char_height_m": 1.75, "tiers": tiers, "kind": "walk_profile_facing_right", "takes": takes}
	if subject != "":
		meta["subject"] = subject
	var f := FileAccess.open(dir.path_join("people_atlas.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(meta))
	f.close()
	return dir
