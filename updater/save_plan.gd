## The save plan for a switch between versions (SAFE-UPDATES-DESIGN §6.5; SU2b-3, T9).
##
## Pure decisions, no disk access: the inputs are the classifications (SaveClassifier) of
## - the current files C;
## - the snapshot S taken just before the version being left first ran;
## - on a re-update, the set-aside copies from the earlier rollback.
## Executing a plan is SaveRestore's job.
##
## Request: {current, snapshot, aside: {relative path: classification}, direction: "older"|"newer",
## snapshot_label, target}. Only the slot file's classification is used; other files need only be
## present (`{}`).
##
## Per slot N, by C's status:
## | C | Plan (default) | Other choices |
## |---|---|---|
## | openable | keep | - |
## | openable, and an openable set-aside copy (re-update, both timelines) | choose: keep | swap (C set aside again, the other restored); to_slot:M for a free slot M |
## | unsupported, S openable | restore: C and .bak set aside; S's slot and .bak restored | - |
## | unsupported, no openable S | set_aside: C and .bak set aside; the slot is empty | - |
## | damaged, unreadable or empty | leave: untouched in place and reported | restore_from_backup if S is openable |
## | missing, S openable | ask: leave_empty | restore |
## | missing, openable set-aside copy (re-update) | ask: leave_empty | restore_aside |
##
## Also:
## - a `.bak` never crosses timelines: a slot that receives a tower sets aside the `.bak` it has
##   and gets that tower's own `.bak` (same source, same source slot) or none; a slot whose tower
##   is set aside sends its `.bak` with it; otherwise the `.bak` stays, an orphan reported as such;
## - `.tmp` is always set aside;
## - `.v7-K`, `pre-F-K` and unknown files are never moved;
## - settings are restored from S on a switch to an older version, with the current settings set
##   aside; they are kept going forward.
## Every move is a set-aside: nothing is deleted or overwritten. The operations come out with every
## set-aside first, then every restore, so each restore's destination is free.
## Created By Shane BlackbuRn
class_name SavePlan
extends RefCounted

const STATUSES := ["openable", "damaged", "unreadable", "empty", "unsupported"]


static func _bad(code: String, why: String) -> UpdaterResult:
	return UpdaterResult.failure(code, why)


static func _slot_of(rel: String) -> int:
	var m := RegEx.create_from_string("^saves/slot_([0-9]{1,3})\\.").search(rel)
	return int(m.get_string(1)) if m != null else -1


static func _valid_set(files: Variant) -> bool:
	if typeof(files) != TYPE_DICTIONARY:
		return false
	for rel: Variant in files:
		if typeof(rel) != TYPE_STRING or typeof(files[rel]) != TYPE_DICTIONARY:
			return false
		if rel != "settings.cfg" and not (RegEx.create_from_string("^saves/[^/]{1,200}$").search(rel) != null and not (rel as String).contains("..")):
			return false
		var st: Variant = (files[rel] as Dictionary).get("status", null)
		if st != null and not st in STATUSES:
			return false
	return true


