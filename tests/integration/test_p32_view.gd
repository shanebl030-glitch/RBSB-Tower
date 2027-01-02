## P3.2 in the real game scene: what is drawn follows RoomLighting (rooms, monitors, TV, steam),
## dark rooms are dimmed (more at night), people asleep in a dark flat are dimmed with it, lit and
## public rooms are not, the sky and street follow the time of day, and a paused game holds still.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_p32_saves")
var SETTINGS := TestCase.scratch("it_p32_settings.cfg")
var game: GameController


func before_each() -> void:
	GameController.save_dir_override = SAVE_DIR
	GameController.settings_path_override = SETTINGS
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(5)
	game.rules.starting_balance = 10_000_000
	game.start_new_game()
	game.set_speed(SimClock.Speed.PAUSED)
	await wait_frames(2)
	for b in [0, 9, 15, 21, 27, 33, 42, 48, 54]:
		check(game.build_at("lobby", b, 0).is_ok(), "lobby at %d" % b)
	for b in [6, 39]:
		check(game.build_at("lift", b, -1, 8).is_ok(), "lift at %d" % b)
	check(game.build_at("stairs", 60, 0).is_ok(), "stairs")
	for f in range(1, 7):
		for spec: Array in [["cafe", 0], ["apartment", 9], ["office", 21], ["office", 42], ["office", 50]]:
			check(game.build_at(spec[0], spec[1], f).is_ok(), "%s at %d floor %d" % [spec[0], spec[1], f])
	game.close_all_modals()


func after_each() -> void:
	if is_instance_valid(game):
		game.queue_free()
	await wait_frames(2)
	GameController.save_dir_override = ""
	GameController.settings_path_override = ""
	var d := DirAccess.open(SAVE_DIR)
	if d != null:
		for f: String in d.get_files():
			d.remove(f)
	if FileAccess.file_exists(SETTINGS):
		DirAccess.remove_absolute(SETTINGS)


func _to(day: int, seconds_of_day: int) -> void:
	game.run_ticks(game.sim.day_start(day) + seconds_of_day - game.state.clock.seconds)
	game.view.refresh_lighting()
	await wait_frames(1)


func _same(a: RoomLighting.LightState, b: RoomLighting.LightState) -> bool:
	return a.lit == b.lit and a.public == b.public and a.screens == b.screens and a.steam == b.steam and a.animated == b.animated


func test_every_room_draws_the_lighting_state_of_the_simulation_through_a_day() -> void:
	await _to(2, 0)
	var mismatches := 0
	var samples := 0
	for i in 48: # every 30 game minutes over day 2
		await _to(2, i * 1800)
		for r: RoomInstance in game.state.rooms():
			var want := RoomLighting.room_state(game.sim, game.state, r)
			var drawn: RoomLighting.LightState = game.view.visual(r.id).light
			samples += 1
			if drawn == null or not _same(drawn, want):
				mismatches += 1
	check(samples > 1000, "sampled %d rooms" % samples)
	check_eq(mismatches, 0, "the drawn lighting always matches the simulation's")


func test_dark_rooms_are_dimmed_more_at_night_and_lit_or_public_rooms_are_not() -> void:
	var office := game.state.base_at(21, 3)
	var lobby := game.state.base_at(1, 0)
	var stairs := game.state.room_at(60, 0)
	await _to(2, 2 * 3600) # 02:00: offices empty and dark
	check(not game.view.visual(office.id).light.lit, "the office is dark at 02:00")
	var night_dark := game.view.lighting.darkness_of(office.id)
	check(night_dark >= 0.6, "an unlit room at night is dark: %.2f" % night_dark)
	check_eq(game.view.lighting.darkness_of(lobby.id), 0.0, "the lobby stays lit at night")
	check_eq(game.view.lighting.darkness_of(stairs.id), 0.0, "the stairs stay lit at night")
	await _to(2, 12 * 3600) # noon: the office is lit
	check(game.view.visual(office.id).light.lit, "the office is lit at noon")
	check_eq(game.view.lighting.darkness_of(office.id), 0.0, "a lit room is not dimmed")
	# A dark room by full day: any flat or office with nobody (awake) in it, between 09:00 and
	# 16:00 on days 3-5 (a third of residents stay home on a given day, so search).
	var found_day_dark := -1.0
	for day in range(3, 6):
		for hour in range(9, 17):
			await _to(day, hour * 3600)
			for r: RoomInstance in game.state.rooms():
				if (r.type_id == "apartment" or r.type_id == "office") and not game.view.visual(r.id).light.lit:
					found_day_dark = game.view.lighting.darkness_of(r.id)
					break
			if found_day_dark >= 0.0:
				break
		if found_day_dark >= 0.0:
			break
	check(found_day_dark >= 0.0, "a room is dark by day (its people out)")
	check(found_day_dark > 0.0 and found_day_dark < 0.3, "by day an unlit room is only slightly dimmer (daylight): %.2f" % found_day_dark)


