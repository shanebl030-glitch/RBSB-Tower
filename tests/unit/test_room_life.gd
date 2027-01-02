## P3.1 (docs/P3-PROPOSAL.md 9.1, 9.5): people in rooms hold a spot, behaviour is unchanged, and
## spots are saved (schema 7), validated and migrated. Created By Shane BlackbuRn
extends TestCase

var rules: GameRules
var state: TowerState

## The P2 baseline (598e6b8) for the mixed fixture over two natural days: every lift transfer,
## the snapshot without the P3.1 person fields, and the accounts. P3.1 must not change any of it.
const BASE_TRANSFERS := 6272
const BASE_TRANSFER_SHA := "3293fa51bf39c3f9a0cb95526820630f3c1a1186150496d8dd351523b982e988"
const BASE_SNAPSHOT_SHA := "bf1274784ea2f9cf894b413a4cd2a9c9a1bda69a94e3d98c49e58bfb127cff1a"
const BASE_BOOK_SHA := "2daa59c89770a2a1d74c0ec03de81276cdc963edd0eafe0b1ace85b206cc02ab"
const BASE_BALANCE := 99994030660
## Person fields before P3.1 (schema 6).
const P2_PERSON_FIELDS := 14


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	state = TowerState.new(rules)


## The reviewer's kind of mixed tower, unstaged: 9 lobbies, 2 shafts B1-10, 3 basement cafés,
## and on every upper floor a flat, a café and 4 offices.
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


func _snapshot_without_p3(sim: TowerSim) -> String:
	var snap := sim.snapshot()
	var ps: Array = []
	for e: Array in snap["people"]:
		ps.append(e.slice(0, P2_PERSON_FIELDS))
	snap["people"] = ps
	snap.erase("founder_id") # F1/N1 fields, not part of P2
	snap.erase("names")
	snap.erase("lift_rechosen") # B3.2 field, not part of P2 (always empty here: classic dispatch)
	# M1 fields, not part of P2 (no outings and a blank day here: the founder is kept away).
	check_eq(snap.get("outings"), [], "no outings without the founder")
	snap.erase("outings")
	snap.erase("founder_day")
	# L1 fields, not part of P2 (no lunches here: office_lunches is off).
	check_eq(snap["lunches"]["active"], [], "no lunches with lunch breaks off")
	snap.erase("lunches")
	snap["book"] = _book_without_l1(snap["book"])
	return JSON.stringify(snap)


## The accounts as P2 kept them: without L1's lunch takings (none here).
func _book_without_l1(book: Dictionary) -> Dictionary:
	var b := book.duplicate(true)
	check_eq(b["lunch_visits"], [], "no lunch guests with lunch breaks off")
	b.erase("lunch_visits")
	check_eq(b["closed"], [], "no demolished cafés' takings (a hotfix field, not part of P2)")
	b.erase("closed")
	for r: Dictionary in b["history"]:
		check(int(r["lunch_guests"]) == 0 and int(r["lunch_income"]) == 0, "no lunch takings")
		for k: String in DayBook.LUNCH_REPORT_KEYS:
			r.erase(k)
	return b


func test_p3_1_changes_no_behaviour() -> void:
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
	sim.run(sim.day_start(3) - sim.now())
	check_eq(n[0], BASE_TRANSFERS, "same number of lift transfers as P2")
	check_eq(h.finish().hex_encode(), BASE_TRANSFER_SHA, "every lift transfer identical to P2")
	check_eq(_snapshot_without_p3(sim).sha256_text(), BASE_SNAPSHOT_SHA, "the simulation state identical to P2 (P3.1 fields left out)")
	check_eq(JSON.stringify(_book_without_l1(sim.snapshot()["book"])).sha256_text(), BASE_BOOK_SHA, "the accounts identical to P2")
	check_eq(state.balance, BASE_BALANCE, "the balance identical to P2")
	check(sim.verify().is_empty(), "consistent: %s" % [sim.verify()])


