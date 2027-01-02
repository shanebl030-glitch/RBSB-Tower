## The tower's daily accounts and statistics (see docs/SIMULATION.md, "Occupancy and the daily
## accounts"). Collects what happens during the day (café visitors served, trips, lift waits,
## move-ins) and keeps a closing report for each of the last HISTORY_DAYS days. Plain data:
## TowerSim fills it and closes each day at midnight; it is saved inside the simulation block.
class_name DayBook
extends RefCounted

## Closed days kept (four weeks: enough for a daily table and two weekly totals).
const HISTORY_DAYS := 28
## Keys of a closing report, in save order. Money values are whole dollars; times are seconds.
## avg_wait/max_wait: time queueing for a lift, counted when boarding. avg_ride/max_ride: boarding
## to getting off. avg_trip: whole completed trips (door to door). replans: trips re-planned on
## the way (a lift or floor changed under them); abandoned: trips given up (no way on).
const REPORT_INT_KEYS: Array[String] = [
	"day", "unpaid", "income_booked", "expenses_booked", "balance", "staff", "residents",
	"visitors", "trips", "avg_wait", "max_wait", "move_ins", "move_outs",
	"avg_ride", "max_ride", "avg_trip", "replans", "abandoned", "wait_basis",
	"lunch_guests", "lunch_income",
]
## L1 (format 16): office workers served lunch in the tower's cafés, and what they paid (included
## in the café's income as well). SaveCodec supplies 0 for days closed before format 16.
const LUNCH_REPORT_KEYS: Array[String] = ["lunch_guests", "lunch_income"]
## How a report's travel figures were obtained (its "wait_basis").
## LEGACY: a day closed before save schema 5. Its avg_wait/max_wait included the ride (they
## were measured to getting off), and the keys in LEGACY_UNKNOWN_KEYS were not recorded (-1).
const WAIT_LEGACY := 0
## MEASURED: every figure measured as described above for the whole day.
const WAIT_MEASURED := 1
## PARTIAL: the day an older save was upgraded: only events after loading were counted (riders
## already in a car and trips already under way when it was saved are left out, not guessed).
const WAIT_PARTIAL := 2
const LEGACY_UNKNOWN_KEYS: Array[String] = ["avg_ride", "max_ride", "avg_trip", "replans", "abandoned"]
## Per room type: income, expenses, units let and units built.
const REPORT_TYPE_KEYS: Array[String] = ["income", "expenses", "let", "units"]
## Names of today_array()'s entries, in order (documentation and validation messages).
const TODAY_KEYS: Array[String] = ["trips", "wait_total", "waits", "max_wait", "move_ins",
	"ride_total", "rides", "max_ride", "trip_time_total", "timed_trips", "replans", "abandoned",
	"wait_basis"]

# --- today so far (reset when the day closes) ---
## Café room id -> visitors served today.
var visits: Dictionary[int, int] = {}
## L1: café room id -> office workers served lunch there today (kept apart from visitors).
var lunch_visits: Dictionary[int, int] = {}
## Hotfix (James 8293104018): takings today of cafés that have since been demolished, by the gone
## room's id -> [type id, visitors, lunch guests]. They are paid at close like any café's, so a
## demolition never drops what was earned (and the id-keyed maps above only name rooms that exist).
## Undo (which brings the same id back) returns them to the maps. Saved only in format 19.
var closed: Dictionary[int, Array] = {}
var trips: int = 0
var wait_total: int = 0
var waits: int = 0
var max_wait: int = 0
var move_ins: int = 0
var ride_total: int = 0
var rides: int = 0
var max_ride: int = 0
## Completed trips whose start is known (trips counts every completed trip).
var trip_time_total: int = 0
var timed_trips: int = 0
var replans: int = 0
var abandoned: int = 0
## WAIT_MEASURED, or WAIT_PARTIAL on the day an older save was upgraded.
var wait_basis: int = WAIT_MEASURED

## Closing reports, oldest first. Each is a Dictionary with REPORT_INT_KEYS (ints) and
## REPORT_TYPE_KEYS (Dictionary[String, int] by room type id).
var history: Array[Dictionary] = []


func record_visit(room_id: int) -> void:
	visits[room_id] = visits.get(room_id, 0) + 1


func record_lunch(room_id: int) -> void:
	lunch_visits[room_id] = lunch_visits.get(room_id, 0) + 1


func record_trip() -> void:
	trips += 1


func record_wait(ticks: int) -> void:
	wait_total += ticks
	waits += 1
	max_wait = maxi(max_wait, ticks)


