## RL1 (docs/ROOM-LIFE-INVESTIGATION.md §3, approved by Shano in PR #3, 8080466753): what people do
## inside their flat or office, as a pure function of (person id, spot, time).
##
## Presentation only, like RoomLighting.asleep: there is no simulation state, no save field and no
## tick work. The simulation decides who is in which room and when they arrive and leave; this
## decides where in the room they are drawn and in what pose. Reloading a save therefore gives
## exactly the same picture, and the simulation (routing, lifts, money) cannot change.
##
## Residents:
## - asleep exactly when RoomLighting.asleep says (the same per-person, per-day bedtimes and
##   wake times), in the double bed (spots 0 and 1) or on the sofa bed (spot 2);
## - before bed the two bed sleepers get ready in the bedroom; after waking, everyone has
##   breakfast in the kitchen;
## - otherwise their time is cut into blocks of 20-40 game minutes (per person) and each block is
##   TV on the sofa, the kitchen, the bedroom or standing about the living room, weighted by the
##   time of day;
## - TV is only watched between 07:00 and 22:00, so nobody sits on the sofa while someone may be
##   asleep on it;
## - no place is held for less than MIN_GAP (10 game minutes), so nothing flickers at 10×.
## Office staff work at their desk, with one or two short trips a day (10-16 minutes): to a
## colleague's desk, a break by the plant, or the meeting room's whiteboard.
## Created By Shane BlackbuRn
class_name RoomActivity
extends RefCounted

const SLEEP := 1
const TV := 2
const KITCHEN := 3
const BEDROOM := 4
const LOUNGE := 5
const DESK := 10
const VISIT := 11
const BREAK := 12
const BOARD := 13
const NAMES := {SLEEP: "sleep", TV: "TV", KITCHEN: "kitchen", BEDROOM: "bedroom", LOUNGE: "lounge",
		DESK: "desk", VISIT: "visit", BREAK: "break", BOARD: "whiteboard"}

const POSE_STAND := 0
const POSE_SIT := 1
const POSE_LIE := 2

## Parts of a flat, for lighting (RoomLighting zones).
const ZONE_LIVING := 0
const ZONE_KITCHEN := 1
const ZONE_BEDROOM := 2

const DAY := SimClock.SECONDS_PER_DAY
## Home time blocks: 20-40 game minutes, fixed per person.
const BLOCK_MIN := 20 * 60
const BLOCK_SPREAD_MIN := 21
## No place is held for less than this (block boundaries too close to a bedtime, a wake time or
## the end of breakfast are dropped).
const MIN_GAP := 10 * 60
## Getting ready in the bedroom: the last 12-20 minutes before bed (spots 0 and 1).
const READY_MIN := 12 * 60
const READY_SPREAD_MIN := 9
## Breakfast in the kitchen: the first 20-35 minutes after waking.
const BREAKFAST_MIN := 20 * 60
const BREAKFAST_SPREAD_MIN := 16
## TV hours: after the latest wake time, before the earliest bedtime.
const TV_FROM := 7 * 3600
const TV_UNTIL := 22 * 3600
## Office trips: 10-16 minutes; the first starts 09:30-12:00, a second (some days) 13:30-16:00.
const TRIP_MIN := 10 * 60
const TRIP_SPREAD_MIN := 7
const TRIP_A_FROM := 9 * 3600 + 1800
const TRIP_B_FROM := 13 * 3600 + 1800
const TRIP_WINDOW_MIN := 150

## A classic (not re-laid) flat's furniture units: centre x (the units are drawn the same way in
## re-laid flats, RoomArt._apartment_covered, centred on their RoomLayout item).
const CLASSIC_UNITS := {"living": 82.0, "kitchen": 204.0, "bedroom": 315.0}
## Bed and sofa geometry, unit-local (RoomArt).
## Stage 2: from the furniture surfaces (FurnitureAnchors), so a sitter or sleeper lands on what is drawn.
const BED_SEAT_H := FurnitureAnchors.BED_TOP - 2.0 # sitting on the bed's edge presses into the mattress
const SOFA_LIE_Y := -(FurnitureAnchors.SOFA_SEAT_TOP + FurnitureAnchors.LIE_HEAD_ABOVE) # head on the sofa (bed)


class Segment:
	var act: int = 0
	## When the activity began (a walk to its place starts then) and when it ends.
	var start: int = 0
	var stop: int = 0

	func _init(p_act: int = 0, p_start: int = 0, p_stop: int = 0) -> void:
		act = p_act
		start = p_start
		stop = p_stop


