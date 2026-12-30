## Outcome of a construction, demolition, undo or redo request.
##
## Failed results never change the tower. `message` is player-facing; `code` is stable for tests.
class_name ActionResult
extends RefCounted

enum Code {
	OK,
	UNKNOWN_TYPE,
	OUT_OF_BOUNDS,
	FLOOR_NOT_ALLOWED,
	OVERLAP,
	UNSUPPORTED,
	INSUFFICIENT_FUNDS,
	NOT_FOUND,
	SUPPORTS_ROOMS_ABOVE,
	NOTHING_TO_UNDO,
	NOTHING_TO_REDO,
	INVALID_STATE,
	## M3: a room type limited to N per tower (the Manager's Office: one).
	LIMIT_REACHED,
	## The action is valid but would push a money value past GameRules.MAX_MONEY, making the
	## game unsaveable. Rejected without changing anything.
	ACCOUNT_LIMIT,
	## U3-E: the change would leave a connected lobby without an entrance (2 free adjacent bays).
	NO_ENTRANCE,
	## U4: a lift shaft would come closer than GameRules.lift_min_gap_bays to another on a
	## floor they share (older closer pairs are grandfathered, never extended).
	LIFT_TOO_CLOSE,
	## U4: a room would be left with no floor space that no lift shaft covers.
	NO_FLOOR_SPACE,
	## U4d: moving a stair flight would leave a room that people can reach now unreachable.
	CUTS_OFF,
	## U4d: someone is on (or crossing) the stair flight; it can move once it is clear.
	FLIGHT_BUSY,
	## IS1: a stair flight would cost a room some of its places (desks, seats, home places, the
	## Manager's desk); refused rather than lose any.
	ROOM_LOSES_PLACES,
}

var code: Code = Code.OK
var message: String = ""
## Money change applied (negative = spent). Zero on failure.
var money_delta: int = 0
## Room created or removed, when applicable.
var room: RoomInstance = null
## Lift shaft resizes: ledger parts (for exact undo) and the shaft before the change.
var spent: int = 0
var refunded: int = 0
var previous: RoomInstance = null
## Connected-lobby demolition (slice L): every section the action removes (or would remove), sorted
## by bay, and on refusal every structure in the way, sorted by id.
var rooms: Array[RoomInstance] = []
var blockers: Array[RoomInstance] = []


static func success(p_message: String, p_delta: int = 0, p_room: RoomInstance = null) -> ActionResult:
	var r := ActionResult.new()
	r.message = p_message
	r.money_delta = p_delta
	r.room = p_room
	return r


static func failure(p_code: Code, p_message: String) -> ActionResult:
	var r := ActionResult.new()
	r.code = p_code
	r.message = p_message
	return r


func is_ok() -> bool:
	return code == Code.OK
