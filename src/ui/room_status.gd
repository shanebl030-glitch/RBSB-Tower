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
		var n := 0
		for p: Person in sim.people.values():
			if p.state == Person.State.ON_STAIRS:
				var leg := p.current_leg()
				if leg != null and leg.link_id == room.id:
					n += 1
		lines.append("People on these stairs: %d" % n)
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
			total += 1
			if p.state == Person.State.IN_ROOM:
				home += 1
		if t.occupants > 0:
			var who := "Residents at home" if t.category == TowerSim.RESIDENTIAL_CATEGORY else "Staff at work"
			lines.append("%s: %d of %d" % [who, home, total])
		if t.capacity > 0:
			lines.append("Visitors here now: %d" % visitors)
		if sim.unreachable_rooms.has(room.id):
			lines.append("Nobody can reach this room: connect its floor to a ground-floor lobby with stairs or a lift.")
	return "\n".join(lines)
