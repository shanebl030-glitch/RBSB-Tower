## Writes the U3 cross-version save files with the current build's code (run with the new tree):
## A: populated demo tower mid-rush, format 7; B: a tower that had a shaft inside a lobby and had it
## removed again (written as 7); C: a tower with a shaft inside a lobby (format 8).
## Created By Shane BlackbuRn
extends SceneTree

func _init() -> void:
	var out_dir := OS.get_environment("XVER_DIR")
	var rules := GameRules.load_default()
	rules.starting_balance = 50_000_000
	for name: String in ["A", "B", "C"]:
		var state := TowerState.new(rules)
		var err := DemoTowers.people_tower(func(t: String, b: int, f: int, h: int) -> ActionResult: return state.build(t, b, f, h))
		if err != "":
			push_error(err)
			quit(1)
			return
		var sim := TowerSim.new(state)
		sim.stage_full_occupancy()
		for i in 4 * 3600: # into the morning until people ride, wait and walk at once
			sim.tick()
			if sim.count_in_state(Person.State.RIDING) >= 2 and sim.count_in_state(Person.State.WAITING) >= 1 \
					and sim.count_in_state(Person.State.WALKING) >= 2:
				break
		if name != "A":
			var r := state.build("lift", 24, -1, 2)
			if not r.is_ok():
				push_error(r.message)
				quit(1)
				return
			sim.run(3)
			if name == "B":
				var gone := state.demolish(r.room.id)
				if not gone.is_ok():
					push_error(gone.message)
					quit(1)
					return
				sim.run(2)
		var text := SaveCodec.encode(state, 1798000000, sim)
		var f := FileAccess.open(out_dir.path_join("save_%s.rbsbsave" % name), FileAccess.WRITE)
		f.store_string(text)
		f.close()
		print("%s schema=%d riding=%d waiting=%d walking=%d people=%d" % [name, int(JSON.parse_string(text)["schema_version"]),
			sim.count_in_state(Person.State.RIDING), sim.count_in_state(Person.State.WAITING), sim.count_in_state(Person.State.WALKING), sim.people.size()])
	quit(0)
