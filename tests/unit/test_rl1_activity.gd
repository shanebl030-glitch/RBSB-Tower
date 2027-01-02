## RL1 (docs/ROOM-LIFE-INVESTIGATION.md §3; Shano 8080466753, James 8080338494): what people do
## inside their flat or office is a pure function of (person, spot, time), computed in
## presentation. Deterministic, varied sleep and wake times; varied home activity; a plausible
## place for every sleeper; modest office trips; lighting that agrees with what people are doing;
## and no simulation, save or economy change.
## Created By Shane BlackbuRn
extends TestCase

var rules: GameRules
var state: TowerState

## The P2 baseline used by test_room_life and test_p32_lighting: RL1 must not change it.
const BASE_TRANSFERS := 6272
const BASE_TRANSFER_SHA := "3293fa51bf39c3f9a0cb95526820630f3c1a1186150496d8dd351523b982e988"
const DAY := SimClock.SECONDS_PER_DAY
const RESIDENT_ACTS := [RoomActivity.SLEEP, RoomActivity.TV, RoomActivity.KITCHEN, RoomActivity.BEDROOM, RoomActivity.LOUNGE]


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	state = TowerState.new(rules)


## test_p32_lighting's unstaged mixed tower.
func _mixed() -> TowerSim:
	for b in [0, 6, 12, 21, 27, 33, 42, 48, 54]:
		check(state.build("lobby", b, 0).is_ok(), "lobby %d" % b)
	for b in [12, 33, 42]:
		check(state.build("cafe", b, -1).is_ok(), "basement café %d" % b)
	for s in [18, 39]:
		check(state.build("lift", s, -1, 12).is_ok(), "lift %d" % s)
	for f in range(1, 11):
		for spec: Array in [["apartment", 0], ["cafe", 12], ["office", 21], ["office", 29], ["office", 42], ["office", 50]]:
			check(state.build(spec[0], spec[1], f).is_ok(), "%s %d/%d" % [spec[0], spec[1], f])
	return TowerSim.new(state)


func _asleep_window(pid: int, tick: int) -> bool:
	var d := tick / DAY
	for e: int in [d - 1, d]:
		if e < 0:
			continue
		if tick >= e * DAY + RoomLighting.bedtime(pid, e) and tick < (e + 1) * DAY + RoomLighting.wake_time(pid, e + 1):
			return true
	return false


# --- schedule -------------------------------------------------------------------------------------

## Asleep in the activity exactly when the lighting model says so (the same bedtimes and wake
## times), so pose and light can never disagree about who is asleep.
func test_sleep_is_exactly_the_lighting_models_night() -> void:
	var bad := 0
	var sleeping := 0
	var samples := 0
	for pid in range(1, 80):
		for spot in 3:
			var t := DAY + (pid * 977) % 1800
			while t < 4 * DAY:
				var a := RoomActivity.resident(pid, spot, t).act
				var want := _asleep_window(pid, t)
				samples += 1
				if (a == RoomActivity.SLEEP) != want:
					bad += 1
				if want:
					sleeping += 1
				t += 557
	check_eq(bad, 0, "asleep in the activity exactly when RoomLighting says (%d samples)" % samples)
	check(sleeping > samples / 5, "a real share of samples is night (%d of %d)" % [sleeping, samples])


## Segments tile time with no gaps or overlaps, every query inside a segment returns that segment,
## and no place is held for less than MIN_GAP (no flicker at 10×).
func test_segments_tile_time_and_none_is_too_short() -> void:
	var short: Array[String] = []
	var inconsistent := 0
	var segments := 0
	for pid in range(1, 61):
		for spot in 3:
			for studio in [false, true]:
				var seg := RoomActivity.resident(pid, spot, DAY + 3600, studio)
				while seg.start < 4 * DAY:
					segments += 1
					check(seg.stop > seg.start, "segments move forward")
					var mid := seg.start + (seg.stop - seg.start) / 2
					var again := RoomActivity.resident(pid, spot, mid, studio)
					if again.start != seg.start or again.stop != seg.stop or again.act != seg.act:
						inconsistent += 1
					var nxt := RoomActivity.resident(pid, spot, seg.stop, studio)
					if nxt.start != seg.stop:
						inconsistent += 1
					if seg.stop - seg.start < RoomActivity.MIN_GAP and short.size() < 5:
						short.append("pid %d spot %d %s %d-%d" % [pid, spot, RoomActivity.NAMES[seg.act], seg.start, seg.stop])
					seg = nxt
	check(segments > 3000, "many segments (%d)" % segments)
	check_eq(inconsistent, 0, "segments tile time exactly")
	check(short.is_empty(), "no activity is shorter than %d s: %s" % [RoomActivity.MIN_GAP, short])


