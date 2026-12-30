## P3.1 in the real game scene with natural occupancy (no staging): everyone in a room is drawn
## there, once, at their own spot when settled; coming in and setting off are continuous walks
## between the door point and the spot; a save made mid-walk reloads to the same picture; and
## zoomed out, each room shows an exact "N inside" that matches the inspector.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_room_saves")
var SETTINGS := TestCase.scratch("it_room_settings.cfg")
var game: GameController

const SUBSTEPS := 4
## Largest move between samples (quarter ticks) in world pixels, as for P2 (walking is 0.8).
const MAX_STEP_PX := 6.0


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


func _layout(alpha: float) -> Dictionary:
	_layer().alpha = alpha
	return _layer().people_layout()


## Where a settled person is drawn: their spot (cafés), or the place of what they are doing now
## in a flat or office (RL1, RoomActivity).
func _spot_world(p: Person) -> Vector2:
	if p.kind == Person.Kind.FOUNDER and p.spot < 0:
		# M1: outside cafés the founder holds no spot and stands at his point.
		return Vector2(_layer().x_to_world(p.x), _layer().floor_surface_y(p.floor))
	var r := game.state.get_room(game.sim.place_of(p)) # (L1: a worker at lunch is in the café)
	var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width)
	var seg := RoomActivity.for_person(game.sim, game.state, p)
	if seg != null:
		return rect.position + (RoomActivity.place(seg.act, p.spot, r.type_id, rect.size, TowerView.seed_for(r), null)[0] as Vector2)
	return rect.position + (RoomArt.spot_place(r.type_id, rect.size, TowerView.seed_for(r), p.spot)[0] as Vector2)


## Not walking: in the room a while, not about to leave, and (RL1) not changing activity.
func _at_rest(p: Person) -> bool:
	var now := game.sim.now()
	if not ((p.room_since < 0 or now - p.room_since > 200) and p.next_tick - now > 200):
		return false
	var seg := RoomActivity.for_person(game.sim, game.state, p)
	return seg == null or (now - seg.start > 200 and seg.stop - now > 200)


## Every minute from 06:00 to midnight: the people drawn in rooms are exactly those IN_ROOM, each
## by one painter entry; anyone settled (not walking in or about to leave) is at their spot.
func test_rooms_show_exactly_who_is_inside_all_day() -> void:
	var sim := game.sim
	game.run_ticks(sim.day_start(2) + 6 * 3600 - game.state.clock.seconds)
	var bad: Array[String] = []
	var settled := 0
	var most_in_rooms := 0
	while game.state.clock.seconds < sim.day_start(3):
		game.run_ticks(60)
		_layer().alpha = 0.0
		var entries := _layer()._layout_entries()
		var seen: Dictionary = {}
		for e: Array in entries:
			if seen.has(e[0]):
				bad.append("person %d has two painter entries" % e[0])
			seen[e[0]] = e[1]
		var in_rooms := 0
		for p: Person in sim.people.values():
			if p.state != Person.State.IN_ROOM:
				continue
			in_rooms += 1
			if not seen.has(p.id):
				bad.append("t=%d person %d is in room %d but not drawn" % [sim.now(), p.id, p.room_id])
				continue
			if _at_rest(p):
				settled += 1
				if (seen[p.id] as Vector2).distance_to(_spot_world(p)) > 0.001:
					bad.append("t=%d person %d settled but not at their spot" % [sim.now(), p.id])
		most_in_rooms = maxi(most_in_rooms, in_rooms)
		if bad.size() > 5:
			break
	check(bad.is_empty(), "rooms show who is inside: %s" % [bad.slice(0, 5)])
	check(most_in_rooms >= 60, "many people in rooms at once (%d)" % most_in_rooms)
	check(settled > 5000, "settled people checked at their spots (%d)" % settled)