static func _h(a: int, b: int, c: int) -> int:
	return TowerSim.hash3(a, b, c)


# --- residents ------------------------------------------------------------------------------------

## The fixed parts of a resident's nights around day `d`: [start, stop, act], in time order.
static func _specials(pid: int, spot: int, d: int, studio: bool) -> Array:
	var out: Array = []
	for e in range(d - 2, d + 2):
		if e < 0:
			continue
		var bed := e * DAY + RoomLighting.bedtime(pid, e)
		var wake := (e + 1) * DAY + RoomLighting.wake_time(pid, e + 1)
		if spot < 2 and not studio:
			out.append([bed - READY_MIN - (_h(pid, e, 31) % READY_SPREAD_MIN) * 60, bed, BEDROOM])
		out.append([bed, wake, SLEEP])
		if not studio:
			out.append([wake, wake + BREAKFAST_MIN + (_h(pid, e + 1, 32) % BREAKFAST_SPREAD_MIN) * 60, KITCHEN])
	return out


## What resident `pid` (holding place `spot` in their flat) is doing at `tick`, if home then.
## `studio`: the flat is the compact studio of a re-laid flat (one sofa bed, no separate rooms).
static func resident(pid: int, spot: int, tick: int, studio: bool = false) -> Segment:
	var key := pid * 16 + spot * 2 + (1 if studio else 0)
	var hit := _recall(key, tick)
	if hit != null:
		return hit
	var seg := _resident(pid, spot, tick, studio)
	_remember(key, seg)
	return seg


## The last MEMO_RING segments worked out per person (a pure function's results). The painter asks
## every frame for the current, previous and next segment, so all three must fit; segments last
## 10+ minutes, so the lighting and the painter almost always hit. Bounded.
const MEMO_RING := 4
static var _memo: Dictionary = {}
## Segments worked out (not recalled): tests use it to check the per-frame path is cached.
static var computed: int = 0


static func _recall(key: int, tick: int) -> Segment:
	var ring: Variant = _memo.get(key)
	if ring == null:
		return null
	for seg: Segment in (ring as Array):
		if tick >= seg.start and tick < seg.stop:
			return seg
	return null


static func _remember(key: int, seg: Segment) -> void:
	computed += 1
	if _memo.size() > 100000:
		_memo.clear()
	var ring: Variant = _memo.get(key)
	if ring == null:
		_memo[key] = [seg]
		return
	var a := ring as Array
	if a.size() >= MEMO_RING:
		a.pop_front()
	a.append(seg)


## Whether a flat is a studio (re-laid compact around a shaft): its resident lounges and sleeps in
## one room. Cached per room against the structure (state and layout revision), because the
## painter and the lighting ask every frame and building a RoomLayout is not cheap.
static var _studio_cache: Dictionary = {}
## Room layouts built to answer is_studio (tests).
static var studio_checks: int = 0


static func is_studio(state: TowerState, room: RoomInstance) -> bool:
	if room == null or room.type_id != "apartment":
		return false
	var sid := state.get_instance_id()
	var hit: Variant = _studio_cache.get(room.id)
	if hit != null:
		var h := hit as Array
		if h[1] == state.layout_revision and h[0] == sid and h[2] == room.bay and h[3] == room.floor_index and h[4] == room.width:
			return h[5]
	if _studio_cache.size() > 16384:
		_studio_cache.clear()
	studio_checks += 1
	var lay := RoomLayout.for_room(state, room)
	var studio := lay != null and lay.compact
	_studio_cache[room.id] = [sid, state.layout_revision, room.bay, room.floor_index, room.width, studio]
	return studio


static func _resident(pid: int, spot: int, tick: int, studio: bool) -> Segment:
	var d := floori(float(tick) / DAY)
	var f0: int = -(1 << 40)
	var f1: int = 1 << 40
	for iv: Array in _specials(pid, spot, d, studio):
		var a: int = iv[0]
		var b: int = iv[1]
		if tick >= a and tick < b:
			return Segment.new(iv[2], a, b)
		if b <= tick:
			f0 = maxi(f0, b)
		elif a > tick:
			f1 = mini(f1, a)
	# A free stretch [f0, f1): blocks on the person's own grid, ignoring grid lines within
	# MIN_GAP of either end.
	var length := BLOCK_MIN + (_h(pid, spot, 11) % BLOCK_SPREAD_MIN) * 60
	var off := _h(pid, spot, 12) % length
	var lo := f0 + MIN_GAP
	var hi := f1 - MIN_GAP
	var k := floori(float(tick + off) / length)
	var start := f0
	var g := k * length - off
	if g > hi:
		g = floori(float(hi + off) / length) * length - off
	if g >= lo and g <= tick:
		start = g
	var stop := f1
	var n := (k + 1) * length - off
	if n < lo:
		n = ceili(float(lo + off) / length) * length - off
	if n <= hi:
		stop = n
	return Segment.new(_choose(pid, spot, start, stop, length, off, studio), start, stop)


