## L1 (docs/OFFICE-LUNCH-PROPOSAL.md, approved 8174395992; decisions in its §7): one office
## worker's lunch break, from setting off until back at the same desk. Plain data; TowerSim decides.
## The worker keeps their office as their room throughout: the café is where the lunch takes them.
## Saved in format 16. Created By Shane BlackbuRn
class_name Lunch
extends RefCounted

## GOING: on the way to the café. EATING: in the café until `until`. RETURNING: on the way back to
## the desk. AT_DESK: lunch at the desk until `until` (no café, all full, or the café was lost).
## Appended only; saved values never change meaning.
enum Phase { GOING, EATING, RETURNING, AT_DESK }
## Why a lunch is at the desk (NONE for a café lunch). Appended only.
enum Why { NONE, NO_CAFE, ALL_FULL, CAFE_LOST, TOO_BUSY }
## What TowerSim.lunch_logged reports. ABANDONED: they could not get back and left the building,
## the way stranded workers already do (they come back in as usual).
enum Event { SET_OFF, AT_CAFE, LEFT_CAFE, BACK, DESK_START, DESK_END, RECHOSE, ABANDONED }

## Lunch starts are spread over this window, roughly bell-shaped (the mean of two hashes) around
## its middle, 12:30.
const WINDOW_FROM := 11 * 3600 + 1800
const WINDOW_SPREAD := 7200
## A worker who comes in after their slot takes one soon after arriving, until this time.
const LATEST_START := 13 * 3600 + 45 * 60
## The gap after a late arrival before their lunch (spread so late arrivals don't move together).
const LATE_MIN := 300
const LATE_SPREAD := 900
## Time at the café, hashed: 30 to 60 game minutes. Travel is extra and real.
const LENGTH_MIN := 1800
const LENGTH_SPREAD := 1800
## The stay is cut short so that, at the speed they came, they are back at their desk by this time.
const RETURN_BY := 14 * 3600 + 1800
## But never shorter than this.
const MIN_STAY := 900
## The most cafés route-checked when choosing (the nearest by floor, then id).
const MAX_CANDIDATES := 4
## The longest a worker will travel to a café, by the route estimate with today's lift waits: past
## this (a jammed lift), they lunch at their desk rather than spend most of the break queuing.
const MAX_TRIP := 900
## Someone still waiting for a lift on their own floor this long after setting off for lunch gives
## up and lunches at the desk (a jammed lift: cars arriving full, which the estimate can miss).
const MAX_WAIT := 600
## A worker going to a café decides this long before leaving the desk (the record is GOING with
## `until` the moment they set off, the café's place held), so the people painter, told it is a
## departure, walks them to the door in time (longer than crossing the widest room: test).
const DECIDE_LEAD := 180
## How often (game seconds) those waiting for lunch are checked against MAX_WAIT.
const WAIT_CHECK := 30
## The cost, in route seconds, that one more person in a café adds to its score.
const CROWD_SECONDS := 20
const SALT := 0x1C0

var person_id: int
## The café (0 for a lunch at the desk).
var cafe_id: int = 0
var phase: Phase = Phase.GOING
## The tick the stay (or the lunch at the desk) ends; -1 while still on the way.
var until: int = -1
## Planned seconds at the café (or the desk).
var length: int = 0
## Served in a café (so a return trip ends the lunch, rather than starting one at the desk).
var eaten: bool = false
## Already chose a second café once (on finding the first full): never again.
var rechosen: bool = false
var why: Why = Why.NONE


func _init(p_person: int, p_cafe: int, p_phase: Phase, p_length: int, p_why: Why = Why.NONE) -> void:
	person_id = p_person
	cafe_id = p_cafe
	phase = p_phase
	length = p_length
	why = p_why


## True while the lunch takes them to (or keeps them in) the café.
func at_cafe_side() -> bool:
	return phase == Phase.GOING or phase == Phase.EATING


## Going to a café but still at the desk, setting off at `until` (DECIDE_LEAD after deciding).
func about_to_leave() -> bool:
	return phase == Phase.GOING and until >= 0


## [person id, café id, phase, until, length, eaten, rechosen, why] (format 16).
func to_array() -> Array:
	return [person_id, cafe_id, int(phase), until, length, int(eaten), int(rechosen), int(why)]