## Residents do different things at home: across people and through the evening every activity
## occurs; most people do at least two things in an evening; breakfast in the kitchen after
## waking; the double-bed sleepers get ready in the bedroom just before bed.
func test_home_activity_is_varied_and_follows_the_day() -> void:
	var seen: Dictionary = {}
	var varied := 0
	var people := 0
	var breakfast_bad := 0
	var ready_bad := 0
	for pid in range(1, 121):
		var spot := pid % 3
		var d := 1 + pid % 3
		var acts: Dictionary = {}
		var t := d * DAY + 18 * 3600
		var bed := d * DAY + RoomLighting.bedtime(pid, d)
		while t < bed:
			var a := RoomActivity.resident(pid, spot, t).act
			acts[a] = true
			seen[a] = true
			t += 300
		people += 1
		if acts.size() >= 2:
			varied += 1
		var wake := (d + 1) * DAY + RoomLighting.wake_time(pid, d + 1)
		if RoomActivity.resident(pid, spot, wake + 600).act != RoomActivity.KITCHEN:
			breakfast_bad += 1
		if spot < 2 and RoomActivity.resident(pid, spot, bed - 300).act != RoomActivity.BEDROOM:
			ready_bad += 1
	for a: int in [RoomActivity.TV, RoomActivity.KITCHEN, RoomActivity.BEDROOM, RoomActivity.LOUNGE]:
		check(seen.has(a), "%s occurs in the evening" % RoomActivity.NAMES[a])
	check(varied * 10 >= people * 8, "most people do two or more things in an evening (%d of %d)" % [varied, people])
	check_eq(breakfast_bad, 0, "breakfast in the kitchen ten minutes after waking")
	check_eq(ready_bad, 0, "the double-bed sleepers are getting ready in the bedroom before bed")
	# A studio has no separate rooms: awake residents sit on the sofa bed.
	for pid in range(1, 40):
		var a := RoomActivity.resident(pid, pid % 3, DAY + 19 * 3600, true).act
		check(a == RoomActivity.LOUNGE or a == RoomActivity.SLEEP, "studio resident %d lounges or sleeps (%s)" % [pid, RoomActivity.NAMES[a]])


## The third resident sleeps on the sofa bed, so nobody may be watching TV on that sofa while
## anyone could be asleep there (22:00-07:00), whoever lives in the flat.
func test_the_sofa_is_never_watched_while_someone_may_sleep_on_it() -> void:
	var bad: Array[String] = []
	var tv := 0
	for pid in range(1, 200):
		for spot in 2:
			var t := DAY
			while t < 4 * DAY:
				var seg := RoomActivity.resident(pid, spot, t)
				if seg.act == RoomActivity.TV:
					tv += 1
					var tod_a := posmod(seg.start, DAY)
					var len := seg.stop - seg.start
					if tod_a < RoomActivity.TV_FROM or tod_a + len > RoomActivity.TV_UNTIL:
						if bad.size() < 5:
							bad.append("pid %d spot %d TV %d-%d" % [pid, spot, seg.start, seg.stop])
				t = seg.stop
	check(tv > 100, "TV is watched (%d segments)" % tv)
	check(bad.is_empty(), "TV only between 07:00 and 22:00: %s" % [bad])
	check(RoomActivity.TV_UNTIL <= RoomLighting.BED_FROM, "TV ends before the earliest bedtime")
	check(RoomActivity.TV_FROM >= RoomLighting.WAKE_FROM + RoomLighting.WAKE_SPREAD_MIN * 60, "TV starts after the latest wake time")
	for pid in range(1, 100):
		check(RoomActivity.resident(pid, 2, DAY + 19 * 3600).act != RoomActivity.TV, "the sofa-bed sleeper (spot 2) has no seat on the sofa")


## Office staff sit at their desk except for one or two short trips a day (10-16 minutes,
## within working hours).
func test_office_staff_make_one_or_two_short_trips_a_day() -> void:
	var kinds: Dictionary = {}
	for pid in range(1, 150):
		var spot := pid % 6
		var d := 1 + pid % 4
		var trips := 0
		var seg := RoomActivity.worker(pid, spot, d * DAY + 7 * 3600)
		while seg.start < d * DAY + 18 * 3600:
			if seg.act != RoomActivity.DESK:
				trips += 1
				kinds[seg.act] = true
				var len := seg.stop - seg.start
				check(len >= 10 * 60 and len <= 16 * 60, "worker %d trip lasts %d s" % [pid, len])
				var tod := posmod(seg.start, DAY)
				check(tod >= 9 * 3600 + 1800 and tod + len <= 16 * 3600 + 1800, "worker %d trip within working hours (%d)" % [pid, tod])
			seg = RoomActivity.worker(pid, spot, seg.stop)
		check(trips >= 1 and trips <= 2, "worker %d makes %d trips" % [pid, trips])
	for a: int in [RoomActivity.VISIT, RoomActivity.BREAK, RoomActivity.BOARD]:
		check(kinds.has(a), "%s trips occur" % RoomActivity.NAMES[a])


