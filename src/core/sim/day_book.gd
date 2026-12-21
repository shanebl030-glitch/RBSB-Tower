## The tower's daily accounts and statistics (see docs/SIMULATION.md, "Occupancy and the daily
## accounts"). Collects what happens during the day (café visitors served, trips, lift waits,
## move-ins) and keeps a closing report for each of the last HISTORY_DAYS days. Plain data:
## TowerSim fills it and closes each day at midnight; it is saved inside the simulation block.
class_name DayBook
extends RefCounted

## Closed days kept (four weeks: enough for a daily table and two weekly totals).
const HISTORY_DAYS := 28
## Keys of a closing report, in save order. Money values are whole dollars.
const REPORT_INT_KEYS: Array[String] = [
	"day", "unpaid", "income_booked", "expenses_booked", "balance", "staff", "residents",
	"visitors", "trips", "avg_wait", "max_wait", "move_ins", "move_outs",
]
## Per room type: income, expenses, units let and units built.
const REPORT_TYPE_KEYS: Array[String] = ["income", "expenses", "let", "units"]

# --- today so far (reset when the day closes) ---
## Café room id -> visitors served today.
var visits: Dictionary[int, int] = {}
var trips: int = 0
var wait_total: int = 0
var waits: int = 0
var max_wait: int = 0
var move_ins: int = 0

## Closing reports, oldest first. Each is a Dictionary with REPORT_INT_KEYS (ints) and
## REPORT_TYPE_KEYS (Dictionary[String, int] by room type id).
var history: Array[Dictionary] = []


func record_visit(room_id: int) -> void:
	visits[room_id] = visits.get(room_id, 0) + 1


func record_trip() -> void:
	trips += 1


func record_wait(ticks: int) -> void:
	wait_total += ticks
	waits += 1
	max_wait = maxi(max_wait, ticks)


func average_wait() -> int:
	return wait_total / waits if waits > 0 else 0


## Appends a closed day's report (dropping the oldest beyond HISTORY_DAYS) and starts a new day.
func close(report: Dictionary) -> void:
	history.append(report)
	while history.size() > HISTORY_DAYS:
		history.pop_front()
	visits.clear()
	trips = 0
	wait_total = 0
	waits = 0
	max_wait = 0
	move_ins = 0


func last_report() -> Dictionary:
	return history[-1] if not history.is_empty() else {}


## Sum of the last `days` reports: the ints in REPORT_INT_KEYS that add up (money and counts) and
## the per-type income and expenses. Returns {} when there is no history.
func totals(days: int) -> Dictionary:
	var out := {"days": 0, "income_booked": 0, "expenses_booked": 0, "unpaid": 0, "visitors": 0,
		"trips": 0, "move_ins": 0, "move_outs": 0, "income": {}, "expenses": {}}
	var from := maxi(history.size() - days, 0)
	for i in range(from, history.size()):
		var r := history[i]
		out["days"] += 1
		for k: String in ["income_booked", "expenses_booked", "unpaid", "visitors", "trips", "move_ins", "move_outs"]:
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
	return {"visits": v, "today": [trips, wait_total, waits, max_wait, move_ins], "history": h}


## Sum of a per-type dictionary.
static func sum_of(by_type: Dictionary) -> int:
	var n := 0
	for k: String in by_type:
		n += int(by_type[k])
	return n
