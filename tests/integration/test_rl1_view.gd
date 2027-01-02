## RL1 in the real game scene with natural occupancy (no staging): residents walk between
## activities and lie down to sleep, office staff type and make short trips, the sleeping part of
## a lit flat stays dark, and the picture is continuous at 1×, 3× and 10× and the same after a
## night-time save and reload. Only people in view are evaluated.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_rl1_saves")
var SETTINGS := TestCase.scratch("it_rl1_settings.cfg")
var game: GameController

## Game seconds per frame at 60 frames a second (SimClock: 30, 90 and 300 game s per real s).
const SPEEDS := {"1x": 0.5, "3x": 1.5, "10x": 5.0}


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
	# test_room_life_view's tower: lobbies, two shafts, and on floors 1-6 a café, a flat and
	# three offices, plus basement cafés.
	for b in [0, 9, 15, 21, 27, 33, 42, 48, 54]:
		check(game.build_at("lobby", b, 0).is_ok(), "lobby at %d" % b)
	for b in [6, 39]:
		check(game.build_at("lift", b, -1, 8).is_ok(), "lift at %d" % b)
	for f in range(1, 7):
		for spec: Array in [["cafe", 0], ["apartment", 9], ["office", 21], ["office", 42], ["office", 50]]:
			check(game.build_at(spec[0], spec[1], f).is_ok(), "%s at %d floor %d" % [spec[0], spec[1], f])
	for b in [0, 33, 48]:
		check(game.build_at("cafe", b, -1).is_ok(), "basement café at %d" % b)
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


func _layer() -> SimLayer:
	return game.view.sim_layer


func _to(day: int, seconds_of_day: int) -> void:
	game.run_ticks(game.sim.day_start(day) + seconds_of_day - game.state.clock.seconds)


## In-room painter entries now, by person id.
func _room_entries(alpha: float) -> Dictionary:
	_layer().alpha = alpha
	var out: Dictionary = {}
	for e: Array in _layer()._layout_entries():
		var p: Person = game.sim.people[e[0]]
		if p.state == Person.State.IN_ROOM:
			out[e[0]] = e
	return out


## Samples the painter at frame steps of `per_frame` game seconds for `seconds`; returns
## [largest move between frames (px) of anyone staying in a room, number of moves checked].
func _sweep(per_frame: float, seconds: int) -> Array:
	var worst := 0.0
	var checked := 0
	var bad: Array[String] = []
	var t := 0.0
	var prev := _room_entries(0.0)
	var limit := SimLayer.WALK_PX_PER_TICK * per_frame + 0.5
	while t < seconds:
		var before := game.state.clock.seconds
		var target := t + per_frame
		var whole := int(floor(target)) - int(floor(t))
		if whole > 0:
			game.run_ticks(whole)
		t = target
		var now := _room_entries(fposmod(t, 1.0))
		for pid: int in now:
			if not prev.has(pid):
				continue
			var d: float = ((now[pid] as Array)[1] as Vector2).distance_to((prev[pid] as Array)[1])
			checked += 1
			worst = maxf(worst, d)
			if d > limit and bad.size() < 5:
				bad.append("person %d moved %.1f px at %d (+%d)" % [pid, d, game.state.clock.seconds, game.state.clock.seconds - before])
		prev = now
	check(bad.is_empty(), "nobody in a room moves faster than walking (%.1f px a frame): %s" % [limit, bad])
	return [worst, checked]


## Evening into night into morning, sampled frame by frame as each speed would draw it: walks
## between activities, lying down and getting up never jump. 1× through bedtimes (21:30-22:30),
## 3× on into the night (22:30-01:30), 10× from the early hours through the next day (05:00-20:00).
func test_evening_night_and_morning_are_continuous_at_every_speed() -> void:
	_to(2, 21 * 3600 + 1800)
	for run: Array in [["1x", 3600], ["3x", 3 * 3600]]:
		var res := _sweep(SPEEDS[run[0]], run[1])
		check(int(res[1]) > 1000, "%s: many moves checked (%d)" % [run[0], res[1]])
		print("    %s: largest step between frames %.2f px over %d samples" % [run[0], res[0], res[1]])
	_to(3, 5 * 3600)
	var fast := _sweep(SPEEDS["10x"], 15 * 3600)
	check(int(fast[1]) > 1000, "10x: many moves checked (%d)" % fast[1])
	print("    10x: largest step between frames %.2f px over %d samples" % [fast[0], fast[1]])


## At 02:00 everyone home is asleep and drawn lying: in the double bed (two per flat) or on the
## sofa bed, heads on the pillow end, never standing.
func test_sleepers_lie_in_bed_or_on_the_sofa_bed() -> void:
	_to(3, 2 * 3600)
	var entries := _room_entries(0.0)
	var asleep := 0
	var lying := 0
	for pid: int in entries:
		var p: Person = game.sim.people[pid]
		if p.kind != Person.Kind.RESIDENT:
			continue
		var e: Array = entries[pid]
		check(RoomLighting.asleep(p, game.sim.now()), "resident %d home at 02:00 is asleep" % pid)
		asleep += 1
		if e[7] == null:
			check(false, "resident %d is not lying down" % pid)
			continue
		lying += 1
		var r := game.state.get_room(p.room_id)
		var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width)
		var head: Vector2 = (e[7] as Array)[0] - rect.position
		if p.spot < 2:
			check(head.x > 268 and head.x < 290 and head.y > RoomArt.FLOOR_Y - 24, "resident %d's head is on the pillow (%s)" % [pid, head])
		else:
			check(head.x > 16 and head.x < 40, "resident %d sleeps on the sofa bed (%s)" % [pid, head])
	check(asleep >= 10, "many residents asleep (%d)" % asleep)
	check_eq(lying, asleep, "everyone asleep is drawn lying")
	# Drawn too, when zoomed in on a flat.
	await _look_at(1.5, Vector2(15 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.5))
	check(_layer().drawn_lying > 0, "sleepers drawn lying (%d)" % _layer().drawn_lying)


