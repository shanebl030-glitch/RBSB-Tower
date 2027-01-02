## P3.2: whether a room is lit, which screens and TV are on and where steam rises, derived from the
## simulation's real presence and clock (docs/P3-PROPOSAL.md, P3.2 implementation choices).
## Read-only: no simulation decision reads it, and nothing here changes the simulation.
## Created By Shane BlackbuRn
class_name RoomLighting
extends RefCounted

const DAY := SimClock.SECONDS_PER_DAY
## Daylight: night until DAWN_FROM, rising to full day at DAWN_TO; falling from DUSK_FROM to night
## at DUSK_TO. Smoothstep ramps, so the change is gradual (at most ~1.3 % per game minute).
const DAWN_FROM := 5 * 3600 + 30 * 60
const DAWN_TO := 7 * 3600 + 30 * 60
const DUSK_FROM := 18 * 3600 + 30 * 60
const DUSK_TO := 20 * 3600 + 45 * 60
## Bedtimes 22:00-00:30 and wake times 05:45-06:45, spread per person and per day. The wake window
## ends before the earliest resident departure (TowerSim.RESIDENT_LEAVE_FROM, 07:00).
const BED_FROM := 22 * 3600
const BED_SPREAD_MIN := 150
const WAKE_FROM := 5 * 3600 + 45 * 60
const WAKE_SPREAD_MIN := 60
## Office desks with a monitor (spots 0-5).
const OFFICE_DESKS := 6
## A flat's lamps (LightState.lamps): the living room's floor lamp and the bedside lamp.
const LAMP_FLOOR := 1
const LAMP_BEDSIDE := 2
## Every zone lit (rooms that are not divided into zones).
const ALL_ZONES := 7


class LightState:
	var lit: bool = false
	## Lobbies, stairs and lift shafts: lit at all hours.
	var public: bool = false
	## Office: bit i = desk i's monitor on. Apartment: bit 0 = the TV on.
	var screens: int = 0
	## Café: bit 0 = the coffee machine, bit 1 + i = table i.
	var steam: int = 0
	## Ambient movement (an apartment's curtains): only while someone is home and awake.
	var animated: bool = false
	## Café lighting follows the interim visitor window until P3.4.
	var interim: bool = false
	## RL1, flats: bit RoomActivity.ZONE_* = that part of the flat (living room, kitchen, bedroom)
	## is lit. Other rooms: ALL_ZONES while lit.
	var zones: int = 0
	## RL1, flats: LAMP_FLOOR (the living room is lit), LAMP_BEDSIDE (someone is up in the bedroom).
	var lamps: int = 0

	func equals(o: LightState) -> bool:
		return o != null and lit == o.lit and public == o.public and screens == o.screens and steam == o.steam \
				and animated == o.animated and interim == o.interim and zones == o.zones and lamps == o.lamps


## 0 at night, 1 by day, smooth through dawn and dusk.
static func daylight(time_of_day: int) -> float:
	var t := posmod(time_of_day, DAY)
	if t < DAWN_FROM or t >= DUSK_TO:
		return 0.0
	if t < DAWN_TO:
		return smoothstep(float(DAWN_FROM), float(DAWN_TO), float(t))
	if t < DUSK_FROM:
		return 1.0
	return 1.0 - smoothstep(float(DUSK_FROM), float(DUSK_TO), float(t))


## A fixed integer hash of (a, b, salt), non-negative.
static func _hash(a: int, b: int, salt: int) -> int:
	var x := a * 0x9E3779B1 + b * 0x85EBCA77 + salt * 0xC2B2AE3D + 0x27D4EB2F
	x = (x ^ (x >> 15)) * 0x2C1B3C6D
	x = (x ^ (x >> 12)) * 0x297A2D39
	x = x ^ (x >> 15)
	return posmod(x, 1 << 30)


## When resident `person_id` goes to sleep on the evening of `day`, in seconds from that day's
## start (past 86,400 = after midnight).
static func bedtime(person_id: int, day: int) -> int:
	return BED_FROM + (_hash(person_id, day, 1) % (BED_SPREAD_MIN + 1)) * 60


## When resident `person_id` wakes on the morning of `day`, in seconds from that day's start.
static func wake_time(person_id: int, day: int) -> int:
	return WAKE_FROM + (_hash(person_id, day, 2) % WAKE_SPREAD_MIN) * 60


## True while `p` is a resident at home, between their bedtime and next wake time, at `tick`.
static func asleep(p: Person, tick: int) -> bool:
	if p.kind != Person.Kind.RESIDENT or p.state != Person.State.IN_ROOM:
		return false
	var d := tick / DAY
	for e: int in [d - 1, d]:
		if e < 0:
			continue
		var start := e * DAY + bedtime(p.id, e)
		var stop := (e + 1) * DAY + wake_time(p.id, e + 1)
		if tick >= start and tick < stop:
			return true
	return false


