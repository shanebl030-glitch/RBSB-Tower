## Loads one save with whichever build runs it (old or new executable) and prints what it found:
## the decode result, the file's state hash, the simulation snapshot hash, the snapshot after 600
## more ticks, the ledger, and whether loading through the save slot store left the file untouched.
## Uses only code that exists in both builds. Created By Shane BlackbuRn
extends SceneTree

func _init() -> void:
	var path := OS.get_environment("XVER_FILE")
	var rules := GameRules.load_default()
	rules.starting_balance = 50_000_000
	var before := FileAccess.get_file_as_bytes(path)
	var text := FileAccess.get_file_as_string(path)
	var res := SaveCodec.decode(text, rules)
	var out := {"file": path.get_file(), "file_schema": int(JSON.parse_string(text)["schema_version"]), "ok": res.ok, "error": res.error,
		"build_schema": SaveCodec.SCHEMA_VERSION}
	if res.ok:
		out["state_sha"] = JSON.stringify(SaveCodec.state_to_dict(res.state), "", true).sha256_text()
		out["rooms"] = res.state.room_count()
		out["ledger"] = [res.state.balance, res.state.total_spent, res.state.total_refunded, res.state.total_income, res.state.total_expenses, res.state.clock.seconds]
		out["ledger_balanced"] = res.state.ledger_balanced()
		if res.sim != null:
			out["people"] = res.sim.people.size()
			out["riding"] = res.sim.count_in_state(Person.State.RIDING)
			out["waiting"] = res.sim.count_in_state(Person.State.WAITING)
			out["snapshot_sha"] = JSON.stringify(res.sim.snapshot()).sha256_text()
			res.sim.run(600)
			out["after_600_sha"] = JSON.stringify(res.sim.snapshot()).sha256_text()
			out["after_600_rides"] = res.sim.book.rides
	# Through the slot store, as the game loads it: a copy in a scratch save folder.
	var dir := OS.get_environment("XVER_SLOTS")
	DirAccess.make_dir_recursive_absolute(dir)
	var slot := dir.path_join("slot_1.rbsbsave")
	DirAccess.copy_absolute(path, slot)
	var store := SaveStore.new(rules, dir)
	var loaded := store.load_slot(1)
	out["store_ok"] = loaded.ok
	out["store_error"] = loaded.error
	out["slot_untouched"] = FileAccess.get_file_as_bytes(slot) == before
	out["source_untouched"] = FileAccess.get_file_as_bytes(path) == before
	print("XVER " + JSON.stringify(out))
	quit(0)
