## U4c transport measurement harness (docs/RETROFIT-PROPOSAL.md §10). Test tooling only: tools/
## is not exported, and nothing here changes the simulation. It listens to TowerSim.transferred
## (instrumentation that is never saved) and reads each car after every tick.
##
## Counted only after `warmup_end` (a tick): boardings and their waits (time in the queue, the
## game's own definition), by floor and direction; boardings per lift per hour; full-car
## pass-bys (a car at a floor, full, while someone waits there to go its way: counted once per
## floor the car reaches); the ages of everyone still waiting, sampled every minute; completed,
## abandoned and re-planned trips (from the day book's running counts), trips still pending at the
## start and end, and departures = completed + abandoned + pending at the end - pending at the start.
## Created By Shane BlackbuRn
extends RefCounted

var sim: TowerSim
var warmup_end: int
var _waits: PackedInt32Array = []
var _by_floor_dir: Dictionary = {} # "floor:dir" -> PackedInt32Array
var _per_lift_hour: Dictionary = {} # lift id -> Array[int] by hour since warm-up end
var _ages: PackedInt32Array = []
var _passbys := 0
var _last_floor: Dictionary = {} # lift id -> floor it was last counted at (or NO_FLOOR)
var _started := false
var _pending_start := 0
var _book_start := {}
var _days_closed := 0
var _closed_totals := {"trips": 0, "replans": 0, "abandoned": 0}
var _last_day := -1


func _init(p_sim: TowerSim, p_warmup_end: int) -> void:
	sim = p_sim
	warmup_end = p_warmup_end
	sim.transferred.connect(_on_transfer)


## Ticks the simulation `ticks` times, observing every tick.
func run(ticks: int) -> void:
	for i in ticks:
		sim.tick()
		_observe()


## The measured window is (warmup_end, horizon]: the warm-up's last tick is not counted.
func _measuring() -> bool:
	return sim.now() > warmup_end


func _book_now() -> Dictionary:
	var b := sim.book
	return {"trips": b.trips, "replans": b.replans, "abandoned": b.abandoned}


func _pending() -> int:
	var n := 0
	for p: Person in sim.people.values():
		if p.trip_since >= 0:
			n += 1
	return n


func _observe() -> void:
	if not _measuring():
		return
	var t := sim.now()
	if not _started:
		_started = true
		_pending_start = _pending()
		_book_start = _book_now()
		_last_day = sim.day()
	# The day book resets at midnight: bank the closed day's counts.
	if sim.day() != _last_day:
		var h: Dictionary = sim.book.history[-1]
		var start: Dictionary = _book_start
		for k: String in _closed_totals:
			_closed_totals[k] = int(_closed_totals[k]) + int(h[k]) - int(start.get(k, 0))
		_book_start = {"trips": 0, "replans": 0, "abandoned": 0}
		_last_day = sim.day()
	for lid: int in sim.cars:
		var car: LiftCar = sim.cars[lid]
		if not car.at_floor():
			_last_floor.erase(lid)
			continue
		var f := car.floor_index()
		if _last_floor.get(lid, LiftCar.NO_FLOOR) == f:
			continue
		_last_floor[lid] = f
		if car.passengers.size() < car.capacity or car.dir == 0:
			continue
		for pid in car.waiting.get(f, []):
			var p: Person = sim.people.get(pid)
			if p != null and p.lift_direction() == car.dir:
				_passbys += 1
				break
	if (t - warmup_end) % 60 == 0:
		for p: Person in sim.people.values():
			if p.state == Person.State.WAITING:
				_ages.append(t - p.wait_since)


func _on_transfer(person_id: int, car_id: int, floor: int, boarded: bool, tick: int) -> void:
	if not boarded or tick <= warmup_end:
		return
	var p: Person = sim.people.get(person_id)
	if p == null or p.kind == Person.Kind.FOUNDER:
		return # the game's own wait figures leave the founder out (F1), and so does this
	var waited := tick - p.wait_since
	_waits.append(waited)
	var key := "%d:%d" % [floor, p.lift_direction()]
	var list: PackedInt32Array = _by_floor_dir.get(key, PackedInt32Array())
	list.append(waited) # packed arrays are values: store the grown copy back
	_by_floor_dir[key] = list
	var hour := (tick - warmup_end - 1) / 3600
	var row: Array = _per_lift_hour.get(car_id, [])
	while row.size() <= hour:
		row.append(0)
	row[hour] += 1
	_per_lift_hour[car_id] = row


static func percentiles(values: PackedInt32Array) -> Dictionary:
	var v := values.duplicate()
	v.sort()
	var n := v.size()
	if n == 0:
		return {"n": 0, "p50": 0, "p90": 0, "p99": 0, "max": 0, "mean": 0.0}
	var at := func(q: float) -> int: return v[clampi(int(ceil(q * n)) - 1, 0, n - 1)]
	var total := 0
	for x in v:
		total += x
	return {"n": n, "p50": at.call(0.5), "p90": at.call(0.9), "p99": at.call(0.99), "max": v[n - 1],
		"mean": snappedf(float(total) / n, 0.1)}


func report() -> Dictionary:
	var completed := 0
	var replans := 0
	var abandoned := 0
	var pending_end := 0
	if _started:
		var now_book := _book_now()
		completed = int(_closed_totals["trips"]) + int(now_book["trips"]) - int(_book_start["trips"])
		replans = int(_closed_totals["replans"]) + int(now_book["replans"]) - int(_book_start["replans"])
		abandoned = int(_closed_totals["abandoned"]) + int(now_book["abandoned"]) - int(_book_start["abandoned"])
		pending_end = _pending()
	var by := {}
	var keys := _by_floor_dir.keys()
	keys.sort()
	for k: String in keys:
		by[k] = percentiles(_by_floor_dir[k])
	var per_lift := {}
	var lids := _per_lift_hour.keys()
	lids.sort()
	for lid: int in lids:
		per_lift[str(lid)] = _per_lift_hour[lid]
	return {
		"warmup_end": warmup_end, "horizon": sim.now(),
		"boardings": _waits.size(), "wait": percentiles(_waits), "wait_by_floor_dir": by,
		"waiting_age": percentiles(_ages), "waiting_age_samples": _ages.size(),
		"completed": completed, "replans": replans, "abandoned": abandoned,
		"pending_start": _pending_start if _started else 0, "pending_end": pending_end,
		"departures": completed + abandoned + pending_end - (_pending_start if _started else 0),
		"full_car_passbys": _passbys, "per_lift_hour": per_lift,
	}
