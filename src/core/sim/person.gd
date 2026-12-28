## One person in the simulation (see docs/SIMULATION.md). Plain data; TowerSim moves them.
class_name Person
extends RefCounted

## FOUNDER (F1, PR #3 decision 8133943552): the one persistent founder, Shano. Never created by
## the occupancy or visitor rules, never more than one, the same id on every visit (TowerSim).
enum Kind { WORKER, RESIDENT, VISITOR, FOUNDER }
enum State { AWAY, WALKING, WAITING, RIDING, ON_STAIRS, IN_ROOM }

var id: int
var kind: Kind
## The room they work in, live in or visit.
var room_id: int
var state: State = State.AWAY
var floor: int = 0
var x: int = 0
## Current route and the leg being followed.
var legs: Array[TransportNetwork.Leg] = []
var leg_index: int = 0
## True while heading out to the street; false while heading to their room.
var leaving: bool = false
## ON_STAIRS: ticks left on the flight. IN_ROOM/AWAY: the tick they next set off (-1 = none).
var timer: int = 0
var next_tick: int = -1
## WAITING (and RIDING): the tick they joined the lift queue. Their wait is counted when they board.
var wait_since: int = 0
## RIDING: the tick they boarded (-1 = not riding, or unknown for a rider in a save from before
## schema 5: that ride's time is then not recorded rather than guessed).
var boarded_at: int = -1
## Travelling: the tick the current trip began (-1 = not travelling, or unknown after upgrading
## an older save: that trip's duration is then not recorded).
var trip_since: int = -1
## IN_ROOM: the spot they hold in their room (RoomSpots), from arriving until setting off; -1
## otherwise. Read by drawing only; no simulation decision uses it (P3.1 is behaviour-neutral).
var spot: int = -1
## IN_ROOM: the tick they came in through the door, or last failed to set off (drawing walks them
## between the door and their spot from then); -1 = already in place (staged or upgraded save).
var room_since: int = -1
## B3.2: re-chose their route at a lift landing and is on the way to the new one; that next
## lift leg is joined without a second re-check (cleared as it starts). Saved (format 11).
var lift_rechosen: bool = false


func _init(p_id: int, p_kind: Kind, p_room: int) -> void:
	id = p_id
	kind = p_kind
	room_id = p_room


## Workers and residents: the people who belong to a unit (counted as population, own a spot).
func is_tenant() -> bool:
	return kind == Kind.WORKER or kind == Kind.RESIDENT


func current_leg() -> TransportNetwork.Leg:
	return legs[leg_index] if leg_index < legs.size() else null


## Direction a waiting or riding person travels: +1 up, -1 down.
func lift_direction() -> int:
	var leg := current_leg()
	if leg == null:
		return 0
	return signi(leg.to_floor - leg.floor)
