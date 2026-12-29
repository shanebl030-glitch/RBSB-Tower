## M1 (docs/FOUNDER-MANAGER-PROPOSAL.md, approved 8169883813): one person's current outing, a
## destination with a dwell time and a reason. Keyed by person and independent of person kind, so
## staggered lunches (L1) can reuse it; in M1 only the founder has one. Plain data; TowerSim and
## FounderDay decide. The reason is a code plus up to three numbers; text is made by the
## inspector only, so a save never holds free text. Created By Shane BlackbuRn
class_name Outing
extends RefCounted

enum Task { OFFICE, ROUND, INVESTIGATE, BREAK }
## Why he is going (or staying). Appended only; the saved values never change meaning.
enum Reason { DESK, LOBBY_DESK, FINAL_STINT, ROUND, NEW_ROOM, QUEUE, VACANT, CUT_OFF, CROWDED_CAFE, LUNCH, BREAK }

const MAX_DETAIL := 3

var person_id: int
var task: Task = Task.OFFICE
## The room he is heading for or standing in.
var room_id: int
## A point inside the room to stand at (a lift landing), in network x units; -1 = the room's own
## arrival point.
var goal_x: int = -1
## The tick the dwell ends; -1 while still on the way.
var until: int = -1
var reason: Reason = Reason.DESK
## Seconds to stay once there.
var dwell: int = 0
## Up to three numbers for the reason (a shaft, a floor, a count, a room, a break number).
var detail: Array[int] = []


func _init(p_person: int, p_task: Task, p_room: int, p_reason: Reason, p_dwell: int, p_detail: Array[int] = [], p_goal_x: int = -1) -> void:
	person_id = p_person
	task = p_task
	room_id = p_room
	reason = p_reason
	dwell = p_dwell
	detail = p_detail.duplicate()
	goal_x = p_goal_x


func to_array() -> Array:
	return [person_id, int(task), room_id, goal_x, until, int(reason), dwell, Array(detail)]
