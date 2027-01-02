## Live, player-facing status lines for the room inspector, read from the people and lift
## simulation (who is in a room, where a lift car is, who is waiting). Text only; never
## changes the simulation.
class_name RoomStatus
extends RefCounted


static func describe(sim: TowerSim, room: RoomInstance) -> String:
	if sim == null or room == null:
		return ""
	var t := sim.rules.get_type(room.type_id)
	var lines: PackedStringArray = []
	if t.is_lift():
		var car: LiftCar = sim.cars.get(room.id)
		if car != null:
			# B3.1: one line at the inspector's width (the queue line below needs the room).
			var going := "up" if car.dir > 0 else ("down" if car.dir < 0 else "idle")
			if car.at_floor():
				var doors: String = ["doors closed", "doors opening", "doors open", "doors closing"][car.door]
				lines.append("Car at %s, %s, %s." % [Floors.label(car.floor_index()), going, doors])
			else: # moving: its doors are closed
				lines.append("Car between %s and %s, %s." % [Floors.label(car.floor_index()), Floors.label(car.floor_index() + 1), going])
			lines.append("Aboard: %d of %d · Waiting: %d" % [car.passengers.size(), car.capacity, car.waiting_count()])
			_queue_lines(sim, car, lines)
	elif t.is_stairs():
		# The same count that decides whether the flight may move (U4d).
		lines.append("On these stairs or crossing them: %d" % sim.people_on_flight(room.id))
	elif t.founder_base:
		# M3: his office: whether he is in, and (when it can't be reached) where he works meanwhile.
		var f := sim.founder()
		if f != null and f.state == Person.State.IN_ROOM and f.room_id == room.id:
			lines.append("%s is in his office." % TowerSim.FOUNDER_NAME)
		elif f != null:
			lines.append("%s is out of his office, somewhere in the tower." % TowerSim.FOUNDER_NAME)
		else:
			lines.append("%s is out: he works here from about 09:00 to 17:00." % TowerSim.FOUNDER_NAME)
		if not sim._reachable(room.id):
			lines.append("Nobody can reach this office: he works elsewhere until its floor is connected to a ground-floor lobby.")
	else:
		var home := 0
		var total := 0
		var visitors := 0
		var at_lunch := 0
		for p: Person in sim.people.values():
			if p.room_id != room.id:
				continue
			if p.kind == Person.Kind.VISITOR:
				if p.state == Person.State.IN_ROOM:
					visitors += 1
				continue
			if not p.is_tenant():
				continue # the founder (F1): not one of the unit's own people
			total += 1
			# L1: staff at lunch keep this office as theirs; only those at their desks count as in.
			if p.state == Person.State.IN_ROOM and sim.place_of(p) == room.id:
				home += 1
			var l: Lunch = sim.lunches.get(p.id)
			if l != null and l.phase != Lunch.Phase.AT_DESK:
				at_lunch += 1
		if t.occupants > 0 or t.capacity > 0:
			var inside_line := "Inside now: %d" % sim.inside_count(room.id)
			if t.capacity > 0 and t.occupants == 0:
				# P3.2 interim: cafés open in the visitor window (10:00–20:00, see Help) until café
				# hours and staff arrive in P3.4. Kept on this line so the inspector does not grow.
				inside_line += " · %s (interim)" % ("Open" if RoomLighting.cafe_open(sim.now()) else "Closed")
			lines.append(inside_line)
		if t.occupants > 0:
			lines.append(_occupancy(sim, room))
			if sim.is_let(room.id):
				var who := "Residents at home" if t.category == TowerSim.RESIDENTIAL_CATEGORY else "Staff at work"
				var line := "%s: %d of %d" % [who, home, total]
				if t.category == TowerSim.RESIDENTIAL_CATEGORY:
					var sleeping := RoomLighting.asleep_count(sim, room.id)
					if sleeping > 0:
						line += " (%d asleep)" % sleeping
				elif at_lunch > 0:
					line += " · %d at lunch" % at_lunch
				lines.append(line)
		if t.capacity > 0:
			var served: int = sim.book.visits.get(room.id, 0)
			if t.lunch_capacity > 0:
				# L1: one line each for visitors and lunch guests, so the inspector keeps its height
				# (and its buttons in view at the smallest window); the takings are in Finances.
				lines.append("Visitors now: %d · Today: %d" % [visitors, served])
			else:
				lines.append("Visitors here now: %d · Served today: %d (%s)" % [visitors, served, Money.format(served * t.revenue_per_guest)])
		if t.lunch_capacity > 0:
			# L1: office workers' lunch guests, against the café's lunch room (decision 8174395992).
			var eating := 0
			for l: Lunch in sim.lunches.values():
				if l.cafe_id == room.id and l.phase == Lunch.Phase.EATING:
					eating += 1
			lines.append("Lunch: %d of %d · Today: %d" % [eating, t.lunch_capacity, int(sim.book.lunch_visits.get(room.id, 0))])
		if sim.unreachable_rooms.has(room.id):
			lines.append("Nobody can reach this room: connect its floor to a ground-floor lobby with stairs or a lift.")
	return "\n".join(lines)


