## Writes a SYNTHETIC named tower for the package lifecycle test (tools/tests/test_deb_lifecycle.sh):
## a small tower built through the real TowerState API with shipped rules, fully occupied, with one
## apartment resident named "Ross" and two office workers named "Sam" and "Michele", saved to
## slot 1 of --dir through the real SaveStore. Never anyone's real save.
## Usage: godot --headless --path . --script res://tools/make_named_save.gd -- --dir=/abs/folder
## Created By Shane BlackbuRn
extends SceneTree

const NAMES := {"Ross": Person.Kind.RESIDENT, "Sam": Person.Kind.WORKER, "Michele": Person.Kind.WORKER}


func _init() -> void:
	var dir := ""
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	quit(_make(dir))


func _make(dir: String) -> int:
	if dir.is_empty() or not dir.is_absolute_path():
		printerr("make_named_save: --dir=<absolute folder> is required")
		return 1
	var rules := GameRules.load_default()
	var state := TowerState.new(rules)
	var plan: Array = [["lobby", 0, 0], ["lobby", 6, 0], ["lobby", 12, 0], ["lobby", 18, 0]]
	for f in range(1, 4):
		for b in [0, 8, 16]:
			plan.append(["office", b, f])
	plan.append(["apartment", 0, 4])
	plan.append(["apartment", 12, 4])
	for p: Array in plan:
		if not state.build(p[0], p[1], p[2]).is_ok():
			printerr("make_named_save: could not build %s at %d/%d" % p)
			return 1
	if not state.build("lift", 9, 0, 5).is_ok():
		printerr("make_named_save: could not build the lift")
		return 1
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var ids: Array = sim.people.keys()
	ids.sort()
	var used := {}
	for n: String in NAMES:
		for pid: int in ids:
			if not used.has(pid) and sim.people[pid].kind == NAMES[n] and sim.can_rename(sim.people[pid]):
				var err := sim.set_person_name(pid, n)
				if err != "":
					printerr("make_named_save: naming %s failed: %s" % [n, err])
					return 1
				used[pid] = n
				break
	if used.size() != NAMES.size():
		printerr("make_named_save: found only %d people to name" % used.size())
		return 1
	DirAccess.make_dir_recursive_absolute(dir)
	var store := SaveStore.new(rules, dir)
	var w := store.save_slot(1, state, sim)
	if not w.ok:
		printerr("make_named_save: save failed: %s" % w.error)
		return 1
	for pid: int in used:
		print("make_named_save: person %d is %s" % [pid, used[pid]])
	print("make_named_save: wrote %s" % store.slot_path(1))
	return 0