## Spot rules, sampled every minute for two natural days: someone in a room holds exactly one legal
## spot, nobody else in that room holds it, workers and residents hold their own (their rank in
## their unit by id), and nobody outside a room holds one. `room_since` is set only in a room.
func test_everyone_in_a_room_holds_a_distinct_legal_spot() -> void:
	var sim := _mixed()
	var bad: Array[String] = []
	var in_rooms := 0
	var guests_max := 0
	while sim.now() < sim.day_start(3):
		sim.run(60)
		var held: Dictionary = {}
		var guests: Dictionary = {}
		for p: Person in sim.people.values():
			if p.state != Person.State.IN_ROOM:
				if p.spot != -1 or p.room_since != -1:
					bad.append("person %d (%s) holds spot %d / room_since %d outside a room" % [p.id, Person.State.keys()[p.state], p.spot, p.room_since])
				continue
			in_rooms += 1
			# L1: a worker at lunch stands in the café (sim.place_of), a guest there like visitors.
			var place := sim.place_of(p)
			var lunching := place != p.room_id
			var t := rules.get_type(state.get_room(place).type_id)
			if p.kind == Person.Kind.FOUNDER and not RoomSpots.shares_spots(t):
				# M1: outside cafés the founder stands at his point holding no spot.
				if p.spot != -1:
					bad.append("the founder holds spot %d in a %s" % [p.spot, t.id])
				continue
			if not RoomSpots.is_legal(t, p.spot):
				bad.append("person %d holds illegal spot %d in a %s" % [p.id, p.spot, t.id])
			var key := "%d:%d" % [place, p.spot]
			if held.has(key):
				bad.append("persons %d and %d share spot %s" % [held[key], p.id, key])
			held[key] = p.id
			if lunching and not (p.kind == Person.Kind.WORKER and RoomSpots.shares_spots(t)):
				bad.append("person %d is in room %d, not their own %d, and not at lunch in a café" % [p.id, place, p.room_id])
			if p.is_tenant() and not lunching and p.spot != sim.own_spot(p): # the founder (F1) shares café spots like a guest
				bad.append("person %d is at spot %d, not their own %d" % [p.id, p.spot, sim.own_spot(p)])
			if p.kind == Person.Kind.VISITOR or lunching:
				guests[place] = int(guests.get(place, 0)) + 1
			if p.room_since > sim.now():
				bad.append("person %d entered in the future" % p.id)
		for c: int in guests.values():
			guests_max = maxi(guests_max, c)
		if bad.size() > 5:
			break
	check(bad.is_empty(), "spot rules hold all day: %s" % [bad.slice(0, 5)])
	check(in_rooms > 1000, "people were in rooms (%d person-samples)" % in_rooms)
	check(guests_max >= 2, "cafés had several guests at once (%d)" % guests_max)
	check(sim.verify().is_empty(), "consistent: %s" % [sim.verify()])


## Arriving: `room_since` is the tick they arrived; a café guest takes the lowest spot nobody else
## present holds; leaving frees it.
func test_arrivals_mark_the_time_and_guests_take_the_lowest_free_spot() -> void:
	var sim := _mixed()
	sim.run(sim.day_start(1) + 10 * 3600 - sim.now())
	var was_in: Dictionary = {}
	for p: Person in sim.people.values():
		if p.state == Person.State.IN_ROOM:
			was_in[p.id] = true
	var arrivals := 0
	var guest_arrivals := 0
	var bad: Array[String] = []
	for i in 4 * 3600:
		sim.tick()
		var now_in: Dictionary = {}
		for p: Person in sim.people.values():
			if p.state != Person.State.IN_ROOM:
				continue
			now_in[p.id] = true
			if was_in.has(p.id):
				continue
			arrivals += 1
			if p.room_since != sim.now():
				bad.append("person %d arrived at %d but room_since is %d" % [p.id, sim.now(), p.room_since])
			if p.kind == Person.Kind.VISITOR:
				guest_arrivals += 1
				var taken: Dictionary = {}
				for q: Person in sim.people.values():
					if q.id != p.id and q.state == Person.State.IN_ROOM and sim.place_of(q) == p.room_id: # (L1: lunch guests too)
						taken[q.spot] = true
				var lowest := 0
				while taken.has(lowest):
					lowest += 1
				if p.spot != lowest:
					bad.append("guest %d took spot %d, lowest free was %d" % [p.id, p.spot, lowest])
		was_in = now_in
		if bad.size() > 5:
			break
	check(bad.is_empty(), "arrivals: %s" % [bad.slice(0, 5)])
	check(arrivals >= 20 and guest_arrivals >= 10, "people arrived (%d, %d café guests)" % [arrivals, guest_arrivals])


