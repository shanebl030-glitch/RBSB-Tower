## Large-tower stage 0: measurement-only scaling probe (docs/LARGE-TOWER-REQUIREMENTS.md §4,
## SAFE-UPDATES-DESIGN §14.2). Test tooling only: tools/ is not exported, and nothing here changes
## the game. The plot size and the room types' floor limits are changed IN MEMORY on a copy of
## the rules, only to measure; the shipped rules and saves are untouched.
##
## Fixture per scale (synthetic, never anyone's save): lobbies across the ground floor; offices
## on the lower third, flats above; cafés on every basement floor; full-height lift shafts every
## 27 bays (one class of shaft, no sky lobbies: today's transport model, which is exactly what T1
## and the sky-lobby stage must change). People staged at full occupancy, then measured:
##   - build (restore) time, rooms, people;
##   - simulation cost per tick over the morning rush (07:30-08:30) and midday (12:00-12:30);
##   - save encode/decode time and size; static memory.
## Usage:  godot --headless --path . --script res://tools/scale_probe.gd -- [--scales=a,b,...]
##         [--rush-ticks=N] [--mid-ticks=N]
## Scales: today (64x30+3), a (96x60+6), b (128x100+15), c (192x100+15).
## Created By Shane BlackbuRn
extends SceneTree

const SCALES := {
	"today": [64, 30, 3], "a": [96, 60, 6], "b": [128, 100, 15], "c": [192, 100, 15],
}
const LIFT_EVERY := 27 # a 3-bay shaft, then a 24-bay band (24 = lcm of the 6, 8 and 12-bay rooms)
const BAND := 24


func _init() -> void:
	var wanted := ["today", "a", "b", "c"]
	var rush_ticks := 3600
	var mid_ticks := 1800
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--scales="):
			wanted = Array(a.trim_prefix("--scales=").split(","))
		elif a.begins_with("--rush-ticks="):
			rush_ticks = int(a.trim_prefix("--rush-ticks="))
		elif a.begins_with("--mid-ticks="):
			mid_ticks = int(a.trim_prefix("--mid-ticks="))
	print("SCALE-PROBE Godot %s, %s, %d CPU threads" % [Engine.get_version_info().string,
			OS.get_processor_name(), OS.get_processor_count()])
	for name: String in wanted:
		var dims: Array = SCALES[name]
		print("RESULT " + JSON.stringify(_probe(name, dims[0], dims[1], dims[2], rush_ticks, mid_ticks)))
	quit(0)


func _rules(width: int, floors: int, basements: int) -> GameRules:
	var rules := GameRules.load_default()
	rules.plot_width = width
	rules.floor_count = floors
	rules.basement_floors = basements
	for id: String in rules.type_ids():
		var t := rules.get_type(id)
		if t.min_floor < 0:
			t.min_floor = -basements
		if t.max_floor > 0:
			t.max_floor = floors - 1
		if t.is_lift():
			t.max_height = floors + basements
	return rules


func _build(rules: GameRules) -> TowerState:
	var s := TowerState.new(rules)
	var w := rules.plot_width
	var top := rules.floor_count - 1
	var bottom := -rules.basement_floors
	var n := 1
	var lift_bays: Array[int] = []
	var b := 0
	while b + 3 <= w:
		lift_bays.append(b)
		b += LIFT_EVERY
	var free_runs: Array[Vector2i] = [] # [start, end) between shafts
	var prev := 0
	for lb: int in lift_bays:
		if lb > prev:
			free_runs.append(Vector2i(prev, lb))
		prev = lb + 3
	if prev < w:
		free_runs.append(Vector2i(prev, w))
	for lb: int in lift_bays:
		_add(s, rules, n, "lift", lb, bottom, rules.floor_count + rules.basement_floors)
		n += 1
	var office_top := maxi(1, top / 3)
	for run: Vector2i in free_runs:
		var lw := rules.get_type("lobby").width_bays
		var end := run.x + ((run.y - run.x) / BAND) * BAND
		var x := run.x
		while x + lw <= end:
			_add(s, rules, n, "lobby", x, 0, 1)
			n += 1
			x += lw
		for f in range(1, top + 1):
			var t := "office" if f <= office_top else "apartment"
			var tw := rules.get_type(t).width_bays
			x = run.x
			while x + tw <= end:
				_add(s, rules, n, t, x, f, 1)
				n += 1
				x += tw
		for f in range(-1, bottom - 1, -1):
			var cw := rules.get_type("cafe").width_bays
			x = run.x
			while x + cw <= end:
				_add(s, rules, n, "cafe", x, f, 1)
				n += 1
				x += cw
	var extra := GameRules.MAX_MONEY / 10
	s.restore_counters(rules.starting_balance + extra, 0, 0, n, extra, 0)
	return s


func _add(s: TowerState, rules: GameRules, id: int, t: String, bay: int, f: int, h: int) -> void:
	var r := s.restore_room(RoomInstance.new(id, t, bay, f, rules.get_type(t).width_bays, h))
	if not r.is_ok():
		push_error("%s at %d/%d: %s" % [t, bay, f, r.message])


func _ms_per_tick(sim: TowerSim, ticks: int) -> Dictionary:
	var worst := 0
	var t0 := Time.get_ticks_usec()
	for i in ticks:
		var a := Time.get_ticks_usec()
		sim.tick()
		worst = maxi(worst, Time.get_ticks_usec() - a)
	var total := Time.get_ticks_usec() - t0
	return {"ticks": ticks, "mean_ms": snappedf(total / 1000.0 / ticks, 0.001), "worst_ms": snappedf(worst / 1000.0, 0.01)}


func _probe(name: String, width: int, floors: int, basements: int, rush_ticks: int, mid_ticks: int) -> Dictionary:
	var mem0 := OS.get_static_memory_usage()
	var rules := _rules(width, floors, basements)
	var t0 := Time.get_ticks_msec()
	var state := _build(rules)
	var build_ms := Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var stage_ms := Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	sim.run(sim.day_start(1) + 7 * 3600 + 30 * 60 - sim.now())
	var warm_ms := Time.get_ticks_msec() - t0
	var rush := _ms_per_tick(sim, rush_ticks)
	var waiting_after_rush := 0
	for p: Person in sim.people.values():
		if p.state == Person.State.WAITING:
			waiting_after_rush += 1
	sim.run(sim.day_start(1) + 12 * 3600 - sim.now())
	var mid := _ms_per_tick(sim, mid_ticks)
	t0 = Time.get_ticks_usec()
	var text := SaveCodec.encode(state, 1, sim)
	var enc_ms := (Time.get_ticks_usec() - t0) / 1000.0
	t0 = Time.get_ticks_usec()
	var back := SaveCodec.decode(text, rules)
	var dec_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var lifts := 0
	for r: RoomInstance in state.rooms():
		if rules.get_type(r.type_id).is_lift():
			lifts += 1
	return {
		"scale": name, "plot": "%dx%d+%d" % [width, floors, basements], "rooms": state.room_count(),
		"lifts": lifts, "people": sim.people.size(), "build_ms": build_ms, "stage_ms": stage_ms,
		"warmup_ms": warm_ms, "rush": rush, "waiting_after_rush": waiting_after_rush, "midday": mid,
		"save_bytes": text.length(), "encode_ms": snappedf(enc_ms, 0.1), "decode_ms": snappedf(dec_ms, 0.1),
		"decode_ok": back.ok, "decode_error": back.error,
		"static_mem_mb": snappedf((OS.get_static_memory_usage() - mem0) / 1048576.0, 0.1),
	}
