## Stair walking in the real drawing (Shano, 31 December 2026): over a working day on the demo
## tower, everyone on the stairs is drawn stepping with their feet, up and down, facing the way they
## move, and the sprite cell is the walk cycle at that point. Presentation only: the simulation and
## saves are untouched. Synthetic atlas (the real ones are private). Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_stair_walk_saves")
var SETTINGS := TestCase.scratch("it_stair_walk_settings.cfg")

var game: GameController


func before_each() -> void:
	_clean()
	GameController.save_dir_override = SAVE_DIR
	GameController.settings_path_override = SETTINGS
	GameController.people_atlas_dir_override = B1Fixtures.write_atlas(8, 3)


func after_each() -> void:
	if is_instance_valid(game):
		game.queue_free()
	await wait_frames(2)
	GameController.save_dir_override = ""
	GameController.people_atlas_dir_override = ""
	GameController.settings_path_override = ""
	_clean()


func _clean() -> void:
	var d := DirAccess.open(SAVE_DIR)
	if d != null:
		for f: String in d.get_files():
			d.remove(f)
	if FileAccess.file_exists(SETTINGS):
		DirAccess.remove_absolute(SETTINGS)


func test_people_on_the_stairs_step_with_their_feet_both_ways() -> void:
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(5)
	game.settings.people_style = SettingsStore.PEOPLE_MAKEHUMAN
	game._apply_settings()
	game.start_new_game()
	game.set_speed(SimClock.Speed.PAUSED)
	await wait_frames(2)
	check_eq(DemoTowers.people_tower(game.build_at), "", "demo tower builds")
	game.close_all_modals()
	game.sim.stage_full_occupancy()
	var layer := game.view.sim_layer
	var sheet: SpritePeople = layer.sprites
	game.run_ticks(7 * 3600 - game.state.clock.seconds)
	var moved := {true: 0.0, false: 0.0}
	var advanced := {true: 0.0, false: 0.0}
	var backwards := 0
	var sliding := 0
	var back := {true: 0.0, false: 0.0}
	var wrong_facing := 0
	var wrong_cell := 0
	var samples := 0
	while game.state.clock.seconds < 19 * 3600:
		game.run_ticks(1)
		for p: Person in game.sim.people.values():
			if p.state != Person.State.ON_STAIRS:
				continue
			var up := p.current_leg().to_floor > p.floor
			var prev: Variant = null
			for s in 9:
				layer.alpha = s / 8.0
				var w: Array = layer.stairs_walk_view(p)
				var v: Vector3 = layer.person_view(p)
				var foot := Vector2(v.x, v.y)
				check((w[0] as Vector2).is_equal_approx(foot), "the walk is where the person is drawn")
				if not is_equal_approx(float(w[1]), v.z):
					wrong_facing += 1
				var h: float = layer.look(p).height
				var cell: Vector2i = layer._sprite_cell(p, foot, v.z, true, sheet)
				if cell.x != sheet.frame_for(float(w[2]) * v.z, v.z, h, true, SpritePeople.phase_for_id(p.id)):
					wrong_cell += 1
				if prev != null:
					moved[up] += foot.distance_to((prev as Array)[0])
					advanced[up] += absf(float(w[2]) - float((prev as Array)[1]))
					# The rate at this point, over a tiny step (no sample straddles a corner of the path).
					layer.alpha = s / 8.0 - 0.002
					var wb: Array = layer.stairs_walk_view(p)
					layer.alpha = s / 8.0
					var pb: Vector2 = wb[0]
					var step := foot.distance_to(pb)
					var adv := float(w[2]) - float(wb[2])
					if step > 1e-5:
						samples += 1
						if absf(adv) < 0.5 * step or absf(adv) > 1.5 * step:
							sliding += 1
						# Moving against the facing: only a short step back, with the cycle running back.
						var dx := foot.x - pb.x
						if absf(dx) > 1e-5 and signf(dx) != v.z and absf(foot.y - pb.y) < 1e-6:
							back[up] += step / 0.002 / 8.0
							if adv >= 0.0:
								backwards += 1
				prev = [foot, float(w[2])]
	layer.alpha = 0.0
	check(samples > 100, "people used the stairs (%d samples)" % samples)
	for up: bool in [true, false]:
		check(moved[up] > 50.0, "%s: people walked the stairs (%.0f px)" % ["up" if up else "down", moved[up]])
		var ratio: float = advanced[up] / maxf(moved[up], 1e-6)
		check(ratio > 0.85 and ratio < 1.15, "%s: the cycle keeps pace with the feet (ratio %.2f)" % ["up" if up else "down", ratio])
		check(back[up] < 0.15 * moved[up], "%s: steps back are only the short ones at the landings (%.0f of %.0f px)" % ["up" if up else "down", back[up], moved[up]])
	check_eq(sliding, 0, "nobody slides: the cycle keeps pace with the feet at every point")
	check_eq(backwards, 0, "a step back runs the cycle back with the feet")
	check_eq(wrong_facing, 0, "drawn facing is the stair walk's")
	check_eq(wrong_cell, 0, "the sprite cell is the stair walk cycle")