## A departure that finds no route keeps them in the room; `room_since` restarts so the picture
## walks them back in smoothly. Nothing else changes.
func test_a_failed_departure_restarts_room_since() -> void:
	var sim := _mixed()
	sim.stage_full_occupancy()
	var p: Person = null
	for q: Person in sim.people.values():
		if q.state == Person.State.IN_ROOM and q.kind == Person.Kind.RESIDENT and state.get_room(q.room_id).floor_index == 10:
			p = q
			break
	if not check(p != null, "a resident at home on floor 10"):
		return
	check_eq(p.room_since, -1, "staged residents are already in place")
	# Cut the top floor off: shorten both shafts to floor 9.
	for r: RoomInstance in state.rooms():
		if r.type_id == "lift":
			check(state.resize(r.id, -1, 9).is_ok(), "shaft shortened")
	sim.ensure_synced()
	var leave_at := p.next_tick
	sim.run(leave_at - sim.now())
	check_eq(p.state, Person.State.IN_ROOM, "they could not leave")
	check_eq(p.room_since, leave_at, "room_since restarts at the failed departure")
	check(p.spot == sim.own_spot(p), "they keep their own spot")
	check(sim.verify().is_empty(), "consistent: %s" % [sim.verify()])


# --- saves ------------------------------------------------------------------------------------

func _save_midday() -> String:
	var sim := _mixed()
	sim.founder_visits = false # a format 7 save: these tests rewrite it as the older P3.1 formats
	sim.office_lunches = false # (a lunch break, L1, would make it format 16)
	sim.run(sim.day_start(2) + 11 * 3600 - sim.now())
	return SaveCodec.encode(state, 1, sim)


func _tampered(text: String, change: Callable) -> String:
	var doc: Dictionary = JSON.parse_string(text)
	var st: Dictionary = doc["state"]
	change.call(st)
	doc["checksum"] = SaveCodec.checksum(st)
	return JSON.stringify(doc)


func _expect_rejected(text: String, what: String, needle: String) -> void:
	var result := SaveCodec.decode(text, rules)
	check(not result.ok, "%s is rejected" % what)
	if not result.ok:
		check(result.error.contains(needle), "%s: message mentions '%s' (got: %s)" % [what, needle, result.error])


func test_spots_save_and_load_exactly() -> void:
	var text := _save_midday()
	var doc: Dictionary = JSON.parse_string(text)
	check_eq(int(doc["schema_version"]), 7, "saved as schema 7")
	var loaded := SaveCodec.decode(text, rules)
	if not check(loaded.ok, "loads: %s" % loaded.error):
		return
	check_eq(SaveCodec.encode(loaded.state, 1, loaded.sim), text, "saving again gives the same file")
	var in_room := 0
	for p: Person in loaded.sim.people.values():
		if p.state == Person.State.IN_ROOM:
			in_room += 1
	check(in_room > 50, "many people in rooms at 11:00 (%d)" % in_room)


func test_tampered_spots_are_rejected() -> void:
	var text := _save_midday()
	var doc: Dictionary = JSON.parse_string(text)
	var people: Array = doc["state"]["sim"]["people"]
	var rooms_by_id: Dictionary = {}
	for r: Dictionary in doc["state"]["rooms"]:
		rooms_by_id[int(r["id"])] = String(r["type"])
	var worker := -1
	var worker2 := -1
	var guest := -1
	var away := -1
	for i in people.size():
		var e: Array = people[i]
		var kind := int(e[1])
		var st := int(e[3])
		if st == Person.State.IN_ROOM and kind == Person.Kind.WORKER and worker < 0:
			worker = i
		elif st == Person.State.IN_ROOM and kind == Person.Kind.WORKER and worker2 < 0 and int(e[2]) == int(people[worker][2]):
			worker2 = i
		elif st == Person.State.IN_ROOM and kind == Person.Kind.VISITOR and guest < 0:
			guest = i
		elif st == Person.State.AWAY and away < 0:
			away = i
	if not check(worker >= 0 and worker2 >= 0 and guest >= 0 and away >= 0, "fixture has two workers in one office, a guest and someone away"):
		return
	var set_field := func(i: int, f: int, v: int) -> Callable:
		return func(st: Dictionary) -> void: st["sim"]["people"][i][f] = v
	_expect_rejected(_tampered(text, set_field.call(worker, 14, 6)), "a desk that does not exist", "spot")
	_expect_rejected(_tampered(text, set_field.call(worker, 14, int(people[worker2][14]))), "a worker at a colleague's desk", "spot")
	_expect_rejected(_tampered(text, set_field.call(worker, 14, -1)), "someone in a room without a spot", "spot")
	_expect_rejected(_tampered(text, set_field.call(away, 14, 0)), "someone away holding a spot", "spot")
	_expect_rejected(_tampered(text, set_field.call(guest, 14, RoomSpots.MAX_SHARED_SPOTS)), "a café spot out of range", "spot")
	_expect_rejected(_tampered(text, set_field.call(away, 15, 5)), "someone away with an arrival time", "spot")
	_expect_rejected(_tampered(text, set_field.call(worker, 15, int(doc["state"]["clock_seconds"]) + 1)), "an arrival in the future", "person")
	# Two guests in one café on the same spot.
	var g2 := -1
	for i in people.size():
		var e: Array = people[i]
		if i != guest and int(e[3]) == Person.State.IN_ROOM and int(e[1]) == Person.Kind.VISITOR and int(e[2]) == int(people[guest][2]):
			g2 = i
	if g2 >= 0:
		_expect_rejected(_tampered(text, set_field.call(g2, 14, int(people[guest][14]))), "two guests on one spot", "spot")
	else:
		var g_room := int(people[guest][2])
		print("    (no second guest in café %d at 11:00; shared-spot case covered by the migration test)" % g_room)