func record_ride(ticks: int) -> void:
	ride_total += ticks
	rides += 1
	max_ride = maxi(max_ride, ticks)


func record_trip_time(ticks: int) -> void:
	trip_time_total += ticks
	timed_trips += 1


func record_replan() -> void:
	replans += 1


func record_abandoned() -> void:
	abandoned += 1


func average_wait() -> int:
	return wait_total / waits if waits > 0 else 0


func average_ride() -> int:
	return ride_total / rides if rides > 0 else 0


func average_trip() -> int:
	return trip_time_total / timed_trips if timed_trips > 0 else 0


## Writes today's travel figures into a closing report.
func fill_travel(r: Dictionary) -> void:
	r["trips"] = trips
	r["avg_wait"] = average_wait()
	r["max_wait"] = max_wait
	r["avg_ride"] = average_ride()
	r["max_ride"] = max_ride
	r["avg_trip"] = average_trip()
	r["replans"] = replans
	r["abandoned"] = abandoned
	r["wait_basis"] = wait_basis


## Appends a closed day's report (dropping the oldest beyond HISTORY_DAYS) and starts a new day.
func close(report: Dictionary) -> void:
	history.append(report)
	while history.size() > HISTORY_DAYS:
		history.pop_front()
	visits.clear()
	lunch_visits.clear()
	closed.clear()
	trips = 0
	wait_total = 0
	waits = 0
	max_wait = 0
	move_ins = 0
	ride_total = 0
	rides = 0
	max_ride = 0
	trip_time_total = 0
	timed_trips = 0
	replans = 0
	abandoned = 0
	wait_basis = WAIT_MEASURED


func last_report() -> Dictionary:
	return history[-1] if not history.is_empty() else {}


## Sum of the last `days` reports: the ints in REPORT_INT_KEYS that add up (money and counts) and
## the per-type income and expenses. Returns {} when there is no history.
func totals(days: int) -> Dictionary:
	var out := {"days": 0, "income_booked": 0, "expenses_booked": 0, "unpaid": 0, "visitors": 0,
		"trips": 0, "move_ins": 0, "move_outs": 0, "lunch_guests": 0, "lunch_income": 0, "income": {}, "expenses": {}}
	var from := maxi(history.size() - days, 0)
	for i in range(from, history.size()):
		var r := history[i]
		out["days"] += 1
		for k: String in ["income_booked", "expenses_booked", "unpaid", "visitors", "trips", "move_ins", "move_outs", "lunch_guests", "lunch_income"]:
			out[k] += int(r[k])
		for k: String in ["income", "expenses"]:
			var by: Dictionary = out[k]
			for type_id: String in r[k]:
				by[type_id] = by.get(type_id, 0) + int(r[k][type_id])
	return out


## Saveable form (see SimRestore for validation).
func to_dict() -> Dictionary:
	var v: Array = []
	var ids: Array[int] = []
	ids.assign(visits.keys())
	ids.sort()
	for id: int in ids:
		v.append([id, visits[id]])
	var h: Array = []
	for r: Dictionary in history:
		h.append(r.duplicate(true))
	var lv: Array = []
	var lids: Array[int] = []
	lids.assign(lunch_visits.keys())
	lids.sort()
	for id: int in lids:
		lv.append([id, lunch_visits[id]])
	var cl: Array = []
	var cids: Array[int] = []
	cids.assign(closed.keys())
	cids.sort()
	for id: int in cids:
		cl.append([id, closed[id][0], closed[id][1], closed[id][2]])
	return {"visits": v, "today": today_array(), "history": h, "lunch_visits": lv, "closed": cl}


## Whether today's accounts hold takings of a demolished café (a save is then written as format 19).
func has_closed() -> bool:
	return not closed.is_empty()


## Visitors and lunch guests today of cafés that have been demolished since.
func closed_takings_count() -> Vector2i:
	var n := Vector2i.ZERO
	for e: Array in closed.values():
		n += Vector2i(int(e[1]), int(e[2]))
	return n


## Today's figures in save order (TODAY_KEYS).
func today_array() -> Array:
	return [trips, wait_total, waits, max_wait, move_ins, ride_total, rides, max_ride,
		trip_time_total, timed_trips, replans, abandoned, wait_basis]


## Sum of a per-type dictionary.
static func sum_of(by_type: Dictionary) -> int:
	var n := 0
	for k: String in by_type:
		n += int(by_type[k])
	return n
