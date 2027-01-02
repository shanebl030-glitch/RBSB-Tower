## P3.2 (docs/P3-PROPOSAL.md §4, §6, §9.4 and the P3.2 implementation choices): room lights,
## screens and TV follow real presence and activity at the actual time; a gradual day/night;
## public and safety lighting kept; read-only (no behaviour or save change).
## Created By Shane BlackbuRn
extends TestCase

var rules: GameRules
var state: TowerState

## The same P2 baseline as test_room_life (598e6b8): lighting must not change any of it.
const BASE_TRANSFERS := 6272
const BASE_TRANSFER_SHA := "3293fa51bf39c3f9a0cb95526820630f3c1a1186150496d8dd351523b982e988"
const DAY := SimClock.SECONDS_PER_DAY


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	state = TowerState.new(rules)


## test_room_life's unstaged mixed tower: 9 lobbies, 2 shafts B1-10, 3 basement cafés, and on
## every upper floor a flat, a café and 4 offices. Plus stairs (public lighting).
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


func _tod(sim: TowerSim) -> int:
	return sim.now() % DAY


## The people in room `room_id` right now (everyone IN_ROOM there), from the spot index.
func _present(sim: TowerSim, room_id: int) -> Array[Person]:
	var out: Array[Person] = []
	var holders: Dictionary = sim.spot_holders().get(room_id, {})
	for pid: int in holders.values():
		out.append(sim.people[pid])
	return out


# --- daylight -------------------------------------------------------------------------------------

func test_daylight_is_a_gradual_curve_with_dawn_and_dusk() -> void:
	check_eq(RoomLighting.daylight(2 * 3600), 0.0, "02:00 is night")
	check_eq(RoomLighting.daylight(12 * 3600), 1.0, "noon is day")
	var dusk := RoomLighting.daylight(19 * 3600 + 58 * 60)
	check(dusk > 0.05 and dusk < 0.6, "day 5 19:58 (Shano's screenshot) is dusk, not day or night: %.2f" % dusk)
	var dawn := RoomLighting.daylight(6 * 3600 + 30 * 60)
	check(dawn > 0.2 and dawn < 0.8, "06:30 is dawn: %.2f" % dawn)
	var biggest := 0.0
	var prev := RoomLighting.daylight(0)
	for m in range(1, 24 * 60 + 1):
		var v := RoomLighting.daylight((m * 60) % DAY)
		biggest = maxf(biggest, absf(v - prev))
		prev = v
	check(biggest <= 0.02, "no jump bigger than 2%% per game minute: %.3f" % biggest)


# --- sleep ----------------------------------------------------------------------------------------

func test_bedtimes_and_wake_times_are_spread_per_person_within_the_windows() -> void:
	var beds: Dictionary[int, bool] = {}
	var wakes: Dictionary[int, bool] = {}
	for pid in 200:
		var bed := RoomLighting.bedtime(pid, 4)
		var wake := RoomLighting.wake_time(pid, 5)
		check(bed >= 22 * 3600 and bed <= 24 * 3600 + 30 * 60, "bedtime in 22:00-00:30: %d" % bed)
		check(wake >= 5 * 3600 + 45 * 60 and wake < 6 * 3600 + 45 * 60, "wake in 05:45-06:45 (before the 07:00 departures): %d" % wake)
		beds[bed / 60] = true
		wakes[wake / 60] = true
	check(beds.size() >= 60, "bedtimes are spread, not one instant (%d distinct minutes)" % beds.size())
	check(wakes.size() >= 30, "wake times are spread (%d distinct minutes)" % wakes.size())
	check(RoomLighting.bedtime(7, 4) != RoomLighting.bedtime(7, 5) or RoomLighting.bedtime(8, 4) != RoomLighting.bedtime(8, 5),
			"a person's bedtime varies from day to day")


# --- the truth over a natural day -----------------------------------------------------------------

