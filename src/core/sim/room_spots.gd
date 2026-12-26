## Places for people inside rooms (P3.1, docs/P3-PROPOSAL.md 9.1). The simulation only needs which
## spot numbers are legal and who owns which; where each spot is drawn is the room art's business
## (RoomArt.spot_foot), from the same numbering. Created By Shane BlackbuRn
class_name RoomSpots
extends RefCounted

## Café guests take the lowest free spot: seats first, then an unbounded sequence of standing
## places (no capacity is imposed in P3.1). This bounds what a save may hold.
const MAX_SHARED_SPOTS := 4096
## Café seats drawn before the standing places begin.
const CAFE_SEATS := 8


## Rooms whose people each own one spot (offices: desks; apartments: places at home).
static func owns_spots(t: RoomType) -> bool:
	return t.occupants > 0


## Rooms whose guests share spots (cafés).
static func shares_spots(t: RoomType) -> bool:
	return t.occupants <= 0 and t.capacity > 0


static func is_legal(t: RoomType, spot: int) -> bool:
	if owns_spots(t):
		return spot >= 0 and spot < t.occupants
	if shares_spots(t):
		return spot >= 0 and spot < MAX_SHARED_SPOTS
	return false