# --- places ---------------------------------------------------------------------------------------

func _apartment_size() -> Vector2:
	return WorldGrid.room_rect(0, 1, rules.get_type("apartment").width_bays).size


## Where each activity is drawn matches the furniture: sleepers lie on the bed (spots 0 and 1)
## or the sofa bed (spot 2); kitchen places in front of the counter; and no two residents of a
## flat ever share a place, whatever each is doing.
func test_resident_places_match_the_furniture_and_are_never_shared() -> void:
	var s := _apartment_size()
	var bed := Rect2(268, RoomArt.FLOOR_Y - 22, 66, 22) # the classic flat's bed and pillow
	var sofa := Rect2(16, RoomArt.FLOOR_Y - 30, 62, 30)
	for spot in 3:
		var p := RoomActivity.place(RoomActivity.SLEEP, spot, "apartment", s, 7, null)
		check_eq(int(p[4]), RoomActivity.POSE_LIE, "spot %d lies down to sleep" % spot)
		var head: Vector2 = p[5]
		var feet := head + Vector2(float(p[6]), 0)
		var where := bed if spot < 2 else sofa
		check(where.has_point(head) and where.grow(2).has_point(feet), "spot %d sleeps on the %s: head %s, feet %s" % [spot, "bed" if spot < 2 else "sofa bed", head, feet])
		check(float(p[6]) >= 36.0, "a full-length sleeper (%.0f px)" % float(p[6]))
	var kitchen := Vector2(160, 256)
	for spot in 3:
		var k: Vector2 = RoomActivity.place(RoomActivity.KITCHEN, spot, "apartment", s, 7, null)[0]
		check(k.x > kitchen.x and k.x < kitchen.y, "spot %d cooks in the kitchen (%.0f)" % [spot, k.x])
	# Never shared: every combination of activities for the three residents.
	for layout: RoomLayout in [null, _retrofitted_flat()]:
		for a0: int in RESIDENT_ACTS:
			for a1: int in RESIDENT_ACTS:
				for a2: int in RESIDENT_ACTS:
					if a2 == RoomActivity.TV:
						continue # spot 2 never watches from the sofa (test above)
					var acts := [a0, a1, a2]
					for i in 3:
						for j in range(i + 1, 3):
							var pi: Array = RoomActivity.place(acts[i], i, "apartment", s, 7, layout)
							var pj: Array = RoomActivity.place(acts[j], j, "apartment", s, 7, layout)
							var gap := (pi[0] as Vector2).distance_to(pj[0])
							if gap < 8.0:
								check(false, "spot %d (%s) and spot %d (%s) share a place (%.1f px)%s" % [i, RoomActivity.NAMES[acts[i]], j, RoomActivity.NAMES[acts[j]], gap, " (retrofitted)" if layout != null else ""])
								return
	check(true, "no shared places")


func _retrofitted_flat() -> RoomLayout:
	var s := _apartment_size()
	var l := RoomLayout.build("apartment", s, [Vector2(150, 182)] as Array[Vector2], 20.0)
	check(l != null and not l.compact, "a flat re-laid around a shaft keeps its three rooms")
	return l


## Office trips go to real places: the meeting room's whiteboard, beside the plant, or a
## colleague's desk; seated work is at the worker's own desk.
func test_office_places() -> void:
	var s := WorldGrid.room_rect(0, 1, rules.get_type("office").width_bays).size
	for seed_value in [3, 4, 11, 12]:
		var desk: Array = RoomActivity.place(RoomActivity.DESK, 2, "office", s, seed_value, null)
		check_eq(desk[0], RoomArt.spot_place("office", s, seed_value, 2)[0], "seated work at the worker's own desk")
		check_eq(int(desk[4]), RoomActivity.POSE_SIT, "seated at the desk")
		var board: Vector2 = RoomActivity.place(RoomActivity.BOARD, 2, "office", s, seed_value, null)[0]
		var meet := RoomActivity.office_meeting_span(s, seed_value)
		check(board.x > meet.x and board.x < meet.y, "the whiteboard is inside the meeting room (%.0f in %s)" % [board.x, meet])
		for spot in 6:
			var v: Vector2 = RoomActivity.place(RoomActivity.VISIT, spot, "office", s, seed_value, null)[0]
			var own: Vector2 = RoomActivity.place(RoomActivity.DESK, spot, "office", s, seed_value, null)[0]
			check(v.distance_to(own) > 20.0, "a visit leaves the worker's own desk")
			check(v.x > 4.0 and v.x < s.x - 4.0, "inside the office")