## Schema 6 -> 7: people in rooms get their spot (own spot, or café guests in id order from 0),
## `room_since` -1 (drawn in place). A crowded café from an old save keeps every guest, each with
## a distinct spot, more than the 8 seats if need be (no capacity imposed in P3.1).
func test_schema_6_saves_upgrade_with_spots_even_in_a_crowded_cafe() -> void:
	var text := _save_midday()
	var doc: Dictionary = JSON.parse_string(text)
	var st: Dictionary = doc["state"]
	# Crowd one café: move every café guest in the tower into the first café found.
	var target := -1
	var target_pt := Vector2i.ZERO
	var loaded0 := SaveCodec.decode(text, rules)
	for p: Person in loaded0.sim.people.values():
		if p.kind == Person.Kind.VISITOR and p.state == Person.State.IN_ROOM:
			target = p.room_id
			target_pt = loaded0.sim._room_point(target)
			break
	if not check(target > 0, "a café with a guest"):
		return
	var moved := 0
	for e: Array in st["sim"]["people"]:
		if int(e[1]) == Person.Kind.VISITOR and int(e[3]) == Person.State.IN_ROOM:
			e[2] = target
			e[4] = target_pt.x
			e[5] = target_pt.y
			moved += 1
		e.resize(P2_PERSON_FIELDS) # back to the schema 6 layout
	doc["schema_version"] = 6
	doc["checksum"] = SaveCodec.checksum(st)
	var loaded := SaveCodec.decode(JSON.stringify(doc), rules)
	if not check(loaded.ok, "the schema 6 save upgrades: %s" % loaded.error):
		return
	var spots: Array[int] = []
	var ids: Array[int] = []
	for p: Person in loaded.sim.people.values():
		if p.state == Person.State.IN_ROOM:
			check_eq(p.room_since, -1, "person %d drawn in place after upgrading" % p.id)
			if p.kind != Person.Kind.VISITOR:
				check_eq(p.spot, loaded.sim.own_spot(p), "person %d at their own spot" % p.id)
		else:
			check_eq(p.spot, -1, "person %d outside a room holds no spot" % p.id)
		if p.kind == Person.Kind.VISITOR and p.state == Person.State.IN_ROOM:
			ids.append(p.id)
	ids.sort()
	for pid: int in ids:
		spots.append(loaded.sim.people[pid].spot)
	var expect_spots: Array[int] = []
	for i in ids.size():
		expect_spots.append(i)
	check(moved >= 3, "the café is crowded (%d guests)" % moved)
	check_eq(spots, expect_spots, "guests numbered from 0 in id order")
	check(loaded.sim.verify().is_empty(), "consistent: %s" % [loaded.sim.verify()])
	# And it carries on: guests leave, spots free, nothing breaks.
	loaded.sim.run(3600)
	check(loaded.sim.verify().is_empty(), "consistent an hour on: %s" % [loaded.sim.verify()])