## Through the morning arrivals and the lunch hour, four samples a tick: nobody drawn in or
## around a room jumps, including on the tick they come in or set off.
func test_coming_in_and_setting_off_are_continuous() -> void:
	var sim := game.sim
	game.run_ticks(sim.day_start(2) + 7 * 3600 + 1800 - game.state.clock.seconds)
	var prev := _layout(0.0)
	var prev_state: Dictionary = {}
	for p: Person in sim.people.values():
		prev_state[p.id] = p.state
	var jumps: Array[String] = []
	var worst := 0.0
	var entered := 0
	var left := 0
	var mid_walk := 0
	for t in 6 * 3600:
		for k in range(1, SUBSTEPS + 1):
			if k == SUBSTEPS:
				game.run_ticks(1)
			var now := _layout(0.0 if k == SUBSTEPS else float(k) / SUBSTEPS)
			for pid: int in now:
				if not prev.has(pid):
					continue
				var p: Person = sim.people.get(pid)
				var dist: float = (now[pid] as Vector2).distance_to(prev[pid])
				if p != null and (p.state == Person.State.IN_ROOM or prev_state.get(pid, -1) == Person.State.IN_ROOM):
					worst = maxf(worst, dist)
					if dist > MAX_STEP_PX and jumps.size() < 6:
						jumps.append("person %d moved %.1f px at tick %d (%s, was %s)" % [pid, dist, sim.now(), Person.State.keys()[p.state], Person.State.keys()[prev_state.get(pid, 0)]])
			prev = now
		for p: Person in sim.people.values():
			var was: int = prev_state.get(p.id, -1)
			if p.state == Person.State.IN_ROOM and was != Person.State.IN_ROOM and was != -1:
				entered += 1
			elif was == Person.State.IN_ROOM and p.state != Person.State.IN_ROOM:
				left += 1
			if p.state == Person.State.IN_ROOM and p.room_since >= 0 and sim.now() - p.room_since < 10:
				mid_walk += 1
			prev_state[p.id] = p.state
	check(jumps.is_empty(), "nobody in or around a room moves more than %.0f px between samples: %s" % [MAX_STEP_PX, jumps])
	check(entered >= 100 and left >= 50, "people came in (%d) and set off (%d)" % [entered, left])
	check(mid_walk > 0, "walks inside rooms were sampled")
	print("    rooms: %d came in, %d set off, largest step %.1f px" % [entered, left, worst])


## A save made while someone is walking to their spot reloads to the same picture; paused, the
## picture stands still.
func test_a_mid_walk_save_reloads_to_the_same_picture() -> void:
	var sim := game.sim
	game.run_ticks(sim.day_start(2) + 8 * 3600 - game.state.clock.seconds)
	var walker: Person = null
	for i in 3600:
		game.run_ticks(1)
		for p: Person in sim.people.values():
			if p.state == Person.State.IN_ROOM and p.room_since >= 0 and sim.now() - p.room_since == 5 and p.next_tick - sim.now() > 100:
				walker = p
				break
		if walker != null:
			break
	if not check(walker != null, "someone walking to their spot"):
		return
	var a := _layout(0.5)
	check((a[walker.id] as Vector2).distance_to(_spot_world(walker)) > 1.0, "they are still on their way")
	await wait_frames(10)
	check_eq(_layout(0.5), a, "paused, the picture stands still")
	check(game.save_to_slot(3), "saved mid-walk")
	check(game.load_from_slot(3), "loaded")
	var b := _layout(0.5)
	check_eq(b.size(), a.size(), "the same people drawn after reloading")
	var moved := 0
	for pid: int in a:
		if not b.has(pid) or (a[pid] as Vector2).distance_to(b[pid]) > 0.001:
			moved += 1
	check_eq(moved, 0, "everyone drawn in the same place after reloading")


## Zoomed out (figures too small to read): every room with people shows "N inside", the badges
## add up to everyone inside the rooms in view, and the inspector says the same per room.
func test_zoomed_out_rooms_show_the_inspector_count() -> void:
	var sim := game.sim
	game.run_ticks(sim.day_start(2) + 12 * 3600 + 15 * 60 - game.state.clock.seconds)
	game.camera.set_zoom_level(0.01)
	game.camera.position = Vector2(29 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 3.0)
	await wait_frames(30)
	var layer := _layer()
	check(layer.screen_scale() < SimLayer.DETAIL_ZOOM, "zoomed out (%.2f)" % layer.screen_scale())
	var view := layer._view_rect().grow(80.0)
	var expect := 0
	var rooms_with_people := 0
	for r: RoomInstance in game.state.rooms():
		var n := sim.inside_count(r.id)
		var t := game.rules.get_type(r.type_id)
		if t.occupants > 0 or t.capacity > 0:
			check(RoomStatus.describe(sim, r).contains("Inside now: %d" % n), "inspector for room %d says %d inside" % [r.id, n])
		if n > 0 and WorldGrid.room_rect(r.bay, r.floor_index, r.width).intersects(view):
			expect += n
			rooms_with_people += 1
	check(rooms_with_people >= 10, "many rooms occupied at lunchtime (%d)" % rooms_with_people)
	check_eq(layer.inside_badge_total, expect, "the room badges add up to everyone inside the rooms in view")
	var counted := 0
	for p: Person in sim.people.values():
		if p.state == Person.State.IN_ROOM:
			counted += 1
	var total := 0
	for r: RoomInstance in game.state.rooms():
		total += sim.inside_count(r.id)
	check_eq(total, counted, "inside counts cover everyone in a room")
	game.camera.set_zoom_level(1.0)
	game.camera.zoom = Vector2.ONE
	await wait_frames(30)
	check_eq(layer.inside_badge_total, 0, "no room badges at close zoom, where everyone is drawn")
	check(layer.drawn_in_rooms > 0, "people drawn in rooms at close zoom (%d)" % layer.drawn_in_rooms)
