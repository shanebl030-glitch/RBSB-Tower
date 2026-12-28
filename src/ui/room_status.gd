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
			var where := "at floor %s" % Floors.label(car.floor_index()) if car.at_floor() \
					else "between floors %s and %s" % [Floors.label(car.floor_index()), Floors.label(car.floor_index() + 1)]
			var going := "going up" if car.dir > 0 else ("going down" if car.dir < 0 else "idle")
			var doors: String = ["doors closed", "doors opening", "doors open", "doors closing"][car.door]
			lines.append("Car %s, %s, %s." % [where, going, doors])
			lines.append("Aboard: %d of %d · Waiting: %d" % [car.passengers.size(), car.capacity, car.waiting_count()])
	elif t.is_stairs():
		# The same count that decides whether the flight may move (U4d).
		lines.append("On these stairs or crossing them: %d" % sim.people_on_flight(room.id))
	else:
		var home := 0
		var total := 0
		var visitors := 0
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
			if p.state == Person.State.IN_ROOM:
				home += 1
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
				lines.append(line)
		if t.capacity > 0:
			var served: int = sim.book.visits.get(room.id, 0)
			lines.append("Visitors here now: %d · Served today: %d (%s)" % [visitors, served, Money.format(served * t.revenue_per_guest)])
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
		slots.append(PackedStringArray(["Car between floors B10 and B10, going down, doors closing.",
				"Car at floor 29, going down, doors closing."]))
		slots.append(PackedStringArray(["Aboard: 999 of 999 · Waiting: 9999"]))
	elif t.is_stairs():
		slots.append(PackedStringArray(["On these stairs or crossing them: 9999"]))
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
			slots.append(PackedStringArray(["Residents at home: 9999 of 9999 (9999 asleep)", "Staff at work: 9999 of 9999"]))
		if t.capacity > 0:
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


## "10:40" today, otherwise "day 3, 10:40".
static func _when(sim: TowerSim, tick: int) -> String:
	var d := tick / SimClock.SECONDS_PER_DAY + 1
	var hm := "%02d:%02d" % [(tick % SimClock.SECONDS_PER_DAY) / 3600, (tick % 3600) / 60]
	return hm if d == sim.day() else "day %d, %s" % [d, hm]