static func build(request: Dictionary, choices: Dictionary = {}) -> UpdaterResult:
	var cur: Variant = request.get("current")
	var snap: Variant = request.get("snapshot")
	var aside: Variant = request.get("aside", {})
	var direction: Variant = request.get("direction")
	if not direction in ["older", "newer"] or not _valid_set(cur) or not _valid_set(snap) or not _valid_set(aside):
		return _bad("bad_request", "The plan request is malformed; nothing was planned.")
	var label: String = str(request.get("snapshot_label", "the backup"))
	var target: String = str(request.get("target", "the target version"))
	var rows: Array = []
	var asides: Array = []
	var restores: Array = []
	var slots := {}
	for d: Dictionary in [cur, snap, aside]:
		for rel: String in d:
			if _slot_of(rel) > 0:
				slots[_slot_of(rel)] = true
	for n: Variant in choices:
		if typeof(n) != TYPE_INT or not slots.has(n):
			return _bad("bad_choice", "A choice names slot %s, which this plan does not have." % str(n))
	var slot_list := slots.keys()
	slot_list.sort()
	var free := func(m: int) -> bool:
		return not (cur as Dictionary).has("saves/slot_%d.rbsbsave" % m)
	var taken_free := {}
	for n: int in slot_list:
		var file := "saves/slot_%d.rbsbsave" % n
		var c: Dictionary = (cur as Dictionary).get(file, {})
		var s: Dictionary = (snap as Dictionary).get(file, {})
		var a: Dictionary = (aside as Dictionary).get(file, {})
		var cs: String = c.get("status", "missing") if (cur as Dictionary).has(file) else "missing"
		var s_ok: bool = s.get("status", "") == "openable"
		var a_ok: bool = a.get("status", "") == "openable"
		var row := {"file": file, "slot": n, "action": "", "default": "", "options": [], "text": ""}
		var choice: Variant = choices.get(n, null)
		match cs:
			"openable":
				if a_ok:
					var opts: Array = ["keep", "swap"]
					for m: int in [1, 2, 3]:
						if m != n and free.call(m) and not taken_free.has(m):
							opts.append("to_slot:%d" % m)
					row.merge({"action": "choose", "default": "keep", "options": opts,
							"text": "two towers for slot %d: %s here now, %s kept aside; choose which opens (nothing is overwritten)" % [n, c.get("day_time", "?"), a.get("day_time", "?")]}, true)
					var pick: String = choice if choice != null else "keep"
					if not pick in opts:
						return _bad("bad_choice", "Slot %d cannot take '%s'." % [n, str(choice)])
					if pick == "swap":
						asides.append(file)
						restores.append([file, "aside", file])
						row.merge({"action": "swap", "text": "slot %d: %s opens; %s kept aside" % [n, a.get("day_time", "?"), c.get("day_time", "?")]}, true)
					elif pick.begins_with("to_slot:"):
						var m := int(pick.trim_prefix("to_slot:"))
						taken_free[m] = true
						restores.append(["saves/slot_%d.rbsbsave" % m, "aside", file])
						row.merge({"action": pick, "text": "slot %d keeps %s; %s goes into the free slot %d" % [n, c.get("day_time", "?"), a.get("day_time", "?"), m]}, true)
				else:
					if choice != null:
						return _bad("bad_choice", "Slot %d has nothing to choose." % n)
					row.merge({"action": "keep", "text": "keep %s (opens in %s)" % [c.get("day_time", "?"), target]}, true)
			"unsupported":
				if choice != null:
					return _bad("bad_choice", "Slot %d has nothing to choose." % n)
				asides.append(file)
				if s_ok:
					restores.append([file, "snapshot", file])
					row.merge({"action": "restore", "text": "restore %s (%s); newer %s kept aside" % [s.get("day_time", "?"), label, c.get("day_time", "?") if c.has("day_time") else "tower"]}, true)
				else:
					row.merge({"action": "set_aside", "text": "tower made in a newer version kept aside; it opens again after updating"}, true)
			"damaged", "unreadable", "empty":
				var opts2: Array = ["leave", "restore_from_backup"] if s_ok else ["leave"]
				var pick2: String = choice if choice != null else "leave"
				if not pick2 in opts2:
					return _bad("bad_choice", "Slot %d cannot take '%s'." % [n, str(choice)])
				row.merge({"action": "leave", "default": "leave", "options": opts2,
						"text": "slot %d is %s (%s); left untouched%s" % [n, cs, c.get("reason", "no reason given"), "; %s from %s can be restored" % [s.get("day_time", "?"), label] if s_ok else ""]}, true)
				if pick2 == "restore_from_backup":
					asides.append(file)
					restores.append([file, "snapshot", file])
					row.merge({"action": "restore", "text": "restore %s (%s); the %s file is kept aside" % [s.get("day_time", "?"), label, cs]}, true)
			"missing":
				if s_ok:
					var pick3: String = choice if choice != null else "leave_empty"
					if not pick3 in ["leave_empty", "restore"]:
						return _bad("bad_choice", "Slot %d cannot take '%s'." % [n, str(choice)])
					row.merge({"action": "ask", "default": "leave_empty", "options": ["leave_empty", "restore"],
							"text": "slot %d was deleted in the newer version; %s (%s) can be restored, or the slot left empty" % [n, s.get("day_time", "?"), label]}, true)
					if pick3 == "restore":
						restores.append([file, "snapshot", file])
						row.merge({"action": "restore", "text": "restore %s (%s) into slot %d" % [s.get("day_time", "?"), label, n]}, true)
				elif a_ok:
					var pick4: String = choice if choice != null else "leave_empty"
					if not pick4 in ["leave_empty", "restore_aside"]:
						return _bad("bad_choice", "Slot %d cannot take '%s'." % [n, str(choice)])
					row.merge({"action": "ask", "default": "leave_empty", "options": ["leave_empty", "restore_aside"],
							"text": "slot %d is empty; %s kept aside can be brought back" % [n, a.get("day_time", "?")]}, true)
					if pick4 == "restore_aside":
						restores.append([file, "aside", file])
						row.merge({"action": "restore_aside", "text": "bring back %s into slot %d (it stays kept aside too)" % [a.get("day_time", "?"), n]}, true)
				else:
					if choice != null:
						return _bad("bad_choice", "Slot %d has nothing to choose." % n)
					row.merge({"action": "none", "text": "slot %d is empty" % n}, true)
		# `choice`: what Shano picked ("" = the default); `action` and `text` describe what will happen.
		row["choice"] = str(choice) if choice != null else ""
		if row.action != "none" or (cur as Dictionary).has(file):
			rows.append(row)
	# Backups (.bak) never cross timelines (James 8080338494 #2). Decided after every slot, because
	# a tower moved to a free slot fills another slot:
	# - a slot that receives a tower first sets aside whatever .bak it has (it belongs to the tower
	#   that left, or to none), then gets the incoming tower's own .bak from the same source and
	#   source slot, if that tower has one;
	# - a slot whose tower is only set aside sends its .bak with it;
	# - otherwise the .bak stays (an orphan .bak with no tower is reported as such).
	var fills := {} # destination slot -> [source ("snapshot"/"aside"), source slot]
	for r: Array in restores:
		if _slot_of(r[0]) > 0 and SaveSnapshot.category_of((r[0] as String).get_file()) == "slot":
			fills[_slot_of(r[0])] = [r[1], _slot_of(r[2])]
	var set_aside := {}
	for f: String in asides:
		if _slot_of(f) > 0 and SaveSnapshot.category_of(f.get_file()) == "slot":
			set_aside[_slot_of(f)] = true
	var bak_slots := fills.duplicate()
	for rel: String in (cur as Dictionary):
		if SaveSnapshot.category_of(rel.get_file()) == "bak":
			bak_slots[_slot_of(rel)] = true
	var bak_list := bak_slots.keys()
	bak_list.sort()
	for d: int in bak_list:
		var bak := "saves/slot_%d.rbsbsave.bak" % d
		var has_bak := (cur as Dictionary).has(bak)
		var brow := {"file": bak, "slot": d, "action": "keep", "default": "", "options": [], "choice": "", "text": ""}
		if fills.has(d) or set_aside.has(d):
			if has_bak:
				asides.append(bak)
				brow.action = "set_aside"
				brow.text = ".bak of slot %d kept aside with the tower it belongs to" % d if set_aside.has(d) \
						else ".bak in slot %d belongs to no tower placed there; not paired, kept aside" % d
			if fills.has(d):
				var from: String = fills[d][0]
				var src_bak := "saves/slot_%d.rbsbsave.bak" % int(fills[d][1])
				var src: Dictionary = snap if from == "snapshot" else aside
				if src.has(src_bak):
					restores.append([bak, from, src_bak])
					brow.action = "restore"
					brow.text = ".bak from the same tower (%s slot %d) comes with it%s" % [label if from == "snapshot" else "kept-aside", int(fills[d][1]),
							"; the old .bak is kept aside" if has_bak else ""]
				elif not has_bak:
					continue # nothing to show: no .bak before or after
		else:
			brow.text = ".bak stays with slot %d" % d if (cur as Dictionary).has("saves/slot_%d.rbsbsave" % d) \
					else ".bak with no tower in slot %d; left as it is" % d
		rows.append(brow)
	for rel: String in (cur as Dictionary):
		if rel == "settings.cfg" or _slot_of(rel) > 0 and (rel.ends_with(".rbsbsave") and SaveSnapshot.category_of(rel.get_file()) == "slot" or rel.ends_with(".bak")):
			continue
		var cat := SaveSnapshot.category_of(rel.get_file())
		if cat == "tmp":
			asides.append(rel)
			rows.append({"file": rel, "slot": _slot_of(rel), "action": "set_aside", "default": "", "options": [], "text": "unfinished save kept aside"})
		else:
			rows.append({"file": rel, "slot": _slot_of(rel), "action": "untouched", "default": "", "options": [], "text": "never moved"})
	var snap_settings := (snap as Dictionary).has("settings.cfg")
	if direction == "older" and snap_settings:
		if (cur as Dictionary).has("settings.cfg"):
			asides.append("settings.cfg")
		restores.append(["settings.cfg", "snapshot", "settings.cfg"])
		rows.append({"file": "settings.cfg", "slot": -1, "action": "restore", "default": "", "options": [], "text": "settings from %s; current settings kept aside" % label})
	elif (cur as Dictionary).has("settings.cfg"):
		rows.append({"file": "settings.cfg", "slot": -1, "action": "keep", "default": "", "options": [], "text": "current settings kept"})
	var dests := {}
	for r: Array in restores:
		if dests.has(r[0]):
			return _bad("bad_choice", "Two choices would both fill %s; nothing was planned." % r[0])
		dests[r[0]] = true
	var ops: Array = []
	for f: String in asides:
		ops.append({"file": f, "op": "aside"})
	for r: Array in restores:
		ops.append({"file": r[0], "from": r[1], "op": "restore", "source_file": r[2]})
	return UpdaterResult.success({"direction": direction, "ops": ops, "rows": rows})