func test_no_room_is_lit_or_animated_without_a_present_person_who_explains_it() -> void:
	var sim := _mixed()
	sim.run(sim.day_start(2) - sim.now()) # a settled day 2: tenants in, routines running
	var counts := {"office_lit": 0, "office_dark": 0, "home_lit": 0, "home_dark_occupied": 0, "screens": 0, "tv": 0,
			"cafe_lit_empty": 0, "table_steam": 0, "public": 0}
	var night_homes: Dictionary = {} # time -> [lit, dark] among homes with somebody home, from 22:00
	for step in DAY / 120: # every 2 game minutes over day 2
		sim.run(120)
		var tod := _tod(sim)
		for r: RoomInstance in state.rooms():
			var t := rules.get_type(r.type_id)
			var ls := RoomLighting.room_state(sim, state, r)
			var here := _present(sim, r.id)
			var awake := here.filter(func(p: Person) -> bool: return not RoomLighting.asleep(p, sim.now()))
			if t.is_transport() or r.type_id == TowerState.LOBBY_TYPE:
				check(ls.lit and ls.public, "%s %d is public lighting, lit at %d" % [r.type_id, r.id, tod])
				counts["public"] += 1
				continue
			check(not ls.public, "%s is not public" % r.type_id)
			match r.type_id:
				"office":
					check_eq(ls.lit, not here.is_empty(), "office %d lit exactly while someone is in it (%d present, %d)" % [r.id, here.size(), tod])
					counts["office_lit" if ls.lit else "office_dark"] += 1
					for desk in 6:
						var on := (ls.screens & (1 << desk)) != 0
						var holder: int = (sim.spot_holders().get(r.id, {}) as Dictionary).get(desk, -1)
						check_eq(on, holder != -1, "office %d desk %d monitor on exactly while its desk is held" % [r.id, desk])
						if on:
							counts["screens"] += 1
				"apartment":
					check_eq(ls.lit, not awake.is_empty(), "flat %d lit exactly while a resident is home and awake (%d home, %d awake, %d)" % [r.id, here.size(), awake.size(), tod])
					if ls.lit:
						counts["home_lit"] += 1
					elif not here.is_empty():
						counts["home_dark_occupied"] += 1
					# RL1 (Shano 8080466753): the TV is on exactly while an awake resident is
					# watching it from the sofa (RoomActivity), no longer whenever a sofa place is held.
					var now := sim.now()
					var sofa := awake.filter(func(p: Person) -> bool: return RoomActivity.resident(p.id, p.spot, now).act == RoomActivity.TV)
					check_eq((ls.screens & 1) != 0, not sofa.is_empty(), "flat %d TV on exactly while an awake resident watches from the sofa" % r.id)
					check_eq(ls.animated, not awake.is_empty(), "flat %d curtains move only while someone is home and awake" % r.id)
					if (ls.screens & 1) != 0:
						counts["tv"] += 1
					if tod >= 22 * 3600 and not here.is_empty():
						night_homes[tod] = (night_homes.get(tod, [0, 0]) as Array)
						(night_homes[tod] as Array)[0 if ls.lit else 1] += 1
				"cafe":
					var open := tod >= TowerSim.VISITOR_FROM and tod < TowerSim.VISITOR_FROM + TowerSim.VISITOR_SPREAD
					check_eq(ls.lit, open or not here.is_empty(), "café %d lit while open (interim hours) or anyone is inside (%d)" % [r.id, tod])
					check(ls.interim, "café lighting is labelled interim until P3.4")
					check_eq((ls.steam & 1) != 0, ls.lit, "café %d machine steams only while lit" % r.id)
					var tables := maxi(1, int((r.width * WorldGrid.BAY_W * 0.5) / 44.0))
					var holders: Dictionary = sim.spot_holders().get(r.id, {})
					for i in tables:
						var seated := holders.has(2 * i) or holders.has(2 * i + 1)
						check_eq((ls.steam & (1 << (1 + i))) != 0, seated, "café %d table %d steams exactly while a customer sits there" % [r.id, i])
						if seated:
							counts["table_steam"] += 1
					if ls.lit and here.is_empty():
						counts["cafe_lit_empty"] += 1
	# The day really exercised every case (not vacuous).
	for k: String in ["office_lit", "office_dark", "home_lit", "home_dark_occupied", "screens", "tv", "table_steam", "public"]:
		check(int(counts[k]) > 0, "the day included %s (%d samples)" % [k, counts[k]])
	var mixed := 0
	for v: Array in night_homes.values():
		if v[0] > 0 and v[1] > 0:
			mixed += 1
	check(mixed >= 10, "late in the evening, occupied homes are lit and dark at the same time (a natural mix) in %d of %d samples: %s" % [mixed, night_homes.size(), night_homes])


func test_office_lights_go_out_at_spread_times_as_the_last_worker_leaves() -> void:
	var sim := _mixed()
	sim.run(sim.day_start(2) + 16 * 3600 + 50 * 60 - sim.now())
	var offices: Array[RoomInstance] = []
	for r: RoomInstance in state.rooms():
		if r.type_id == "office" and RoomLighting.room_state(sim, state, r).lit:
			offices.append(r)
	check(offices.size() >= 20, "most offices are lit at 16:50 (%d)" % offices.size())
	var out_at: Dictionary[int, int] = {}
	for step in 150 * 60 / 30:
		sim.run(30)
		for r: RoomInstance in offices:
			if not out_at.has(r.id) and not RoomLighting.room_state(sim, state, r).lit:
				out_at[r.id] = _tod(sim)
	check_eq(out_at.size(), offices.size(), "every office goes dark by 19:20")
	var distinct: Dictionary[int, bool] = {}
	for v: int in out_at.values():
		distinct[v / 60] = true
	check(distinct.size() >= offices.size() / 3, "lights go out at spread times (%d distinct minutes for %d offices)" % [distinct.size(), offices.size()])


