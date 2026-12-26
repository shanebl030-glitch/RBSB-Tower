## U2: what dragging one end of a lift shaft to a floor would do, without changing anything.
## Walks floor by floor from the current end towards the requested floor and keeps the largest
## span the tower allows (every step through TowerState.check_resize, the same check the
## inspector buttons and the resize itself use). Records the exact price or refund of that span,
## the first floor that could not be added or removed, a plain reason, and the unit in the way.
## Created By Shane BlackbuRn
class_name ShaftResizePlan
extends RefCounted

enum End { TOP, BOTTOM }

const NO_FLOOR := -9999

var room_id: int = -1
var end: End = End.TOP
## The floor the handle was dragged to (may lie outside the plot).
var requested_floor: int = 0
## The shaft as it is now.
var old_bottom: int = 0
var old_height: int = 0
## The largest legal span towards the requested floor (equal to the old one when nothing changes).
var bottom: int = 0
var height: int = 0
var changed: bool = false
## Net money change of committing the span: negative to spend, positive for a refund.
var money_delta: int = 0
## First floor that could not be added (extending) or removed (shortening), or NO_FLOOR.
var blocked_floor: int = NO_FLOOR
var reason: String = ""
## Room standing in the way of an extension, for highlighting (-1: none).
var blocker_id: int = -1
## True when the drag points outwards (more floors), false when it points inwards.
var extending: bool = false


static func make(state: TowerState, p_room_id: int, p_end: End, target_floor: int) -> ShaftResizePlan:
	var plan := ShaftResizePlan.new()
	plan.room_id = p_room_id
	plan.end = p_end
	plan.requested_floor = target_floor
	var room := state.get_room(p_room_id)
	if room == null or not state.rules.get_type(room.type_id).is_lift():
		plan.reason = "There is no lift shaft there."
		return plan
	plan.old_bottom = room.floor_index
	plan.old_height = room.height
	plan.bottom = room.floor_index
	plan.height = room.height
	var from := room.top_floor() if p_end == End.TOP else room.floor_index
	if target_floor == from:
		return plan
	var dir := 1 if target_floor > from else -1
	var extending := (dir > 0) == (p_end == End.TOP)
	plan.extending = extending
	for k in range(1, absi(target_floor - from) + 1):
		var new_end := from + k * dir
		var b := room.floor_index if p_end == End.TOP else new_end
		var t := new_end if p_end == End.TOP else room.top_floor()
		var h := t - b + 1
		var check := state.check_resize(room.id, b, h) if h >= 1 else \
				ActionResult.failure(ActionResult.Code.OUT_OF_BOUNDS, "")
		if check.is_ok():
			plan.bottom = b
			plan.height = h
			plan.changed = true
			plan.money_delta = check.money_delta
			continue
		# Extending: the floor being added. Shortening: the floor that would be removed.
		plan.blocked_floor = new_end if extending else new_end - dir
		plan.reason = _reason(state, room, check, plan.blocked_floor, extending, h)
		if check.code == ActionResult.Code.OVERLAP:
			plan.blocker_id = _occupant(state, room, plan.blocked_floor)
		break
	return plan


static func _occupant(state: TowerState, room: RoomInstance, floor_index: int) -> int:
	for b in range(room.bay, room.end_bay()):
		var r := state.room_at(b, floor_index)
		if r != null and r.id != room.id:
			return r.id
	return -1


static func _reason(state: TowerState, room: RoomInstance, check: ActionResult, floor_index: int, extending: bool, h: int) -> String:
	var rules := state.rules
	var t := rules.get_type(room.type_id)
	if not extending and h < t.min_height:
		return "%s must span at least %d floors." % [t.display_name, t.min_height]
	match check.code:
		ActionResult.Code.UNSUPPORTED:
			if not extending and room.floor_index <= 0:
				return "Nothing is built under floor %s to hold the shaft up." % Floors.label(floor_index + 1)
		ActionResult.Code.OVERLAP:
			var other := state.get_room(_occupant(state, room, floor_index))
			if other != null:
				return "%s on floor %s is in the way." % [rules.get_type(other.type_id).display_name, Floors.label(floor_index)]
		ActionResult.Code.OUT_OF_BOUNDS, ActionResult.Code.FLOOR_NOT_ALLOWED:
			var highest := mini(t.max_floor, rules.floor_count - 1)
			var lowest := maxi(t.min_floor, -rules.basement_floors)
			if floor_index > highest:
				return "The highest floor a %s can reach is %s." % [t.display_name, Floors.label(highest)]
			if floor_index < lowest:
				return "The deepest floor a %s can reach is %s." % [t.display_name, Floors.label(lowest)]
	return check.message


func top() -> int:
	return bottom + height - 1


func old_top() -> int:
	return old_bottom + old_height - 1


## Floors the committed span adds, lowest first.
func added_floors() -> Array[int]:
	var out: Array[int] = []
	for f in range(bottom, top() + 1):
		if f < old_bottom or f > old_top():
			out.append(f)
	return out


## Floors the committed span removes, lowest first.
func removed_floors() -> Array[int]:
	var out: Array[int] = []
	for f in range(old_bottom, old_top() + 1):
		if f < bottom or f > top():
			out.append(f)
	return out


## True when the drag asked for more than can be done (something stopped it on the way).
func partial() -> bool:
	return blocked_floor != NO_FLOOR


## One or two lines for the cursor tip: the span that will be committed and its price, then,
## if it stops short, where and why.
func summary(display_name: String) -> String:
	var lines: Array[String] = []
	if changed:
		var verb := "Extend" if height > old_height else "Shorten"
		var n := absi(height - old_height)
		lines.append("%s %s to floors %s–%s (%d floor%s): %s" % [verb, display_name, Floors.label(bottom),
				Floors.label(top()), n, "" if n == 1 else "s", Money.format_signed(money_delta)])
	elif not partial():
		lines.append("%s: floors %s–%s. Drag up or down to change them." % [display_name, Floors.label(bottom), Floors.label(top())])
	else:
		lines.append("%s stays at floors %s–%s" % [display_name, Floors.label(bottom), Floors.label(top())])
	if partial():
		var reached := top() if end == End.TOP else bottom
		if changed:
			lines.append("stops at floor %s · floor %s: %s" % [Floors.label(reached), Floors.label(blocked_floor), reason])
		else:
			lines.append("Cannot %s: %s" % ["extend" if extending else "shorten", reason])
	return "\n".join(lines)
