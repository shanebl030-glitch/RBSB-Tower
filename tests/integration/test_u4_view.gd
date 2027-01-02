## U4b in the real game scene (docs/RETROFIT-PROPOSAL.md §7): a room crossed by a lift shaft is
## drawn re-laid (and redrawn as shafts come, go and change), its people sit at re-laid places
## that are never under the shaft, the lighting dims only the room's own floor (never the shaft
## in front of it), a flat's night windows avoid the shaft, café steam follows the re-laid
## tables, and every landing has a passage plate that walkers cross in front of.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_u4_saves")
var SETTINGS := TestCase.scratch("it_u4_settings.cfg")
var game: GameController

const LIFT_BAY := 10 # bays 10-12: through the offices at 8-15 and the flats at 4-15
const CAFE_LIFT_BAY := 33 # bays 33-35: through the cafés at 32-37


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
	for b in [0, 6, 12, 18, 24, 30, 36]:
		check(game.build_at("lobby", b, 0).is_ok(), "lobby at %d" % b)
	for f in range(1, 4):
		for spec: Array in [["office", 0], ["office", 8], ["office", 16], ["cafe", 32]]:
			check(game.build_at(spec[0], spec[1], f).is_ok(), "%s at %d floor %d" % [spec[0], spec[1], f])
	for f in range(4, 6):
		for spec: Array in [["apartment", 4], ["cafe", 32]]:
			check(game.build_at(spec[0], spec[1], f).is_ok(), "%s at %d floor %d" % [spec[0], spec[1], f])
	check(game.build_at("lift", LIFT_BAY, 0, 6).is_ok(), "a lift through the offices and flats")
	check(game.build_at("lift", CAFE_LIFT_BAY, 0, 6).is_ok(), "a lift through the cafés")
	game.close_all_modals()
	await wait_frames(1)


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


func _shaft_rect(bay: int) -> Rect2:
	var s := game.state.shaft_at(bay, 1)
	return WorldGrid.room_rect(s.bay, s.floor_index, s.width, s.height)


func _overlap_x(a: Rect2, b: Rect2) -> float:
	return minf(a.end.x, b.end.x) - maxf(a.position.x, b.position.x)


func test_crossed_rooms_are_relaid_and_follow_the_shafts() -> void:
	var crossed := game.state.base_at(8, 2)
	var clear := game.state.base_at(0, 2)
	check(game.view.visual(crossed.id).room_layout != null, "the office the lift passes through is re-laid")
	check(game.view.visual(clear.id).room_layout == null, "an office with no shaft keeps the classic drawing")
	var before: RoomLayout = game.view.visual(crossed.id).room_layout
	check(before.equals(RoomLayout.for_room(game.state, crossed)), "the drawn layout is the tower's")
	# Shorten the shaft below floor 2: the office is no longer crossed and is redrawn classic.
	var shaft := game.state.shaft_at(LIFT_BAY, 1)
	check(game.resize_lift(shaft.id, 0, 2).is_ok(), "shorten the lift to floors G–1")
	await wait_frames(1)
	check(game.view.visual(crossed.id).room_layout == null, "no longer crossed: classic again")
	game.undo()
	await wait_frames(1)
	check(game.view.visual(crossed.id).room_layout != null and game.view.visual(crossed.id).room_layout.equals(before), "undo: re-laid again, the same")
	# A new room built over a shaft is re-laid from the start.
	var top := game.state.shaft_at(CAFE_LIFT_BAY, 1)
	check(game.resize_lift(top.id, 0, 7).is_ok(), "extend the café lift to floor 6")
	check(game.build_at("cafe", 32, 6).is_ok(), "a café built around it")
	await wait_frames(1)
	var cafe := game.state.base_at(32, 6)
	check(game.view.visual(cafe.id).room_layout != null, "a new room over a shaft is re-laid")


