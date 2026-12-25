## Writes the U4 cross-version saves with the current build (synthetic demo tower mid-rush; never
## anyone's save). D: a shaft through an office (format 9). E: that shaft removed again (written as
## 7). F: the plain tower (format 7). G: a shaft standing only in a lobby (format 8). Created By Shane BlackbuRn
extends SceneTree

func _init() -> void:
	var out_dir := OS.get_environment("XVER_DIR")
	var rules := GameRules.load_default()
	rules.starting_balance = 50_000_000
	for name: String in ["D", "E", "F", "G"]:
		var state := TowerState.new(rules)
		var err := DemoTowers.people_tower(func(t: String, b: int, f: int, h: int) -> ActionResult: return state.build(t, b, f, h))
		if err != "":
			push_error(err)
			quit(1)
			return
		var sim := TowerSim.new(state)
		sim.stage_full_occupancy()
		sim.run(sim.day_start(1) + 8 * 3600 + 1800 - sim.now())
		if name == "G":
			var g := state.build("lift", 38, -1, 2) # B1–G inside the lobby at 37–42
			if not g.is_ok():
				push_error(g.message)
				quit(1)
				return
			sim.run(3)
		elif name != "F":
			# Offices at bays 20-27 on floors 1-6; the main lift is at 28-30.
			var r := state.build("lift", 22, 0, 7)
			if not r.is_ok():
				push_error(r.message)
				quit(1)
				return
			sim.run(30)
			if name == "E":
				var gone := state.demolish(r.room.id)
				if not gone.is_ok():
					push_error(gone.message)
					quit(1)
					return
				sim.run(5)
		var text := SaveCodec.encode(state, 1798000000, sim)
		var f := FileAccess.open(out_dir.path_join("save_%s.rbsbsave" % name), FileAccess.WRITE)
		f.store_string(text)
		f.close()
		print("MADE %s format %d" % [name, int(JSON.parse_string(text)["schema_version"])])
	quit(0)