static func _choose(pid: int, spot: int, start: int, stop: int, length: int, off: int, studio: bool) -> int:
	if studio:
		return LOUNGE
	var mid := start + (stop - start) / 2
	var k := floori(float(mid + off) / length)
	var tod := posmod(mid, DAY)
	var day_start := floori(float(start) / DAY) * DAY
	var tv_ok := spot < 2 and start - day_start >= TV_FROM and stop - day_start <= TV_UNTIL
	var dinner := tod >= 17 * 3600 + 1800 and tod < 20 * 3600
	var evening := tod >= 17 * 3600
	# Weights: TV, kitchen, bedroom, lounge.
	var w: Array[int] = [0, 0, 0, 0]
	if spot < 2:
		w = [5 if evening else 2, 4 if dinner else 2, 1, 2]
	else:
		w = [0, 4 if dinner else 2, 1, 4]
	if not tv_ok:
		w[0] = 0
	var total := w[0] + w[1] + w[2] + w[3]
	var r := _h(pid, k, 13 + spot) % total
	var acts := [TV, KITCHEN, BEDROOM, LOUNGE]
	for i in 4:
		if r < w[i]:
			return acts[i]
		r -= w[i]
	return LOUNGE


# --- office staff ---------------------------------------------------------------------------------

## The trips of worker `pid` on day `d`: [start, stop, act].
static func _trips(pid: int, d: int) -> Array:
	var out: Array = []
	var n := 1 + _h(pid, d, 21) % 2
	for i in n:
		var from := TRIP_A_FROM if i == 0 else TRIP_B_FROM
		var a := d * DAY + from + (_h(pid, d, 22 + i) % TRIP_WINDOW_MIN) * 60
		var b := a + TRIP_MIN + (_h(pid, d, 24 + i) % TRIP_SPREAD_MIN) * 60
		out.append([a, b, [VISIT, BREAK, BOARD][_h(pid, d, 26 + i) % 3]])
	return out


## What office worker `pid` (at desk `spot`) is doing at `tick`, if at work then.
static func worker(pid: int, spot: int, tick: int) -> Segment:
	var key := -(pid * 8 + spot) - 1
	var hit := _recall(key, tick)
	if hit != null:
		return hit
	var seg := _worker(pid, spot, tick)
	_remember(key, seg)
	return seg


static func _worker(pid: int, spot: int, tick: int) -> Segment:
	var d := floori(float(tick) / DAY)
	var prev_end: int = -(1 << 40)
	var next_start: int = 1 << 40
	for e in range(d - 1, d + 2):
		for iv: Array in _trips(pid, e):
			var a: int = iv[0]
			var b: int = iv[1]
			if tick >= a and tick < b:
				return Segment.new(iv[2], a, b)
			if b <= tick:
				prev_end = maxi(prev_end, b)
			elif a > tick:
				next_start = mini(next_start, a)
	return Segment.new(DESK, prev_end, next_start)


# --- people in the simulation ---------------------------------------------------------------------

## The activity of person `p` now: null unless they are in their flat or office.
static func for_person(sim: TowerSim, state: TowerState, p: Person) -> Segment:
	if p.state != Person.State.IN_ROOM or p.spot < 0:
		return null
	var r := state.get_room(sim.place_of(p)) # (L1: a worker at lunch is in the café)
	if r == null:
		return null
	match r.type_id:
		"apartment":
			if p.kind != Person.Kind.RESIDENT:
				return null
			return resident(p.id, p.spot, sim.now(), is_studio(state, r))
		"office":
			if p.kind != Person.Kind.WORKER:
				return null
			return worker(p.id, p.spot, sim.now())
	return null


## The part of a flat an activity is in (lighting).
static func zone(act: int, spot: int) -> int:
	match act:
		SLEEP:
			return ZONE_BEDROOM if spot < 2 else ZONE_LIVING
		KITCHEN:
			return ZONE_KITCHEN
		BEDROOM:
			return ZONE_BEDROOM
	return ZONE_LIVING


