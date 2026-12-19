## Cross-process persistence check (see tools/persist_check.sh).
##
## Phase "write": builds a fixed tower through the real TowerState API (builds and a demolition),
## saves it twice to slot 1 of the given folder (so a backup also exists) and writes the canonical
## state to expected.json. Phase "verify" runs in a NEW process, loads slot 1 and its backup from
## disk and compares them with expected.json. This proves a save survives a real process exit.
extends SceneTree


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var phase := ""
	var dir := ""
	for a in args:
		if a.begins_with("--phase="):
			phase = a.trim_prefix("--phase=")
		elif a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	var code := 1
	if dir.is_empty() or not dir.is_absolute_path():
		printerr("persist_check: --dir=<absolute folder> is required")
	elif phase == "write":
		code = _write(dir)
	elif phase == "verify":
		code = _verify(dir)
	else:
		printerr("persist_check: --phase must be write or verify")
	quit(code)


func _write(dir: String) -> int:
	var rules := GameRules.load_default()
	if not rules.is_valid():
		printerr("persist_check: shipped rules are invalid")
		return 1
	var state := TowerState.new(rules)
	var steps: Array[Array] = [["lobby", 0, 0], ["lobby", 6, 0], ["cafe", 12, 0],
		["office", 0, 1], ["office", 8, 1], ["apartment", 0, 2], ["office", 2, 3], ["cafe", 30, 0]]
	for s in steps:
		var r := state.build(s[0], s[1], s[2])
		if not r.is_ok():
			printerr("persist_check: build failed: ", s, " ", r.message)
			return 1
	var store := SaveStore.new(rules, dir)
	var first := store.save_slot(1, state)  # becomes the backup after the next save
	var cafe := state.room_at(30, 0)
	var d := state.demolish(cafe.id)
	if not first.ok or not d.is_ok():
		printerr("persist_check: first save or demolish failed")
		return 1
	# What the backup must contain after the second save: the state as written by the first save.
	var expected_backup: Variant = (JSON.parse_string(FileAccess.get_file_as_string(store.slot_path(1))) as Dictionary)["state"]
	var second := store.save_slot(1, state)
	if not second.ok:
		printerr("persist_check: second save failed: ", second.error)
		return 1
	var out := {"main": SaveCodec.state_to_dict(state), "backup": expected_backup}
	var f := FileAccess.open(dir.path_join("expected.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "", true))
	f.close()
	print("persist_check write: %d rooms, balance %d saved to %s" % [state.room_count(), state.balance, store.slot_path(1)])
	return 0


func _verify(dir: String) -> int:
	var rules := GameRules.load_default()
	var expected: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("expected.json")))
	if not expected is Dictionary:
		printerr("persist_check: expected.json missing or unreadable")
		return 1
	var store := SaveStore.new(rules, dir)
	var ok := true
	for use_backup in [false, true]:
		var label := "backup" if use_backup else "main"
		var res := store.load_slot(1, use_backup)
		if not res.ok:
			printerr("persist_check: %s load failed: %s" % [label, res.error])
			ok = false
			continue
		var got := JSON.stringify(SaveCodec._normalize_numbers(SaveCodec.state_to_dict(res.state)), "", true)
		var want := JSON.stringify(SaveCodec._normalize_numbers(expected[label]), "", true)
		var problems := res.state.verify_integrity()
		if got != want or not problems.is_empty():
			printerr("persist_check: %s mismatch after relaunch\n got: %s\nwant: %s\n%s" % [label, got, want, problems])
			ok = false
		else:
			print("persist_check verify: %s restored exactly (%d rooms, balance %d)" % [label, res.state.room_count(), res.state.balance])
	return 0 if ok else 1