func test_residents_asleep_at_night_awake_in_the_evening_and_morning() -> void:
	var sim := _mixed()
	sim.run(sim.day_start(2) + 2 * 3600 - sim.now()) # 02:00 on day 2
	var home := 0
	var asleep := 0
	for p: Person in sim.people.values():
		if p.kind == Person.Kind.RESIDENT and p.state == Person.State.IN_ROOM:
			home += 1
			if RoomLighting.asleep(p, sim.now()):
				asleep += 1
	check(home > 0, "residents are home at 02:00 (%d)" % home)
	check_eq(asleep, home, "everyone home at 02:00 is asleep")
	for r: RoomInstance in state.rooms():
		if r.type_id == "apartment":
			check(not RoomLighting.room_state(sim, state, r).lit, "flat %d is dark at 02:00" % r.id)
	sim.run(18 * 3600 + 30 * 60) # 20:30
	var awake_home := 0
	for p: Person in sim.people.values():
		if p.kind == Person.Kind.RESIDENT and p.state == Person.State.IN_ROOM:
			check(not RoomLighting.asleep(p, sim.now()), "nobody is asleep at 20:30")
			awake_home += 1
	check(awake_home > 0, "residents are home in the evening (%d)" % awake_home)
	# Workers and visitors never sleep.
	for p: Person in sim.people.values():
		if p.kind != Person.Kind.RESIDENT:
			check(not RoomLighting.asleep(p, sim.now() + 4 * 3600), "only residents sleep")


# --- read-only --------------------------------------------------------------------------------------

func test_lighting_changes_no_behaviour_or_save() -> void:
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
		for r: RoomInstance in state.rooms():
			RoomLighting.room_state(sim, state, r)
			queries += 1
		for p: Person in sim.people.values():
			RoomLighting.asleep(p, sim.now())
	check(queries > 10000, "lighting was queried throughout (%d)" % queries)
	check_eq(n[0], BASE_TRANSFERS, "same number of lift transfers as P2")
	check_eq(h.finish().hex_encode(), BASE_TRANSFER_SHA, "every lift transfer identical to P2")
	# The same tower run without any lighting query ends in the same state.
	var lit_snapshot := JSON.stringify(sim.snapshot())
	var lit_save := SaveCodec.encode(state, 1, sim)
	before_each()
	var plain := _mixed()
	plain.founder_visits = false
	plain.load_aware_lifts = false
	plain.office_lunches = false
	plain.run(plain.day_start(3) - plain.now())
	check_eq(JSON.stringify(plain.snapshot()).sha256_text(), lit_snapshot.sha256_text(), "identical simulation state with or without lighting")
	check_eq(SaveCodec.encode(state, 1, plain).sha256_text(), lit_save.sha256_text(), "identical save")
	# Lighting added no save format: 10 is F1's founder and names record, 11 B3.2's lift re-choices.
	check_eq(SaveCodec.IDENTITY_VERSION, 10, "no save format change for lighting (format 10 is F1's founder and names record)")
	check_eq(SaveCodec.SCHEMA_VERSION, 19, "and the newest is the hotfix's format 19 (closed-café takings), not lighting's")


# --- inspector ------------------------------------------------------------------------------------

func test_the_flat_inspector_says_how_many_residents_are_asleep() -> void:
	var sim := _mixed()
	sim.run(sim.day_start(2) + 2 * 3600 - sim.now())
	var flat: RoomInstance = null
	for r: RoomInstance in state.rooms():
		if r.type_id == "apartment" and not _present(sim, r.id).is_empty():
			flat = r
			break
	check(flat != null, "a flat with people home at 02:00")
	if flat == null:
		return
	var text := RoomStatus.describe(sim, flat)
	check(text.contains("asleep"), "the inspector says they are asleep: %s" % text)
	var cafe: RoomInstance = null
	for r: RoomInstance in state.rooms():
		if r.type_id == "cafe":
			cafe = r
			break
	var ctext := RoomStatus.describe(sim, cafe)
	check(ctext.contains("Closed (interim)"), "at 02:00 the café says it is closed, labelled interim (P3.4 brings café hours): %s" % ctext)