## How many residents of the flat `room_id` are home and asleep at the simulation's time.
static func asleep_count(sim: TowerSim, room_id: int) -> int:
	var n := 0
	var holders: Dictionary = sim.spot_holders().get(room_id, {})
	for pid: int in holders.values():
		if asleep(sim.people[pid], sim.now()):
			n += 1
	return n


## True while cafés are open in the interim visitor window (until café hours arrive in P3.4).
static func cafe_open(time_of_day: int) -> bool:
	var t := posmod(time_of_day, DAY)
	return t >= TowerSim.VISITOR_FROM and t < TowerSim.VISITOR_FROM + TowerSim.VISITOR_SPREAD


## Number of café tables drawn for a café `width` bays wide (RoomArt.cafe_seats).
static func cafe_tables(width: int) -> int:
	return maxi(1, int((width * WorldGrid.BAY_W * 0.5) / 44.0))


## RL1: each flat's lighting from activity, kept while it cannot change (see room_state).
static var _flat_cache: Dictionary = {}


static func room_state(sim: TowerSim, state: TowerState, room: RoomInstance) -> LightState:
	var s := LightState.new()
	var t := state.rules.get_type(room.type_id)
	if t.is_transport() or room.type_id == TowerState.LOBBY_TYPE:
		s.public = true
		s.lit = true
		s.animated = true
		s.zones = ALL_ZONES
		return s
	if sim == null:
		s.lit = true
		s.zones = ALL_ZONES
		s.lamps = LAMP_FLOOR | LAMP_BEDSIDE
		return s
	var holders: Dictionary = sim.spot_holders().get(room.id, {})
	match room.type_id:
		"office":
			s.lit = not holders.is_empty()
			for desk in OFFICE_DESKS:
				if holders.has(desk):
					s.screens |= 1 << desk
			s.animated = s.lit
		"manager_office":
			# M3: his light while he is in; his screen while he works at his desk.
			var f := sim.founder()
			s.lit = f != null and f.state == Person.State.IN_ROOM and f.room_id == room.id
			var o := sim.founder_outing()
			if s.lit and o != null and o.task == Outing.Task.OFFICE and o.room_id == room.id:
				s.screens = 1
			s.animated = s.lit
		"apartment":
			# RL1: each part of the flat is lit while someone awake is there, or while anyone is
			# up and nobody sleeps there; the TV while someone watches it (RoomActivity).
			# Nothing here can change before someone's activity ends or the people inside change,
			# so the answer is kept until then (the lighting is re-read every frame at speed).
			var now := sim.now()
			var sig := holders.hash()
			var hit: Variant = _flat_cache.get(room.id)
			if hit != null:
				var h := hit as Array
				if now >= int(h[3]) and now < int(h[4]) and h[2] == sig and h[0] == sim.get_instance_id() and h[1] == state.layout_revision:
					s.lit = h[5]
					s.zones = h[6]
					s.lamps = h[7]
					s.screens = h[8]
					s.animated = s.lit
					return s
			var studio := RoomActivity.is_studio(state, room)
			var awake_in := 0
			var asleep_in := 0
			var from := -(1 << 40)
			var until := 1 << 40
			for spot: int in holders:
				var p: Person = sim.people[holders[spot]]
				var seg := RoomActivity.resident(p.id, spot, now, studio)
				from = maxi(from, seg.start)
				until = mini(until, seg.stop)
				var z := 1 << RoomActivity.zone(seg.act, spot)
				if asleep(p, sim.now()):
					asleep_in |= z
					continue
				s.lit = true
				awake_in |= z
				if seg.act == RoomActivity.TV:
					s.screens |= 1
				if seg.act == RoomActivity.BEDROOM:
					s.lamps |= LAMP_BEDSIDE
			if s.lit:
				s.zones = (awake_in | (ALL_ZONES & ~asleep_in)) & ALL_ZONES
				if (s.zones & (1 << RoomActivity.ZONE_LIVING)) != 0:
					s.lamps |= LAMP_FLOOR
			s.animated = s.lit
			if _flat_cache.size() > 16384:
				_flat_cache.clear()
			_flat_cache[room.id] = [sim.get_instance_id(), state.layout_revision, sig, from, until, s.lit, s.zones, s.lamps, s.screens]
		"cafe":
			s.interim = true
			s.lit = cafe_open(sim.now()) or not holders.is_empty()
			if s.lit:
				s.steam |= 1
			# The tables drawn: fewer in a café re-laid around a shaft (U4b).
			var lay := RoomLayout.for_room(state, room)
			for i in (lay.tables if lay != null else cafe_tables(room.width)):
				if holders.has(2 * i) or holders.has(2 * i + 1):
					s.steam |= 1 << (1 + i)
			s.animated = s.lit
		_:
			s.lit = not holders.is_empty()
			s.animated = s.lit
	if s.lit and room.type_id != "apartment":
		s.zones = ALL_ZONES
	return s