func test_people_in_crossed_rooms_sit_at_relaid_places_never_under_the_shaft() -> void:
	var shafts: Array[Rect2] = [_shaft_rect(LIFT_BAY), _shaft_rect(CAFE_LIFT_BAY)]
	var seen := 0
	for hour in [10, 13, 19, 23]:
		await _to(2, hour * 3600)
		var layer := game.view.sim_layer
		for p: Person in game.sim.people.values():
			if p.state != Person.State.IN_ROOM or p.spot < 0:
				continue
			var r := game.state.get_room(game.sim.place_of(p)) # L1: at lunch, the café they sit in
			var lay := RoomLayout.for_room(game.state, r)
			if lay == null:
				continue
			var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width)
			# RL1: a settled person is at their current activity's re-laid place (P3.1/U4 had the
			# fixed spot); every place they can use must avoid the shaft.
			var seg := RoomActivity.for_person(game.sim, game.state, p)
			var want := rect.position + (lay.spot(p.spot)[0] as Vector2)
			if seg != null:
				want = rect.position + (RoomActivity.place(seg.act, p.spot, r.type_id, rect.size, TowerView.seed_for(r), lay)[0] as Vector2)
			var v: Variant = layer.room_view(p)
			check(v != null, "person %d drawn" % p.id)
			var now := game.sim.now()
			if (p.room_since < 0 or now - p.room_since > 200) and p.next_tick - now > 200 \
					and (seg == null or (now - seg.start > 200 and seg.stop - now > 200)):
				if v != null:
					check(((v as Array)[0] as Vector2).distance_to(want) < 0.01, "person %d settled at their re-laid activity place" % p.id)
			for s: Rect2 in shafts:
				if s.has_point(Vector2(want.x, s.get_center().y)) and want.y > s.position.y and want.y < s.end.y:
					check(false, "person %d's place %.0f is under the shaft %s" % [p.id, want.x, s])
			seen += 1
	check(seen > 20, "checked %d people in crossed rooms" % seen)


func test_lighting_dims_only_the_rooms_own_floor_never_the_shaft() -> void:
	await _to(2, 2 * 3600) # 02:00: offices empty and dark
	var office := game.state.base_at(8, 2)
	check(not game.view.visual(office.id).light.lit, "the crossed office is dark at 02:00")
	var shaft := _shaft_rect(LIFT_BAY)
	var dimmed := 0.0
	for r: Rect2 in game.view.lighting.dark_rects():
		var room_rect := WorldGrid.room_rect(office.bay, office.floor_index, office.width)
		if r.intersects(room_rect) and absf(r.position.y - room_rect.position.y) < 0.5:
			dimmed += r.size.x
		if r.intersects(shaft):
			check(_overlap_x(r, shaft) <= 0.01, "a dark rect %s never covers the shaft %s" % [r, shaft])
	check_eq(dimmed, float((office.width - 3) * WorldGrid.BAY_W), "the office's own uncovered floor is dimmed")
	for w: Rect2 in game.view.night_glass.night_windows():
		check(_overlap_x(w, shaft) <= 0.01, "a flat's night window %s avoids the shaft" % w)
	var flat := game.state.base_at(4, 4)
	var lay := RoomLayout.for_room(game.state, flat)
	check_eq(lay.windows().size(), 2, "the crossed flat has its two windows")


func test_cafe_steam_follows_the_relaid_tables() -> void:
	var cafe := game.state.base_at(32, 2)
	var lay := RoomLayout.for_room(game.state, cafe)
	check(lay != null, "the café is crossed")
	for hour in range(8, 20):
		await _to(2, hour * 3600)
		var ls := RoomLighting.room_state(game.sim, game.state, cafe)
		check_eq(ls.steam >> (1 + lay.tables), 0, "%02d:00: no steam over tables the re-laid café does not have" % hour)


func test_every_landing_has_a_passage_plate_in_front_of_the_car() -> void:
	await _to(2, 9 * 3600)
	var layer := game.view.sim_layer
	game.camera.zoom = Vector2(1.0, 1.0)
	game.camera.position = _shaft_rect(LIFT_BAY).get_center()
	layer.queue_redraw()
	await wait_frames(2)
	var plates := layer.passage_rects()
	var shaft := game.state.shaft_at(LIFT_BAY, 1)
	var mine := 0
	for p: Rect2 in plates:
		var rect := _shaft_rect(LIFT_BAY)
		if rect.encloses(p):
			mine += 1
			check_eq(p.size.x, rect.size.x, "the plate spans the shaft's full width")
			check_eq(p.size.y, WorldGrid.SLAB, "the plate is the floor slab's depth")
	check_eq(mine, shaft.height, "one plate per landing")
	check(layer.drawn_passages > 0, "plates are drawn")
