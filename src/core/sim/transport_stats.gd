## B3.1 (docs/B3-TRANSPORT-PROPOSAL.md): today's lift waits for the player, observed from the
## simulation's instrumentation signals (`transferred`, `ticked`). Never saved and never read by
## the simulation, so attaching it changes nothing (tested). A game loaded mid-day is counted from
## the moment it was loaded, and says so ("partial").
##
## Waits use the game's own definition (time in the queue, counted at boarding; the founder is not
## counted, as in the day book). Kept per day: every wait, the waits by hour of boarding, and the
## longest queue at each shaft with the first tick it was reached. The previous day's summary is
## kept when the day changes.
## Created By Shane BlackbuRn
class_name TransportStats
extends RefCounted

## A wait longer than this is reported as a long wait (2 minutes).
const LONG_WAIT_TICKS := 120

var sim: TowerSim
var day: int = 0
## The tick counting began for `day` (its midnight, or the moment the game was loaded).
var counted_from: int = 0
var _waits: PackedInt32Array = []
var _by_hour: Dictionary[int, PackedInt32Array] = {}
var _peaks: Dictionary[int, Vector2i] = {}
var _yesterday: Dictionary = {}


func _init(p_sim: TowerSim) -> void:
	sim = p_sim
	day = sim.day()
	counted_from = sim.now()
	sim.transferred.connect(_on_transfer)
	sim.ticked.connect(_on_tick)


## Stops observing (the game swaps simulations on load and new game).
func detach() -> void:
	if sim.transferred.is_connected(_on_transfer):
		sim.transferred.disconnect(_on_transfer)
	if sim.ticked.is_connected(_on_tick):
		sim.ticked.disconnect(_on_tick)


func today_waits() -> PackedInt32Array:
	return _waits.duplicate()


func yesterday() -> Dictionary:
	return _yesterday


## Today so far: n, mean, p50, p95, max (ticks), long_share (0..1), busiest_hour (-1 if none),
## by_hour {hour: {n, p50, p95, max}}, peaks {lift id: Vector2i(queue, tick)}, day, partial,
## counted_from.
func summary() -> Dictionary:
	var s := _stats(_waits)
	var hours := {}
	var busiest := -1
	var busiest_p95 := -1
	var keys := _by_hour.keys()
	keys.sort()
	for h: int in keys:
		var hs := _stats(_by_hour[h])
		hours[h] = {"n": hs["n"], "p50": hs["p50"], "p95": hs["p95"], "max": hs["max"]}
		if int(hs["p95"]) > busiest_p95:
			busiest_p95 = int(hs["p95"])
			busiest = h
	s["by_hour"] = hours
	s["busiest_hour"] = busiest
	s["peaks"] = _peaks.duplicate()
	s["day"] = day
	s["counted_from"] = counted_from
	s["partial"] = counted_from > sim.day_start(day)
	return s


static func _stats(values: PackedInt32Array) -> Dictionary:
	var v := values.duplicate()
	v.sort()
	var n := v.size()
	if n == 0:
		return {"n": 0, "mean": 0, "p50": 0, "p95": 0, "max": 0, "long_share": 0.0}
	var total := 0
	var long := 0
	for x in v:
		total += x
		if x > LONG_WAIT_TICKS:
			long += 1
	var at := func(q: float) -> int: return v[clampi(int(ceil(q * n)) - 1, 0, n - 1)]
	return {"n": n, "mean": total / n, "p50": at.call(0.5), "p95": at.call(0.95), "max": v[n - 1],
		"long_share": float(long) / n}


func _sync_day() -> void:
	var d := sim.day()
	if d == day:
		return
	_yesterday = summary()
	day = d
	counted_from = sim.day_start(d)
	_waits = []
	_by_hour = {}
	_peaks = {}


func _on_transfer(person_id: int, _car_id: int, _floor: int, boarded: bool, tick: int) -> void:
	if not boarded:
		return
	_sync_day()
	var p: Person = sim.people.get(person_id)
	if p == null or p.kind == Person.Kind.FOUNDER:
		return
	var w := tick - p.wait_since
	_waits.append(w)
	var hour := (tick - sim.day_start(day)) / 3600
	if not _by_hour.has(hour):
		_by_hour[hour] = PackedInt32Array()
	_by_hour[hour].append(w)


func _on_tick(tick: int) -> void:
	_sync_day()
	for lid: int in sim.cars:
		var q := (sim.cars[lid] as LiftCar).waiting_count()
		if q > _peaks.get(lid, Vector2i.ZERO).x:
			_peaks[lid] = Vector2i(q, tick)
