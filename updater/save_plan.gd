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
		var bak := file + ".bak"
		var c: Dictionary = (cur as Dictionary).get(file, {})
		var s: Dictionary = (snap as Dictionary).get(file, {})
		var a: Dictionary = (aside as Dictionary).get(file, {})
		var cs: String = c.get("status", "missing") if (cur as Dictionary).has(file) else "missing"
		var s_ok: bool = s.get("status", "") == "openable"
		var a_ok: bool = a.get("status", "") == "openable"
		var row := {"file": file, "slot": n, "action": "", "default": "", "options": [], "text": ""}
		var slot_action := "" # what happens to the slot's .bak: "aside", "restore_snapshot", "restore_aside", ""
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
						slot_action = "swap"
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
					slot_action = "restore_snapshot"
					row.merge({"action": "restore", "text": "restore %s (%s); newer %s kept aside" % [s.get("day_time", "?"), label, c.get("day_time", "?") if c.has("day_time") else "tower"]}, true)
				else:
					slot_action = "aside"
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
					slot_action = "restore_snapshot"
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
						slot_action = "restore_snapshot"
						row.merge({"action": "restore", "text": "restore %s (%s) into slot %d" % [s.get("day_time", "?"), label, n]}, true)
				elif a_ok:
					var pick4: String = choice if choice != null else "leave_empty"
					if not pick4 in ["leave_empty", "restore_aside"]:
						return _bad("bad_choice", "Slot %d cannot take '%s'." % [n, str(choice)])
					row.merge({"action": "ask", "default": "leave_empty", "options": ["leave_empty", "restore_aside"],
							"text": "slot %d is empty; %s kept aside can be brought back" % [n, a.get("day_time", "?")]}, true)
					if pick4 == "restore_aside":
						restores.append([file, "aside", file])
						slot_action = "restore_aside"
						row.merge({"action": "restore_aside", "text": "bring back %s into slot %d (it stays kept aside too)" % [a.get("day_time", "?"), n]}, true)
				else:
					if choice != null:
						return _bad("bad_choice", "Slot %d has nothing to choose." % n)
					row.merge({"action": "none", "text": "slot %d is empty" % n}, true)
		# `choice`: what Shano picked ("" = the default); `action` and `text` describe what will happen.
		row["choice"] = str(choice) if choice != null else ""
		if row.action != "none" or (cur as Dictionary).has(file):
			rows.append(row)
		# The slot's .bak follows the slot.
		var has_bak := (cur as Dictionary).has(bak)
		var bak_action := "keep"
		if slot_action in ["aside", "restore_snapshot", "swap"] and has_bak:
			asides.append(bak)
			bak_action = "set_aside"
		if slot_action == "restore_snapshot" and (snap as Dictionary).has(bak):
			restores.append([bak, "snapshot", bak])
			bak_action = "restore"
		elif slot_action in ["swap", "restore_aside"] and (aside as Dictionary).has(bak):
			restores.append([bak, "aside", bak])
			bak_action = "restore"
		if has_bak or bak_action == "restore":
			rows.append({"file": bak, "slot": n, "action": bak_action, "default": "", "options": [], "text": ".bak follows slot %d" % n})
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