## The possible texts of each line `describe` can show for a room of type `t`, at their longest
## (largest numbers, longest wording): one entry per line slot, each listing the alternatives.
## The inspector reserves room for the widest choice in every slot, so the live block keeps one
## height while its figures change. Keep in step with `describe`.
static func live_line_choices(t: RoomType) -> Array[PackedStringArray]:
	var slots: Array[PackedStringArray] = []
	if t.is_lift():
		slots.append(PackedStringArray(["Car between B10 and B9, down.", "Car at B10, down, doors closing.",
				"Car at B10, idle, doors opening."]))
		slots.append(PackedStringArray(["Aboard: 999 of 999 · Waiting: 9999"]))
		# B3.1: one line, so the shaft's buttons and links stay in view at the smallest window.
		slots.append(PackedStringArray(["Nobody is waiting.", "Est. wait at B10: 99 h 59 min",
				"Full cars at B10: est. 99 h 59 min", "Car busy: est. 99 h 59 min at B10",
				"Stops: est. 99 h 59 min at B10"]))
	elif t.is_stairs():
		slots.append(PackedStringArray(["On these stairs or crossing them: 9999"]))
	elif t.founder_base:
		slots.append(PackedStringArray(["%s is in his office." % TowerSim.FOUNDER_NAME,
				"%s is out of his office, somewhere in the tower." % TowerSim.FOUNDER_NAME,
				"%s is out: he works here from about 09:00 to 17:00." % TowerSim.FOUNDER_NAME]))
		slots.append(PackedStringArray(["Nobody can reach this office: he works elsewhere until its floor is connected to a ground-floor lobby."]))
	elif t.occupants > 0 or t.capacity > 0:
		if t.capacity > 0 and t.occupants == 0:
			slots.append(PackedStringArray(["Inside now: 9999 · Closed (interim)", "Inside now: 9999 · Open (interim)"]))
		else:
			slots.append(PackedStringArray(["Inside now: 9999"]))
		if t.occupants > 0:
			slots.append(PackedStringArray([
				"Let, but cut off since day 9999, 23:59: the tenants leave if nobody can reach it for a whole day.",
				"Let: rent is paid at midnight.",
				"Vacant: a tenant moves in at about day 9999, 23:59.",
				"Vacant: no tenant will move in until it can be reached from a ground-floor lobby."]))
			slots.append(PackedStringArray(["Residents at home: 9999 of 9999 (9999 asleep)", "Staff at work: 9999 of 9999 · 9999 at lunch"]))
		if t.capacity > 0 and t.lunch_capacity > 0:
			slots.append(PackedStringArray(["Visitors now: 9999 · Today: 99999"]))
			slots.append(PackedStringArray(["Lunch: 9999 of 9999 · Today: 99999"]))
		elif t.capacity > 0:
			slots.append(PackedStringArray(["Visitors here now: 9999 · Served today: 99999 ($999,999,999)"]))
		# People are only ever cut off from rooms they live, work or visit in.
		slots.append(PackedStringArray(["Nobody can reach this room: connect its floor to a ground-floor lobby with stairs or a lift."]))
	return slots


