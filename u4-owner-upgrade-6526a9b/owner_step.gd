## Rehearsal step with the game's DEFAULT rules, run with either build's pack.
##   STEP=load  DIR=<saves dir>: load slot 1 like the game; report day, balance, state hash.
##   STEP=retro DIR=<saves dir>: load slot 1, build a lift through the offices, play 2 minutes,
##              save slot 1 like the game; report the format and the pre-9 copies.
## Created By Shane BlackbuRn
extends SceneTree

func _init() -> void:
	var rules := GameRules.load_default()
	var dir := OS.get_environment("DIR")
	var store := SaveStore.new(rules, dir)
	var before := FileAccess.get_sha256(dir.path_join("slot_1.rbsbsave"))
	var res := store.load_slot(1)
	var out := {"step": OS.get_environment("STEP"), "loaded": res.ok, "error": res.error}
	if res.ok:
		out["clock"] = res.state.clock.label()
		out["balance"] = res.state.balance
		out["rooms"] = res.state.room_count()
		out["state_sha"] = JSON.stringify(SaveCodec.state_to_dict(res.state)).sha256_text().left(16)
		if OS.get_environment("STEP") == "retro":
			var sim: TowerSim = res.sim if res.sim != null else TowerSim.new(res.state)
			var r := res.state.build("lift", 12, 0, 3)
			out["built"] = r.is_ok()
			out["build_message"] = r.message
			sim.run(120)
			var w := store.save_slot(1, res.state, sim)
			out["saved"] = w.ok
			out["format"] = SaveCodec.version_for(res.state)
			var copies: Array[String] = []
			for f: String in DirAccess.get_files_at(dir):
				if f.contains(".pre-9-"):
					copies.append(f)
			out["pre9_copies"] = copies
	out["file_untouched"] = before == FileAccess.get_sha256(dir.path_join("slot_1.rbsbsave"))
	print("STEP " + JSON.stringify(out))
	quit(0)