## Office staff sit typing at their desks, and through the working day some are away on a short
## trip at any moment.
func test_office_staff_type_and_make_short_trips() -> void:
	_to(2, 9 * 3600)
	var away_samples := 0
	var typing_samples := 0
	var trip_people: Dictionary = {}
	for i in 7 * 60:
		game.run_ticks(60)
		for e: Array in _room_entries(0.0).values():
			var p: Person = game.sim.people[e[0]]
			if p.kind != Person.Kind.WORKER:
				continue
			if e[8]:
				typing_samples += 1
			var seg := RoomActivity.for_person(game.sim, game.state, p)
			if seg != null and seg.act != RoomActivity.DESK:
				away_samples += 1
				trip_people[p.id] = true
	check(typing_samples > 1000, "staff type at their desks (%d samples)" % typing_samples)
	check(trip_people.size() >= 20, "many staff made a trip (%d)" % trip_people.size())
	check(away_samples > 0 and away_samples * 8 < typing_samples, "trips are short beside desk work (%d away, %d typing)" % [away_samples, typing_samples])
	await _look_at(1.5, Vector2(46 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.5))
	check(_layer().drawn_typing > 0, "typing drawn (%d)" % _layer().drawn_typing)


## When one part of a lit flat holds only sleepers, it is dimmed and the lit parts are not.
func test_the_sleeping_part_of_a_lit_flat_stays_dark() -> void:
	_to(2, 21 * 3600)
	var found := false
	for i in 6 * 60:
		game.run_ticks(60)
		game.view.refresh_lighting()
		for r: RoomInstance in game.state.rooms():
			if r.type_id != "apartment":
				continue
			var ls: RoomLighting.LightState = game.view.visual(r.id).light
			if not ls.lit or ls.zones == RoomLighting.ALL_ZONES:
				continue
			found = true
			check(game.view.lighting.darkness_of(r.id) > 0.0, "flat %d is partly dimmed" % r.id)
			var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width)
			var spans := RoomActivity.zone_spans(rect.size, null)
			for z in 3:
				var mid := Vector2(rect.position.x + (spans[z].x + spans[z].y) * 0.5, rect.get_center().y)
				var dimmed := false
				for d: Rect2 in game.view.lighting.dark_rects():
					if d.has_point(mid):
						dimmed = true
				check_eq(dimmed, (ls.zones & (1 << z)) == 0, "flat %d zone %d dimmed exactly when unlit" % [r.id, z])
			break
		if found:
			break
	check(found, "a lit flat with a sleeping part occurred")


## A save at night (people asleep, others still up) reloads to exactly the same picture.
func test_a_night_save_reloads_to_the_same_picture() -> void:
	_to(2, 23 * 3600 + 20 * 60)
	var a := _room_entries(0.25)
	var lying := 0
	for e: Array in a.values():
		if e[7] != null:
			lying += 1
	check(lying > 0, "some people lying down (%d)" % lying)
	check(game.save_to_slot(3), "saved")
	check(game.load_from_slot(3), "loaded")
	var b := _room_entries(0.25)
	check_eq(b.size(), a.size(), "the same people drawn")
	var differ := 0
	for pid: int in a:
		if not b.has(pid) or str(a[pid]) != str(b[pid]):
			differ += 1
	check_eq(differ, 0, "everyone drawn the same after reloading (pose, place, covers)")


func _look_at(zoom: float, at: Vector2) -> void:
	game.camera.set_zoom_level(zoom)
	await wait_frames(30)
	game.camera.centre_on(at)
	await wait_frames(3)


## Only people in rooms in view are evaluated by the painter: none with the view away from the
## tower, and zoomed in on one flat, about one evaluation a frame per person in view.
func test_only_people_in_view_are_evaluated() -> void:
	_to(2, 20 * 3600)
	var calls := [0]
	_layer().room_view_probe = func() -> void: calls[0] += 1
	await _look_at(1.0, Vector2(20 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 40.0)) # the sky far above
	calls[0] = 0
	await wait_frames(3)
	check(game.sim.inside_count(game.state.base_at(9, 2).id) >= 0, "the tower is occupied")
	check_eq(calls[0], 0, "view away from the tower: no activity evaluated")
	await _look_at(2.0, Vector2(15 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 1.5))
	calls[0] = 0
	var frames := 3
	await wait_frames(frames)
	var in_view := 0
	var view := _layer()._view_rect().grow(80.0)
	for r: RoomInstance in game.state.rooms():
		if WorldGrid.room_rect(r.bay, r.floor_index, r.width).intersects(view):
			in_view += game.sim.inside_count(r.id)
	var total := 0
	for r: RoomInstance in game.state.rooms():
		total += game.sim.inside_count(r.id)
	check(calls[0] > 0, "zoomed in: people in view evaluated (%d calls)" % calls[0])
	check(calls[0] <= in_view * (frames + 1), "only people in rooms in view (%d calls for %d in view of %d inside, %d frames)" % [calls[0], in_view, total, frames])
	check(in_view < total, "the view really excludes some people (%d of %d)" % [in_view, total])
	_layer().room_view_probe = Callable()