## The longest alternative of every slot (tests).
static func longest_lines(t: RoomType) -> PackedStringArray:
	var out: PackedStringArray = []
	for choices: PackedStringArray in live_line_choices(t):
		var best := ""
		for c: String in choices:
			if c.length() > best.length():
				best = c
		out.append(best)
	return out


## "Let", "Vacant: a tenant moves in at about 10:40", or why nobody will.
static func _occupancy(sim: TowerSim, room: RoomInstance) -> String:
	if sim.is_let(room.id):
		var tn: TowerSim.Tenancy = sim.tenancy[room.id]
		if tn.cut_off_since >= 0:
			return "Let, but cut off since %s: the tenants leave if nobody can reach it for a whole day." % _when(sim, tn.cut_off_since)
		return "Let: rent is paid at midnight."
	var at := sim.move_in_time(room.id)
	if at >= 0:
		return "Vacant: a tenant moves in at about %s." % _when(sim, at)
	return "Vacant: no tenant will move in until it can be reached from a ground-floor lobby."


## B3.1: one line about the longest queue (the lowest floor, then up, on a tie): the estimated
## wait for someone joining it now, labelled an estimate, and when that is over 2 minutes, why:
## more than a carful waiting ("Full cars"), the car finishing a sweep the other way first ("Car
## busy"), or its stops on the way ("Stops"). Kept to one line so the inspector's buttons and
## links stay in view at the smallest window.
static func _queue_lines(sim: TowerSim, car: LiftCar, lines: PackedStringArray) -> void:
	var floors := car.waiting.keys()
	floors.sort()
	var best_n := 0
	var best_f := 0
	var best_dir := 0
	for f: int in floors:
		for dir in [1, -1]:
			var n := LiftEstimate.queued(car, sim.people, f, dir)
			if n > best_n:
				best_n = n
				best_f = f
				best_dir = dir
	if best_n == 0:
		lines.append("Nobody is waiting.")
		return
	var b := LiftEstimate.breakdown(car, sim.people, best_f, best_dir, -1, sim.now())
	var where := Floors.label(best_f)
	var wait := about(int(b["wait"]))
	if int(b["wait"]) <= TransportStats.LONG_WAIT_TICKS:
		lines.append("Est. wait at %s: %s" % [where, wait])
	elif int(b["extra_trips"]) > 0:
		lines.append("Full cars at %s: est. %s" % [where, wait])
	elif bool(b["away"]):
		lines.append("Car busy: est. %s at %s" % [wait, where])
	elif int(b["stops"]) > 0:
		lines.append("Stops: est. %s at %s" % [wait, where])
	else:
		lines.append("Est. wait at %s: %s" % [where, wait])


## A wait in plain words: "under a minute", "3 min", "3 h 20 min" (to the nearest minute).
static func about(ticks: int) -> String:
	if ticks < 30:
		return "under a minute"
	var m := roundi(ticks / 60.0)
	if m <= 60:
		return "%d min" % m
	return "%d h %d min" % [m / 60, m % 60]


## "10:40" today, otherwise "day 3, 10:40".
static func when_label(sim: TowerSim, tick: int) -> String:
	return _when(sim, tick)


## "10:40" today, otherwise "day 3, 10:40".
static func _when(sim: TowerSim, tick: int) -> String:
	var d := tick / SimClock.SECONDS_PER_DAY + 1
	var hm := "%02d:%02d" % [(tick % SimClock.SECONDS_PER_DAY) / 3600, (tick % 3600) / 60]
	return hm if d == sim.day() else "day %d, %s" % [d, hm]