func test_people_asleep_in_a_dark_flat_are_drawn_dimmed_with_it() -> void:
	await _to(2, 3 * 3600)
	var flat: RoomInstance = null
	for r: RoomInstance in game.state.rooms():
		if r.type_id == "apartment" and game.sim.inside_count(r.id) > 0:
			flat = r
			break
	check(flat != null, "someone is home at 03:00")
	if flat == null:
		return
	var rect := WorldGrid.room_rect(flat.bay, flat.floor_index, flat.width)
	# The lighting layer is drawn above the people layer, so the sleepers are dimmed with the room.
	check(game.view.lighting.get_index() > game.view.sim_layer.get_index(), "the lighting layer is above the people")
	check(game.view.lighting.get_index() < game.view.structure.get_index(), "and below the building frame")
	check(game.view.lighting.darkness_of(flat.id) >= 0.6, "their flat is dark")
	check(game.view.lighting.dark_rects().has(rect), "the darkness covers the flat's rectangle")


func test_the_sky_and_street_follow_the_time_of_day() -> void:
	await _to(2, 2 * 3600)
	var night := game.backdrop.sky_colors()
	var night_stars := game.backdrop.stars_alpha()
	var night_ground := game.view.ground.modulate
	await _to(2, 12 * 3600)
	var noon := game.backdrop.sky_colors()
	await _to(2, 19 * 3600 + 58 * 60)
	var dusk := game.backdrop.sky_colors()
	var top_night: Color = night[0]
	var top_noon: Color = noon[0]
	var top_dusk: Color = dusk[0]
	check(top_night.get_luminance() < 0.12, "the night sky is dark: %s" % top_night)
	check(top_noon.get_luminance() > 0.3, "the noon sky is bright: %s" % top_noon)
	check(top_dusk.get_luminance() > top_night.get_luminance() and top_dusk.get_luminance() < top_noon.get_luminance(), "19:58 is in between")
	check(night_stars > 0.5 and game.backdrop.stars_alpha() < night_stars, "stars at night, fading at dusk")
	check(night_ground.get_luminance() < 0.7, "the street is darker at night: %s" % night_ground)
	await _to(3, 1 * 3600)
	check(game.view.lighting.street_lamp_alpha() > 0.6, "the street lamps are lit at night: %.2f" % game.view.lighting.street_lamp_alpha())
	check_eq(game.view.lighting.street_lamps().size(), GroundLayer.lamp_heads(game.rules.plot_width).size(), "every street lamp glows")
	check(game.view.lighting.street_lamps().size() >= 10, "both sides of the plot have lamps")
	await _to(3, 12 * 3600)
	check(game.view.ground.modulate.is_equal_approx(Color.WHITE), "and normal by day")
	check_eq(game.backdrop.stars_alpha(), 0.0, "no stars at noon")
	check_eq(game.view.lighting.street_lamp_alpha(), 0.0, "street lamps off by day")


func test_a_paused_game_holds_its_lighting_still() -> void:
	await _to(2, 18 * 3600 + 40 * 60)
	game.set_speed(SimClock.Speed.PAUSED)
	var before := game.backdrop.sky_colors()
	var dark: Dictionary = {}
	for r: RoomInstance in game.state.rooms():
		dark[r.id] = game.view.lighting.darkness_of(r.id)
	await wait_frames(30)
	check_eq(game.backdrop.sky_colors(), before, "the sky holds still while paused")
	var changed := 0
	for r: RoomInstance in game.state.rooms():
		if absf(game.view.lighting.darkness_of(r.id) - float(dark[r.id])) > 0.0001:
			changed += 1
	check_eq(changed, 0, "no room's lighting changes while paused")


func test_flat_windows_show_the_night_outside_after_dark() -> void:
	var flat := game.state.base_at(9, 2)
	var rect := WorldGrid.room_rect(flat.bay, flat.floor_index, flat.width)
	var glass: Array[Rect2] = []
	for g: Rect2 in RoomArt.apartment_windows():
		glass.append(Rect2(rect.position + g.position, g.size))
	await _to(2, 12 * 3600)
	check_eq(game.view.night_glass.window_night(), 0.0, "by day the windows show the painted daytime view")
	await _to(2, 23 * 3600)
	check(game.view.night_glass.window_night() >= 0.7, "at night the glass is dark: %.2f" % game.view.night_glass.window_night())
	var drawn: Array[Rect2] = game.view.night_glass.night_windows()
	for g: Rect2 in glass:
		check(drawn.has(g), "the flat's window %s is darkened" % g)


## Owner playtest (James 8288648399): at night the dark window glass covered indoor people's heads and torsos,
## because it was drawn in the lighting layer above the people. The glass and the night view through it belong
## to the wall behind them: it is drawn behind the people, and nothing drawn above the people paints it. The
## dimming of unlit rooms stays above them (it dims the whole room, people included, as before).
func test_night_window_glass_is_drawn_behind_the_people() -> void:
	await _to(2, 23 * 3600)
	var v := game.view
	var glass: Node2D = v.get_node_or_null("NightGlass")
	check(glass != null, "the night glass has its own layer")
	if glass == null:
		return
	check(glass.get_index() < v.sim_layer.get_index(), "it is drawn before (behind) the people: %d < %d" % [glass.get_index(), v.sim_layer.get_index()])
	check(glass.get_index() > v.rooms_root.get_index(), "and over the rooms' painted daytime view")
	check(not (glass.night_windows() as Array).is_empty(), "the flats' windows are dark at night")
	for n: Node in v.get_children():
		if n.get_index() > v.sim_layer.get_index():
			check(not n.has_method("night_windows"), "%s, drawn over the people, paints no window glass" % n.name)
