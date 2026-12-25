## One step of the isolated test-profile journey, run by whichever build (old or new) runs it.
## XVER_PROFILE: the scratch profile's save folder (never a player's). XVER_STEP:
##   old-write   (old build) loads save_G (format 8) and saves it into slot 1 with its own store
##   new-retro   (new build) loads slot 1, carries on 30 min, builds a shaft through the offices,
##               carries on, saves slot 1 again (format 9; the store keeps a verified pre-9 copy)
##   load        (any build) loads XVER_FILE through a store in a scratch copy folder
##   new-undo    (new build) loads slot 1, removes the shaft through the offices, saves (back to 8)
## Prints "STEP <json>". Created By Shane BlackbuRn
extends SceneTree

func _init() -> void:
	var step := OS.get_environment("XVER_STEP")
	var dir := OS.get_environment("XVER_PROFILE")
	var rules := GameRules.load_default()
	rules.starting_balance = 50_000_000
	var store := SaveStore.new(rules, dir)
	var out := {"step": step, "build_schema": SaveCodec.SCHEMA_VERSION}
	match step:
		"old-write":
			var res := SaveCodec.decode(FileAccess.get_file_as_string(OS.get_environment("XVER_FILE")), rules)
			out["decoded"] = res.ok
			var w := store.save_slot(1, res.state, res.sim)
			out["saved"] = w.ok
			out["error"] = w.error
		"new-retro":
			var l := store.load_slot(1)
			out["loaded"] = l.ok
			out["load_error"] = l.error
			if l.ok:
				l.sim.run(1800)
				var r := l.state.build("lift", 22, 0, 7)
				out["built"] = r.is_ok()
				out["build_message"] = r.message
				l.sim.run(1800)
				var w := store.save_slot(1, l.state, l.sim)
				out["saved"] = w.ok
				out["error"] = w.error
				out["pre9_copies"] = Array(store.pre9_copies(1)).map(func(p: String) -> String: return p.get_file())
		"new-undo":
			var l := store.load_slot(1)
			out["loaded"] = l.ok
			if l.ok:
				var shaft := l.state.shaft_at(22, 3)
				out["found"] = shaft != null
				if shaft != null:
					out["removed"] = l.state.demolish(shaft.id).is_ok()
				l.sim.run(600)
				var w := store.save_slot(1, l.state, l.sim)
				out["saved"] = w.ok
				out["error"] = w.error
		"load":
			var path := OS.get_environment("XVER_FILE")
			var before := FileAccess.get_file_as_bytes(path)
			var probe_dir := dir.path_join("probe")
			DirAccess.make_dir_recursive_absolute(probe_dir)
			DirAccess.copy_absolute(path, probe_dir.path_join("slot_1.rbsbsave"))
			var l := SaveStore.new(rules, probe_dir).load_slot(1)
			out["file"] = path.get_file()
			out["file_schema"] = int(JSON.parse_string(FileAccess.get_file_as_string(path))["schema_version"])
			out["loaded"] = l.ok
			out["error"] = l.error
			if l.ok:
				out["state_sha"] = JSON.stringify(SaveCodec.state_to_dict(l.state), "", true).sha256_text()
				out["rooms"] = l.state.room_count()
				out["clock"] = l.state.clock.seconds
			out["file_untouched"] = FileAccess.get_file_as_bytes(path) == before
			DirAccess.remove_absolute(probe_dir.path_join("slot_1.rbsbsave"))
	print("STEP " + JSON.stringify(out))
	quit(0)