## The x spans (room-local) of a flat's living room, kitchen and bedroom; empty for a studio.
static func zone_spans(s: Vector2, layout: RoomLayout) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if layout == null:
		var bay := WorldGrid.BAY_W
		out.assign([Vector2(0, bay * 5.0), Vector2(bay * 5.0, bay * 8.0), Vector2(bay * 8.0, s.x)])
		return out
	if layout.compact:
		return out
	for kind: String in ["living", "kitchen", "bedroom"]:
		var it := layout.find(kind, 0)
		if it == null:
			out.clear()
			return out
		var u := layout.usable(it.stretch)
		var a := u.x - RoomLayout.MARGIN
		var b := u.y + RoomLayout.MARGIN
		for o: RoomLayout.Item in layout.items:
			if o == it or o.stretch != it.stretch:
				continue
			if o.x < it.x:
				a = maxf(a, (o.x + o.nominal * o.scale * 0.5 + it.x - it.nominal * it.scale * 0.5) * 0.5)
			else:
				b = minf(b, (it.x + it.nominal * it.scale * 0.5 + o.x - o.nominal * o.scale * 0.5) * 0.5)
		out.append(Vector2(a, b))
	return out


# --- places ---------------------------------------------------------------------------------------

## Where activity `act` of the person at `spot` is drawn, room-local:
## [feet, facing, seat height, shade, pose, head (lying), length (lying), blanket (lying)].
## The feet are where they walk to (and stand, sit or lie from); a lying figure is drawn from
## its head along `length` px in +x.
static func place(act: int, spot: int, type_id: String, s: Vector2, seed_value: int, layout: RoomLayout) -> Array:
	match type_id:
		"apartment":
			return _home_place(act, spot, s, seed_value, layout)
		"office":
			return _office_place(act, spot, s, seed_value, layout)
	var sp := RoomArt.spot_place(type_id, s, seed_value, spot, layout)
	return _with_pose(sp, POSE_SIT if float(sp[2]) > 0.0 else POSE_STAND)


static func _with_pose(sp: Array, pose: int, head := Vector2.ZERO, length := 0.0, blanket := false) -> Array:
	return [sp[0], sp[1], sp[2], sp[3], pose, head, length, blanket]


## Unit-local places in a flat: [x, y offset, facing, pose, seat height, shade].
const HOME_PLACES := {
	TV: [["living", -48.0, 0.0, 1.0, POSE_SIT, RoomArt.SOFA_SEAT_H, 1.0], ["living", -22.0, 0.0, 1.0, POSE_SIT, RoomArt.SOFA_SEAT_H, 1.0]],
	LOUNGE: [["living", 14.0, 0.0, -1.0, POSE_STAND, 0.0, 1.0], ["living", -62.0, 0.0, 1.0, POSE_STAND, 0.0, 1.0],
			["living", -4.0, 0.0, -1.0, POSE_STAND, 0.0, 1.0]],
	KITCHEN: [["kitchen", -30.0, 0.0, -1.0, POSE_STAND, 0.0, 1.0], ["kitchen", 12.0, 0.0, 1.0, POSE_STAND, 0.0, 1.0],
			["kitchen", -12.0, 0.0, -1.0, POSE_STAND, 0.0, 1.0]],
	BEDROOM: [["bedroom", 44.0, 0.0, 1.0, POSE_STAND, 0.0, 1.0], ["bedroom", 2.0, 0.0, 1.0, POSE_SIT, BED_SEAT_H, 1.0],
			["bedroom", 24.0, 0.0, 1.0, POSE_STAND, 0.0, 1.0]],
	SLEEP: [["bedroom", -12.0, 0.0, 1.0, POSE_LIE, BED_SEAT_H, 1.0], ["bedroom", 6.0, -2.0, 1.0, POSE_LIE, BED_SEAT_H, 0.85],
			["living", -35.0, 0.0, 1.0, POSE_LIE, RoomArt.SOFA_SEAT_H, 1.0]],
}
## Lying sleepers, unit-local: [head x, head height above the surface they lie on, length]. Stage 2: the head
## height is measured from the bed's mattress (places 0 and 1; the partner at place 1 lies a little further back,
## 2 px higher) or the sofa's cushion (place 2), unscaled, so the covers rest on it in a re-laid flat too.
const SLEEPERS := [[-38.0, FurnitureAnchors.LIE_HEAD_ABOVE, 52.0], [-35.0, FurnitureAnchors.LIE_HEAD_ABOVE + 2.0, 50.0],
		[-60.0, FurnitureAnchors.LIE_HEAD_ABOVE, 52.0]]


static func _unit(kind: String, layout: RoomLayout) -> Vector2:
	if layout == null:
		return Vector2(CLASSIC_UNITS[kind], 1.0)
	var it := layout.find(kind, 0)
	return Vector2(it.x, it.scale) if it != null else Vector2(-1.0, 0.0)


