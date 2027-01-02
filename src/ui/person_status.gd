## F2/N2: plain-text facts about one person for the inspector and the Find dialog, read from the
## simulation (nothing here changes it).
class_name PersonStatus
extends RefCounted


static func role(p: Person) -> String:
	match p.kind:
		Person.Kind.WORKER:
			return "Office worker"
		Person.Kind.RESIDENT:
			return "Resident"
		Person.Kind.FOUNDER:
			return "Founder"
	return "Visitor"


## "Office, Floor 3" for the person's own room (their office, home, café today).
static func place(state: TowerState, p: Person) -> String:
	return place_of_room(state, state.get_room(p.room_id))


## "Café, Floor 3" for room `r`.
static func place_of_room(state: TowerState, r: RoomInstance) -> String:
	if r == null:
		return "no room"
	var t := state.rules.get_type(r.type_id).display_name if state.rules.has_type(r.type_id) else r.type_id
	return "%s, %s" % [t, floor_title(r.floor_index)]


static func floor_title(floor_index: int) -> String:
	if floor_index == 0:
		return "Ground floor"
	if floor_index < 0:
		return "Basement %s" % Floors.label(floor_index)
	return "Floor %d" % floor_index


## `sim` given: an office worker's lunch break shows as "At lunch" (in the café) or "Lunch at the
## desk" while they are in a room; on the move, how they travel as for everyone.
static func activity(p: Person, sim: TowerSim = null) -> String:
	if sim != null and p.state == Person.State.IN_ROOM and sim.lunches.has(p.id):
		var l: Lunch = sim.lunches[p.id]
		if l.phase == Lunch.Phase.EATING:
			return "At lunch"
		if l.phase == Lunch.Phase.AT_DESK:
			return "Lunch at the desk"
	match p.state:
		Person.State.AWAY:
			return "Out of the building"
		Person.State.WALKING:
			return "Walking"
		Person.State.WAITING:
			return "Waiting for a lift"
		Person.State.RIDING:
			return "In a lift"
		Person.State.ON_STAIRS:
			return "On the stairs"
	match p.kind:
		Person.Kind.WORKER:
			return "At work"
		Person.Kind.RESIDENT:
			return "At home"
	if p.kind == Person.Kind.FOUNDER:
		return "In the building"
	return "In the café"


## M1: the founder's task, where he is going (or is) and why, in plain words.
static func founder_lines(sim: TowerSim, state: TowerState, p: Person) -> Array[String]:
	var out: Array[String] = []
	var o: Outing = sim.outings.get(p.id)
	if o == null:
		out.append("Task: deciding what to do next")
		out.append("At: %s" % place(state, p))
		return out
	var there := p.state == Person.State.IN_ROOM and p.room_id == o.room_id
	out.append("Task: %s" % task_name(o))
	out.append("%s %s" % ["At:" if there else "Heading for:", place(state, p)])
	out.append("Why: %s" % reason_text(sim, state, o))
	if there and o.until > sim.now():
		out.append("Until about %02d:%02d" % [(o.until % SimClock.SECONDS_PER_DAY) / 3600, (o.until % 3600) / 60])
	return out


static func task_name(o: Outing) -> String:
	match o.task:
		Outing.Task.OFFICE:
			return "Office work"
		Outing.Task.ROUND:
			return "Inspection round"
		Outing.Task.INVESTIGATE:
			return "Looking into a problem"
	return "Café break"


static func _shaft_name(state: TowerState, shaft_id: int) -> String:
	var r := state.get_room(shaft_id)
	return "the lift at bays %d–%d" % [r.bay, r.end_bay() - 1] if r != null else "a lift that has since gone"


