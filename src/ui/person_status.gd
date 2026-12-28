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
	var r := state.get_room(p.room_id)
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


static func activity(p: Person) -> String:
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
	return "In the café"


## The inspector's details (the name is the panel's title).
static func describe(sim: TowerSim, state: TowerState, p: Person) -> String:
	var lines: Array[String] = []
	match p.kind:
		Person.Kind.FOUNDER:
			lines.append("Founder of the tower. His name is permanent.")
			lines.append("Today: %s" % place(state, p))
		Person.Kind.WORKER:
			lines.append("Office worker")
			lines.append("Works in: %s" % place(state, p))
		Person.Kind.RESIDENT:
			lines.append("Resident")
			lines.append("Lives in: %s" % place(state, p))
		_:
			lines.append("Visitor (leaves after the visit, so cannot be named)")
			lines.append("Visiting: %s" % place(state, p))
	lines.append("Now: %s" % activity(p))
	if sim.can_rename(p):
		lines.append("Name: up to %d letters, digits, spaces and ' . & -" % TowerSim.MAX_NAME_LENGTH)
	return "\n".join(lines)


## One Find result: name, role and place, so people with the same name can be told apart.
static func result_line(sim: TowerSim, state: TowerState, p: Person) -> String:
	return "%s — %s, %s · %s" % [sim.person_name(p), role(p), place(state, p), activity(p)]