static func _home_place(act: int, spot: int, s: Vector2, seed_value: int, layout: RoomLayout) -> Array:
	spot = clampi(spot, 0, 2)
	if layout != null and layout.compact:
		var sp := layout.spot(spot)
		if act != SLEEP:
			return _with_pose(sp, POSE_SIT)
		var u := layout.usable(layout.compact_stretch)
		var pitch := (u.y - u.x) / 3.0
		var length := clampf(pitch - 4.0, 20.0, 44.0)
		var foot: Vector2 = sp[0]
		# Stage 2: on the sofa bed from end to end (it spans u.x + 1 .. u.y - 1).
		var head_x := clampf(foot.x - length * 0.5, u.x + 1.0, maxf(u.x + 1.0, u.y - 1.0 - length))
		return _with_pose(sp, POSE_LIE, Vector2(head_x, RoomArt.FLOOR_Y + SOFA_LIE_Y), length, true)
	if not HOME_PLACES.has(act):
		return _with_pose(RoomArt.spot_place("apartment", s, seed_value, spot, layout), POSE_STAND)
	var options: Array = HOME_PLACES[act]
	var e: Array = options[mini(spot, options.size() - 1)]
	var unit := _unit(e[0], layout)
	if unit.y <= 0.0:
		return _with_pose(RoomArt.spot_place("apartment", s, seed_value, spot, layout), POSE_STAND)
	var k := unit.y
	var foot := Vector2(unit.x + float(e[1]) * k, RoomArt.FLOOR_Y + float(e[2]) * k)
	var out := [foot, e[3], float(e[5]) * k, e[6], e[4], Vector2.ZERO, 0.0, false]
	if act == SLEEP:
		var z: Array = SLEEPERS[spot]
		var surface := FurnitureAnchors.SOFA_SEAT_TOP if spot == 2 else FurnitureAnchors.BED_TOP
		out[5] = Vector2(unit.x + float(z[0]) * k, RoomArt.FLOOR_Y - surface * k - float(z[1]))
		out[6] = float(z[2]) * k
		out[7] = spot == 2
	return out


## The meeting room's x span in a classic office (RoomArt._office, the same random side).
static func office_meeting_span(s: Vector2, seed_value: int) -> Vector2:
	var rng := Paint.rng_for(seed_value)
	var meet_w := WorldGrid.BAY_W * 2.6
	rng.randi() # accent (keeps the sequence in step with RoomArt._office)
	var left_meeting := rng.randf() < 0.5
	var x := 4.0 if left_meeting else s.x - meet_w - 4.0
	return Vector2(x, x + meet_w)


static func _office_place(act: int, spot: int, s: Vector2, seed_value: int, layout: RoomLayout) -> Array:
	spot = clampi(spot, 0, 5)
	var own := RoomArt.spot_place("office", s, seed_value, spot, layout)
	match act:
		VISIT:
			# The neighbouring desk in the same row (each desk is visited by one colleague).
			var c := (spot % 3 + 1) % 3 + (spot / 3) * 3
			var cp := RoomArt.spot_place("office", s, seed_value, c, layout)
			var cf: Vector2 = cp[0]
			var side := 1.0 if cf.x + 12.0 < s.x - 6.0 else -1.0
			return [Vector2(cf.x + side * 12.0, cf.y), -side, 0.0, cp[3], POSE_STAND, Vector2.ZERO, 0.0, false]
		BREAK, BOARD:
			var x: float
			var facing := 1.0
			var shade := 1.0
			if layout == null:
				var meet := office_meeting_span(s, seed_value)
				var left_meeting := meet.x < s.x * 0.5
				if act == BOARD:
					x = (meet.x + meet.y) * 0.5 - 8.0 + (spot % 2) * 16.0
					facing = -1.0 if spot % 2 == 1 else 1.0
					shade = 0.92
				else:
					# Beside the plant at the open end of the room.
					var plant := s.x - 14.0 if left_meeting else 8.0
					var inward := -1.0 if left_meeting else 1.0
					x = plant + inward * (12.0 + (spot % 3) * 7.0)
					facing = -inward
			else:
				var u := layout.usable(0)
				x = u.x + 8.0 + (spot % 3) * 7.0
				facing = -1.0
			return [Vector2(x, RoomArt.FLOOR_Y), facing, 0.0, shade, POSE_STAND, Vector2.ZERO, 0.0, false]
	return _with_pose(own, POSE_SIT)
