## Run with the OLD b393040 pack: builds a small synthetic tower with the game's DEFAULT rules (as a
## real playthrough would have them), plays it for two and a half days and saves slot 1 the way
## the game does. Never anyone's save. Created By Shane BlackbuRn
extends SceneTree

func _init() -> void:
	var rules := GameRules.load_default()
	var state := TowerState.new(rules)
	var plan := [["lobby", 0, 0, 0], ["lobby", 6, 0, 0], ["lobby", 12, 0, 0], ["lobby", 18, 0, 0], ["lobby", 24, 0, 0],
		["office", 2, 1, 0], ["office", 10, 1, 0], ["office", 18, 1, 0], ["cafe", 2, 2, 0], ["office", 10, 2, 0],
		["lift", 26, 0, 3], ["stairs", 0, 1, 0]]
	for p: Array in plan:
		var r := state.build(p[0], p[1], p[2], p[3])
		if not r.is_ok():
			printerr("build %s: %s" % [str(p), r.message])
			quit(1)
			return
	var sim := TowerSim.new(state)
	sim.run(sim.day_start(3) + 13 * 3600 + 20 * 60 - sim.now())
	var store := SaveStore.new(rules, OS.get_environment("OUT_DIR"))
	var w := store.save_slot(1, state, sim)
	print("SAVED %s %s balance=%d rooms=%d people=%d clock=%s" % [w.ok, w.error, state.balance, state.room_count(), sim.people.size(), state.clock.label()])
	quit(0 if w.ok else 1)