# --- lighting -------------------------------------------------------------------------------------

## Through a natural day: a flat is lit exactly while someone is home and awake (unchanged), the TV
## is on exactly while someone is watching it, and each part of the flat (living room, kitchen,
## bedroom) is lit while someone awake is there, or while the flat is lit and nobody sleeps there.
## The bedside lamp shines only while someone is up in the bedroom.
func test_flat_lighting_agrees_with_activity() -> void:
	var sim := _mixed()
	sim.run(sim.day_start(2) - sim.now())
	var counts := {"tv": 0, "bedroom_dark_while_lit": 0, "living_dark_while_lit": 0, "bedside": 0}
	for step in DAY / 120:
		sim.run(120)
		for r: RoomInstance in state.rooms():
			if r.type_id != "apartment":
				continue
			var ls := RoomLighting.room_state(sim, state, r)
			var awake_any := false
			var tv := false
			var awake_in := [false, false, false]
			var asleep_in := [false, false, false]
			var up_in_bedroom := false
			var holders: Dictionary = sim.spot_holders().get(r.id, {})
			for spot: int in holders:
				var p: Person = sim.people[holders[spot]]
				var seg := RoomActivity.resident(p.id, spot, sim.now())
				var z := RoomActivity.zone(seg.act, spot)
				if RoomLighting.asleep(p, sim.now()):
					asleep_in[z] = true
				else:
					awake_any = true
					awake_in[z] = true
					tv = tv or seg.act == RoomActivity.TV
					up_in_bedroom = up_in_bedroom or seg.act == RoomActivity.BEDROOM
			check_eq(ls.lit, awake_any, "flat %d lit exactly while someone is home and awake" % r.id)
			check_eq((ls.screens & 1) != 0, tv, "flat %d TV on exactly while someone watches" % r.id)
			for z in 3:
				var want: bool = awake_any and (awake_in[z] or not asleep_in[z])
				check_eq((ls.zones & (1 << z)) != 0, want, "flat %d zone %d lighting" % [r.id, z])
			check_eq((ls.lamps & RoomLighting.LAMP_BEDSIDE) != 0, up_in_bedroom, "flat %d bedside lamp" % r.id)
			check_eq((ls.lamps & RoomLighting.LAMP_FLOOR) != 0, (ls.zones & 1) != 0, "flat %d floor lamp follows the living room" % r.id)
			if tv:
				counts["tv"] += 1
			if ls.lit and (ls.zones & 4) == 0:
				counts["bedroom_dark_while_lit"] += 1
			if ls.lit and (ls.zones & 1) == 0:
				counts["living_dark_while_lit"] += 1
			if up_in_bedroom:
				counts["bedside"] += 1
	for k: String in counts:
		check(int(counts[k]) > 0, "the day included %s (%d)" % [k, counts[k]])


# --- neutrality and determinism -------------------------------------------------------------------