static func reason_text(sim: TowerSim, state: TowerState, o: Outing) -> String:
	var d := o.detail
	match o.reason:
		Outing.Reason.DESK:
			var dr := state.get_room(o.room_id)
			if dr != null and FounderDay.is_manager_office(state.rules.get_type(dr.type_id)):
				return "Working in his office."
			return "Working at his desk."
		Outing.Reason.LOBBY_DESK:
			return "No office yet: working from the lobby."
		Outing.Reason.FINAL_STINT:
			return "Finishing the day at his desk before he goes home."
		Outing.Reason.ROUND:
			return "Checking on the tower's rooms."
		Outing.Reason.NEW_ROOM:
			return "Seeing the room built today."
		Outing.Reason.QUEUE:
			return "%d people were waiting for %s (%s)." % [d[2], _shaft_name(state, d[0]), floor_title(d[1])]
		Outing.Reason.VACANT:
			return "This unit is empty: seeing why it hasn't been let."
		Outing.Reason.CUT_OFF:
			return "Its tenants can't reach it from a lobby."
		Outing.Reason.CROWDED_CAFE:
			return "The café's %d seats were all taken." % RoomSpots.CAFE_SEATS
		Outing.Reason.LUNCH:
			return "Lunch break."
	return "Afternoon break."


## L1: an office worker's lunch break in plain words (one line), or "" when they have none now.
static func lunch_line(sim: TowerSim, state: TowerState, p: Person) -> String:
	var l: Lunch = sim.lunches.get(p.id)
	if l == null:
		return ""
	match l.phase:
		Lunch.Phase.GOING:
			return "Going to lunch: %s" % place_of_room(state, state.get_room(l.cafe_id))
		Lunch.Phase.EATING:
			return "At lunch: %s · until about %s" % [place_of_room(state, state.get_room(l.cafe_id)), _clock(l.until)]
		Lunch.Phase.RETURNING:
			return "Back from lunch: returning to the desk"
	return "Lunch at the desk until about %s: %s" % [_clock(l.until), lunch_why(l.why)]


## Why a worker lunches at the desk.
static func lunch_why(why: Lunch.Why) -> String:
	match why:
		Lunch.Why.ALL_FULL:
			return "every café is full."
		Lunch.Why.NO_CAFE:
			return "no café can be reached."
		Lunch.Why.CAFE_LOST:
			return "the café could no longer be reached."
		Lunch.Why.TOO_BUSY:
			return "the lift queues are too long to reach a café."
	return "by choice."


static func _clock(t: int) -> String:
	return "%02d:%02d" % [(t % SimClock.SECONDS_PER_DAY) / 3600, (t % 3600) / 60]


## The inspector's details (the name is the panel's title).
static func describe(sim: TowerSim, state: TowerState, p: Person) -> String:
	var lines: Array[String] = []
	match p.kind:
		Person.Kind.FOUNDER:
			lines.append("Founder of the tower. His name is permanent.")
			lines.append_array(founder_lines(sim, state, p))
		Person.Kind.WORKER:
			lines.append("Office worker")
			lines.append("Works in: %s" % place(state, p))
			var lunch := lunch_line(sim, state, p)
			if lunch != "":
				lines.append(lunch)
		Person.Kind.RESIDENT:
			lines.append("Resident")
			lines.append("Lives in: %s" % place(state, p))
		_:
			lines.append("Visitor (leaves after the visit, so cannot be named)")
			lines.append("Visiting: %s" % place(state, p))
	if not (p.kind == Person.Kind.FOUNDER and p.state == Person.State.IN_ROOM):
		lines.append("Now: %s" % activity(p, sim)) # (M1: in a room, his task lines say it all)
	if sim.can_rename(p):
		lines.append("Name: up to %d letters, digits, spaces and ' . & -" % TowerSim.MAX_NAME_LENGTH)
	return "\n".join(lines)


## One Find result: name, role and place, so people with the same name can be told apart.
static func result_line(sim: TowerSim, state: TowerState, p: Person) -> String:
	return "%s — %s, %s · %s" % [sim.person_name(p), role(p), place(state, p), activity(p, sim)]