## Querying every person's activity and every room's lighting throughout changes nothing: the same
## lift transfers as P2, the same final state and save, no save format change.
func test_rl1_changes_no_behaviour_or_save() -> void:
	var sim := _mixed()
	sim.founder_visits = false # the recorded P2 baseline predates the founder (F1)
	sim.load_aware_lifts = false # and B3.2's load-aware lift choice: classic dispatch, as recorded
	sim.office_lunches = false # and L1's lunch breaks
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	var n := [0]
	sim.transferred.connect(func(pid: int, car: int, fl: int, on: bool, t: int) -> void:
		n[0] += 1
		h.update(("%d,%d,%d,%s,%d;" % [pid, car, fl, on, t]).to_utf8_buffer()))
	var queries := 0
	while sim.now() < sim.day_start(3):
		sim.run(mini(600, sim.day_start(3) - sim.now()))
		for p: Person in sim.people.values():
			if RoomActivity.for_person(sim, state, p) != null:
				queries += 1
		for r: RoomInstance in state.rooms():
			RoomLighting.room_state(sim, state, r)
	check(queries > 10000, "activities were queried throughout (%d)" % queries)
	check_eq(n[0], BASE_TRANSFERS, "same number of lift transfers as P2")
	check_eq(h.finish().hex_encode(), BASE_TRANSFER_SHA, "every lift transfer identical to P2")
	var snap := JSON.stringify(sim.snapshot())
	var save := SaveCodec.encode(state, 1, sim)
	before_each()
	var plain := _mixed()
	plain.founder_visits = false
	plain.load_aware_lifts = false
	plain.office_lunches = false
	plain.run(plain.day_start(3) - plain.now())
	check_eq(JSON.stringify(plain.snapshot()).sha256_text(), snap.sha256_text(), "identical simulation state with or without RL1")
	check_eq(SaveCodec.encode(state, 1, plain).sha256_text(), save.sha256_text(), "identical save")
	# RL1 added no save format: 10 is F1's founder and names record, 11 B3.2's lift re-choices.
	check_eq(SaveCodec.IDENTITY_VERSION, 10, "no save format change for RL1 (format 10 is F1's founder and names record)")
	check_eq(SaveCodec.SCHEMA_VERSION, 19, "and the newest is the hotfix's format 19 (closed-café takings), not RL1's")


## A save made at night reloads to exactly the same activities for everyone.
func test_activities_survive_save_and_load_exactly() -> void:
	var sim := _mixed()
	sim.run(sim.day_start(2) + 23 * 3600 + 17 * 60 - sim.now())
	var before: Dictionary = {}
	for p: Person in sim.people.values():
		var seg: RoomActivity.Segment = RoomActivity.for_person(sim, state, p)
		if seg != null:
			before[p.id] = [seg.act, seg.start, seg.stop]
	check(before.size() >= 20, "residents at home (%d)" % before.size())
	var loaded := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
	if not check(loaded.ok, "loads: %s" % loaded.error):
		return
	var after: Dictionary = {}
	for p: Person in loaded.sim.people.values():
		var seg: RoomActivity.Segment = RoomActivity.for_person(loaded.sim, loaded.state, p)
		if seg != null:
			after[p.id] = [seg.act, seg.start, seg.stop]
	check_eq(after, before, "the same activities after reloading")
	var acts: Dictionary = {}
	for v: Array in before.values():
		acts[v[0]] = true
	check(acts.has(RoomActivity.SLEEP) and acts.size() >= 2, "a real mix at 23:17: %s" % [acts.keys()])


## The painter asks, every frame, for each drawn person's current, previous and next segment,
## and whether their flat is a studio. Once asked, none of that is worked out again until time or
## the structure moves on (a frame-cost regression found by the before/after benchmark).
func test_per_frame_lookups_are_cached() -> void:
	var sim := _mixed()
	sim.stage_full_occupancy()
	for hour in [10, 21]: # staff at work; residents home
		sim.run(sim.day_start(2) + hour * 3600 - sim.now())
		var people: Array[Person] = []
		for p: Person in sim.people.values():
			if RoomActivity.for_person(sim, state, p) != null:
				people.append(p)
		check(people.size() > 20, "%02d:00: people in flats and offices (%d)" % [hour, people.size()])
		var ask := func() -> void:
			for p: Person in people:
				var seg := RoomActivity.for_person(sim, state, p)
				var studio := RoomActivity.is_studio(state, state.get_room(p.room_id))
				if p.kind == Person.Kind.RESIDENT:
					RoomActivity.resident(p.id, p.spot, seg.start - 1, studio)
					RoomActivity.resident(p.id, p.spot, seg.stop, studio)
				else:
					RoomActivity.worker(p.id, p.spot, seg.start - 1)
					RoomActivity.worker(p.id, p.spot, seg.stop)
		ask.call()
		var computed := RoomActivity.computed
		var builds := RoomActivity.studio_checks
		for frame in 30:
			ask.call()
		check_eq(RoomActivity.computed - computed, 0, "%02d:00: no segment worked out again over 30 frames" % hour)
		check_eq(RoomActivity.studio_checks - builds, 0, "%02d:00: no room layout rebuilt to tell a studio" % hour)
	# A structure change is seen at once: the answer is worked out again after any build.
	var flat := state.room_at(0, 3)
	check(not RoomActivity.is_studio(state, flat), "the plain flat is not a studio")
	check(state.build("apartment", 0, 11).is_ok(), "a change to the structure")
	var builds := RoomActivity.studio_checks
	RoomActivity.is_studio(state, flat)
	check_eq(RoomActivity.studio_checks - builds, 1, "the studio answer is refreshed after a build")
