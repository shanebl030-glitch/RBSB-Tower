## B1: pre-rendered sprite people. A walk cycle rendered from the approved MakeHuman bake
## (CMU 35_01, rigid-leg correction, seam blend) with a constant-speed camera, packed into
## one-row atlases at three character heights (48, 96 and 192 px). The frame is chosen from the
## distance walked, exactly as the Classic figures choose their phase, so people freeze while the
## game is paused, keep in step at 1x/3x/10x, and planted feet stay still on the floor.
##
## Only the walk exists: standing, queuing and waiting show one held frame from the cycle, which
## is a labelled PLACEHOLDER until approved captured idle motion exists. Sitting, lying, typing
## and lift riders stay with the Classic figures in this slice.
##
## The atlases are private derived-motion files and are not in the repository. When they are
## missing or invalid, load_from() returns null and the game keeps the Classic figures.
## Created By Shane BlackbuRn
class_name SpritePeople
extends RefCounted

## Where the game looks for the atlases (git-ignored, see .gitignore).
const DEFAULT_DIR := "res://private_assets/people"
## Folder name beside the executable where a private package puts the atlases. Exports never embed
## private_assets (export_presets.cfg excludes it), so a public build simply has no MakeHuman people.
const PACKAGED_DIR_NAME := "people_atlas"
## FS1 (decision 8135797501): Shano's own private set, same format, marked "subject": "founder".
## It is used for the one founder only; the two loaders refuse each other's sets.
const FOUNDER_DEFAULT_DIR := "res://private_assets/founder"
const FOUNDER_PACKAGED_DIR_NAME := "founder_atlas"
const FOUNDER_SUBJECT := "founder"
## Required credit while these people are installed (docs/B1-SPRITE-LICENSING.md section 4).
const ATTRIBUTION := "People sprites rendered from MakeHuman assets (CC0 1.0, makehumancommunity.org) with MPFB. Walk motion: CMU Graphics Lab Motion Capture Database, subject 35 trial 01 (BVH conversion by Bruce Hahne). The data used in this project was obtained from mocap.cs.cmu.edu. The database was created with funding from NSF EIA-0196217."
const PLACEHOLDER_NOTE := "Standing, queuing and waiting use a held frame from the walk: a placeholder pose until captured idle motion is approved."

## TI1: the settings note when the installed set has the start and stop takes.
const TRANSITIONS_NOTE := "People start and stop walking with captured motion (preview). Standing is one held pose from that capture; idle movement is not made yet."

## One sprite to draw: where (world px), which atlas cell, mirrored or not.
class Quad:
	var tier: int
	var dest: Rect2
	var src: Rect2
	var flip: bool


var frames: int = 0
var held_frame: int = 0
## Cells in each tier's atlas (format 2: the loop, then the takes) and cells per row. A format-1
## set is one row of `frames` cells.
var cells: int = 0
var columns: int = 0

## TI1 (approved 31 December 2026, docs/B4-TRANSITIONS-INTEGRATION-PROPOSAL.md): captured start and
## stop takes, chosen by distance like the loop. Distances are pelvis travel in metres; the start
## table rises from 0, the stop table falls to 0. `exit_phase` is the loop phase (cycles) where the
## start hands over to the loop, `entry_phase` where the loop hands over to the stop.
const MODE_LOOP := 0
const MODE_START := 1
const MODE_STOP := 2
## The loop with its stride lengthened or shortened slightly so it meets a take in step.
const MODE_ADJUSTED := 3
## Largest stride change used to meet a take in step (beyond it: today's walk, counted).
const WARP_CAP := 0.12
## The stride adjustment before a stop spans at most this many strides.
const APPROACH_STRIDES := 4
var start_first: int = -1
var start_dist: PackedFloat32Array = PackedFloat32Array()
var start_exit_phase: float = 0.0
var stop_first: int = -1
var stop_remain: PackedFloat32Array = PackedFloat32Array()
var stop_entry_phase: float = 0.0
var _stand_cell: int = -1
## Why a set's takes were not used ("" when they were, or the set has none).
var transitions_reason: String = ""
## TI1 refinement (accepted 31 December 2026): the stop's last cells, from `settle_from` (an index
## into the stop table) to its end, are the settle into the standing pose. The pelvis hardly moves
## there, so by distance they would pass within one step of the simulation; instead the walk holds
## the first settle cell and, after arriving, the settle plays by time. `settle_walk` is that time
## as metres of walking at the walk's own pace, rising from 0 (one value per settle cell).
## Mode for a settle cell drawn after arriving (census only).
const MODE_SETTLE := 4
## TI2: a pivot cell (census only).
const MODE_PIVOT := 5
## TI3: a 180-degree standing turn cell (census only).
const MODE_TURN := 6
var settle_from: int = -1
var settle_walk: PackedFloat32Array = PackedFloat32Array()
## Why a set's settle was not used ("" when it was, or the set has none).
var settle_reason: String = ""
## TI2 (approved "stop then pivot", 31 December 2026): an optional on-the-spot pivot, from the standing
## pose (facing along the corridor) to facing away from the camera, played by time like the settle and
## backwards to turn back. `pivot_walk` is that time as metres of walking at the walk's own pace, rising
## from 0 (one value per cell); the cells follow on from `pivot_first`. -1 / empty without one.
var pivot_first: int = -1
var pivot_walk: PackedFloat32Array = PackedFloat32Array()
## TI2 timing: the pivot's real seconds per cell (optional `times_s`, one per walk_m entry); empty when
## the set has none, and the turn is then played at walking pace.
var pivot_times: PackedFloat32Array = PackedFloat32Array()
## Why a set's pivot was not used ("" when it was, or the set has none).
var pivot_reason: String = ""
## TI3 (look approved by Shano, 1 January 2027): an optional authored 180-degree standing turn, from the
## standing pose facing the rendered way to standing facing the other way (its last cell matches the mirrored
## standing cell). Played by real time: `turn_times` are its seconds per cell, rising from 0; the cells follow
## on from `turn_first`. -1 / empty without one.
var turn_first: int = -1
var turn_times: PackedFloat32Array = PackedFloat32Array()
## Why a set's turn was not used ("" when it was, or the set has none).
var turn_reason: String = ""
var stride_m: float = 0.0
var char_height_m: float = 0.0
var textures: Dictionary[int, Texture2D] = {}
var _tiers: Dictionary[int, Dictionary] = {}
var _sizes: Array[int] = []


## Loads the metadata and atlases from `dir`; null when anything is missing or inconsistent.
## Where to look, in order: the project folder (development and tests), then beside the executable.
static func candidate_dirs(exe_dir: String) -> Array[String]:
	var dirs: Array[String] = [DEFAULT_DIR]
	if not exe_dir.is_empty():
		dirs.append(exe_dir.path_join(PACKAGED_DIR_NAME))
	return dirs


## The first folder in `dirs` holding a valid atlas set, or null (Classic is used).
static func load_first(dirs: Array) -> SpritePeople:
	for d: Variant in dirs:
		var sp := load_from(str(d))
		if sp != null:
			return sp
	return null


static func load_from(dir: String) -> SpritePeople:
	return _load(dir, false)


## Shano's set from `dir`, or null (his Classic figure is used).
static func load_founder(dir: String) -> SpritePeople:
	return _load(dir, true)


static func founder_candidate_dirs(exe_dir: String) -> Array[String]:
	var dirs: Array[String] = [FOUNDER_DEFAULT_DIR]
	if not exe_dir.is_empty():
		dirs.append(exe_dir.path_join(FOUNDER_PACKAGED_DIR_NAME))
	return dirs


static func load_founder_first(dirs: Array) -> SpritePeople:
	for d: Variant in dirs:
		var sp := load_founder(str(d))
		if sp != null:
			return sp
	return null


static func _load(dir: String, founder: bool) -> SpritePeople:
	var meta_path := dir.path_join("people_atlas.json")
	if not FileAccess.file_exists(meta_path):
		return null
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(meta_path))
	if typeof(meta) != TYPE_DICTIONARY:
		return null
	var m: Dictionary = meta
	if (str(m.get("subject", "")) == FOUNDER_SUBJECT) != founder:
		return null # his likeness never draws an ordinary person, and a generic set never draws him
	var sp := SpritePeople.new()
	sp.frames = int(m.get("frames", 0))
	sp.held_frame = int(m.get("held_frame", 0))
	sp.stride_m = float(m.get("stride_m", 0.0))
	sp.char_height_m = float(m.get("char_height_m", 0.0))
	if sp.frames < 1 or sp.frames > 256 or sp.held_frame < 0 or sp.held_frame >= sp.frames \
			or sp.stride_m <= 0.0 or sp.char_height_m <= 0.0 or typeof(m.get("tiers")) != TYPE_DICTIONARY:
		return null
	sp.cells = int(m.get("cells", sp.frames))
	sp.columns = int(m.get("columns", sp.cells))
	if sp.cells < sp.frames or sp.cells > 1024 or sp.columns < 1 or sp.columns > sp.cells:
		return null
	var tiers: Dictionary = m["tiers"]
	for key: Variant in tiers:
		var t: Variant = tiers[key]
		if typeof(t) != TYPE_DICTIONARY or not str(key).is_valid_int():
			return null
		var td: Dictionary = t
		var cell: Variant = td.get("cell")
		if typeof(cell) != TYPE_ARRAY or (cell as Array).size() != 2:
			return null
		var cw := int(cell[0])
		var ch := int(cell[1])
		var px := int(td.get("char_px", 0))
		if cw < 1 or ch < 1 or px < 1 or px != int(str(key)):
			return null
		var file := str(td.get("file", ""))
		if file.is_empty() or file.contains("/") or file.contains(".."):
			return null
		# Read the PNG bytes directly: works for res:// and user:// alike, in the editor and in an
		# export (Image.load_from_file on res:// does not), and never decodes a non-PNG.
		var bytes := FileAccess.get_file_as_bytes(dir.path_join(file))
		var img := Image.new()
		if bytes.is_empty() or img.load_png_from_buffer(bytes) != OK:
			return null
		if img.get_width() != cw * sp.columns or img.get_height() != ch * sp.rows():
			return null
		sp.textures[px] = ImageTexture.create_from_image(img)
		sp._tiers[px] = {"cell": Vector2(cw, ch), "sole_y": float(td.get("sole_y", ch)), "centre_x": float(td.get("centre_x", cw / 2.0)),
				"char_px": px}
		sp._sizes.append(px)
	if sp._sizes.is_empty():
		return null
	sp._sizes.sort()
	if m.has("takes"):
		sp.transitions_reason = sp._read_takes(m["takes"])
		if sp.transitions_reason != "":
			sp._clear_takes()
	return sp


## Required credit for the installed set: the walk, plus (TI1) the start and stop takes' subjects.
func attribution() -> String:
	if not has_transitions():
		return ATTRIBUTION
	return ATTRIBUTION + " Start and stop motion: the same database, subject 69 trial 01 and subject 16 trial 33, blended into the walk."


## What the People style note should say for this set.
func style_note() -> String:
	return TRANSITIONS_NOTE if has_transitions() else PLACEHOLDER_NOTE


## How far before a standstill the stop take begins, for a figure `height` px tall (0 without takes).
func stop_len_px(height: float) -> float:
	return stop_remain[0] * height / char_height_m if has_transitions() else 0.0


## Rows of cells in each tier's atlas.
func rows() -> int:
	return ceili(float(cells) / float(columns))


func has_transitions() -> bool:
	return start_first >= 0 and stop_first >= 0


## The standing pose: the start take's captured first frame, or (no takes) the held placeholder.
func stand_cell() -> int:
	return _stand_cell if has_transitions() else held_frame


## Reads and checks the takes; "" when valid, else the reason (the walk loop stays in use).
func _read_takes(t: Variant) -> String:
	if typeof(t) != TYPE_DICTIONARY:
		return "takes is not a dictionary"
	var d: Dictionary = t
	if typeof(d.get("start")) != TYPE_DICTIONARY or typeof(d.get("stop")) != TYPE_DICTIONARY:
		return "start or stop take missing"
	var st: Dictionary = d["start"]
	var sp_: Dictionary = d["stop"]
	var sd := _distances(st.get("dist_m"))
	var sr := _distances(sp_.get("remain_m"))
	if sd.is_empty() or sr.is_empty():
		return "a distance table is missing, too short or not a list of finite numbers up to 10 m"
	for i in range(1, sd.size()):
		if sd[i] < sd[i - 1]:
			return "start distances step backwards"
	for i in range(1, sr.size()):
		if sr[i] > sr[i - 1]:
			return "stop distances step backwards"
	if sd[0] != 0.0 or sr[-1] != 0.0 or sd[-1] <= 0.0 or sr[0] <= 0.0:
		return "start must begin at 0 m and stop must end at 0 m"
	var a := int(st.get("first", -1))
	var b := int(sp_.get("first", -1))
	var stand := int(d.get("stand_cell", a))
	if a < frames or a + sd.size() > cells or b < frames or b + sr.size() > cells:
		return "take cells outside the atlas"
	if stand < 0 or stand >= cells:
		return "standing cell outside the atlas"
	var ep: Variant = st.get("exit_phase")
	var np: Variant = sp_.get("entry_phase")
	if not (ep is float or ep is int) or not (np is float or np is int) \
			or float(ep) < 0.0 or float(ep) >= 1.0 or float(np) < 0.0 or float(np) >= 1.0:
		return "hand-off phases must be in [0, 1)"
	start_first = a
	start_dist = sd
	start_exit_phase = float(ep)
	stop_first = b
	stop_remain = sr
	stop_entry_phase = float(np)
	_stand_cell = stand
	settle_reason = _read_settle(sp_.get("settle"))
	pivot_reason = _read_pivot(d.get("pivot"))
	turn_reason = _read_turn(d.get("turn"))
	return ""


## TI3: reads the optional 180-degree turn; "" when valid or absent, else the reason (the takes stay in use).
func _read_turn(v: Variant) -> String:
	turn_first = -1
	turn_times = PackedFloat32Array()
	if v == null:
		return ""
	if typeof(v) != TYPE_DICTIONARY:
		return "turn is not a dictionary"
	var d: Dictionary = v
	var deg: Variant = d.get("turn_deg")
	if not (deg is int or deg is float) or int(deg) != 180:
		return "turn_deg must be 180"
	var raw: Variant = d.get("times_s")
	if typeof(raw) != TYPE_ARRAY or (raw as Array).size() < 2 or (raw as Array).size() > 64:
		return "turn times_s missing, too short or too long"
	var tm := PackedFloat32Array()
	for x: Variant in raw:
		if not (x is int or x is float) or not is_finite(float(x)) or float(x) < 0.0 or float(x) > 10.0:
			return "turn times_s must be finite seconds up to 10 s"
		tm.append(float(x))
	if tm[0] != 0.0:
		return "turn times_s must start at 0"
	for i in range(1, tm.size()):
		if tm[i] <= tm[i - 1]:
			return "turn times_s must rise"
	var f: Variant = d.get("first")
	if not (f is int or f is float) or int(f) < frames or int(f) + tm.size() > cells:
		return "turn cells outside the atlas or over the walk loop"
	turn_first = int(f)
	turn_times = tm
	return ""


## Reads the optional pivot; "" when valid or absent, else the reason (the takes stay in use without it).
func _read_pivot(v: Variant) -> String:
	pivot_first = -1
	pivot_walk = PackedFloat32Array()
	pivot_times = PackedFloat32Array()
	if v == null:
		return ""
	if typeof(v) != TYPE_DICTIONARY:
		return "pivot is not a dictionary"
	var d: Dictionary = v
	var raw: Variant = d.get("walk_m")
	if typeof(raw) != TYPE_ARRAY or (raw as Array).size() < 2 or (raw as Array).size() > 64:
		return "pivot walk_m missing, too short or too long"
	var w := PackedFloat32Array()
	for x: Variant in raw:
		if not (x is int or x is float) or not is_finite(float(x)) or float(x) < 0.0 or float(x) > 10.0:
			return "pivot walk_m must be finite numbers up to 10 m"
		w.append(float(x))
	if w[0] != 0.0:
		return "pivot walk_m must start at 0"
	for i in range(1, w.size()):
		if w[i] <= w[i - 1]:
			return "pivot walk_m must rise"
	var f: Variant = d.get("first")
	if not (f is int or f is float) or int(f) < frames or int(f) + w.size() > cells:
		return "pivot cells outside the atlas or over the walk loop"
	var tm := PackedFloat32Array()
	if d.has("times_s"):
		var rt: Variant = d.get("times_s")
		if typeof(rt) != TYPE_ARRAY or (rt as Array).size() != w.size():
			return "pivot times_s must have one time per walk_m entry"
		for x: Variant in rt:
			if not (x is int or x is float) or not is_finite(float(x)) or float(x) < 0.0 or float(x) > 10.0:
				return "pivot times_s must be finite seconds up to 10 s"
			tm.append(float(x))
		if tm[0] != 0.0:
			return "pivot times_s must start at 0"
		for i in range(1, tm.size()):
			if tm[i] <= tm[i - 1]:
				return "pivot times_s must rise"
	pivot_first = int(f)
	pivot_walk = w
	pivot_times = tm
	return ""


## Reads the optional settle of the stop take; "" when valid or absent, else the reason (the takes
## stay in use without it).
func _read_settle(v: Variant) -> String:
	settle_from = -1
	settle_walk = PackedFloat32Array()
	if v == null:
		return ""
	if typeof(v) != TYPE_DICTIONARY:
		return "settle is not a dictionary"
	var d: Dictionary = v
	var f: Variant = d.get("from")
	if not (f is int or f is float) or int(f) < 1 or int(f) >= stop_remain.size():
		return "settle must start after the stop's first cell and before its last"
	var w := PackedFloat32Array()
	var raw: Variant = d.get("walk_m")
	if typeof(raw) != TYPE_ARRAY:
		return "settle walk_m missing"
	for x: Variant in raw:
		if not (x is int or x is float) or not is_finite(float(x)) or float(x) < 0.0 or float(x) > 10.0:
			return "settle walk_m must be finite numbers up to 10 m"
		w.append(float(x))
	if w.size() != stop_remain.size() - int(f) or w[0] != 0.0:
		return "settle walk_m needs one value per settle cell, starting at 0"
	for i in range(1, w.size()):
		if w[i] <= w[i - 1]:
			return "settle walk_m must rise"
	settle_from = int(f)
	settle_walk = w
	return ""


func has_pivot() -> bool:
	return has_transitions() and pivot_first >= 0


## TI2 timing: the pivot's real duration in seconds (its last time), or 0 when the set gives none.
func pivot_seconds() -> float:
	return float(pivot_times[-1]) if has_pivot() and not pivot_times.is_empty() else 0.0


## TI3: whether the set carries the 180-degree standing turn.
func has_turn() -> bool:
	return has_transitions() and turn_first >= 0


## TI3: the turn's real duration in seconds (0 without one).
func turn_seconds() -> float:
	return float(turn_times[-1]) if has_turn() else 0.0


## TI3: the turn cell `t_s` seconds after it began (drawn facing the way they faced before it), or -1 before it
## begins, once it is over (they then stand facing the other way) and without a turn.
func turn_cell(t_s: float) -> int:
	if not has_turn() or t_s < 0.0 or t_s >= turn_seconds():
		return -1
	return turn_first + _rising_index(turn_times, t_s + 1e-5)


## The pivot's last cell: standing, facing away from the camera (-1 without a pivot).
func pivot_away_cell() -> int:
	return pivot_first + pivot_walk.size() - 1 if has_pivot() else -1


## How long the pivot lasts, as px of walking for a figure `height` px tall (0 without).
func pivot_px(height: float) -> float:
	return pivot_walk[-1] * height / char_height_m if has_pivot() else 0.0


## The pivot cell `t_px` (px of walking time) after it began: playing forwards, then holding the
## facing-away cell; -1 before it begins or without a pivot.
func pivot_cell(t_px: float, height: float) -> int:
	if not has_pivot() or t_px < 0.0:
		return -1
	return pivot_first + _rising_index(pivot_walk, t_px * char_height_m / height + 1e-5)


## Turning back: the pivot played backwards `t_px` after it began, from facing away round to the
## first cell; -1 once it is over (the standing or walking cell follows), before it begins, or without one.
func pivot_back_cell(t_px: float, height: float) -> int:
	if not has_pivot() or t_px < 0.0 or t_px > pivot_px(height):
		return -1
	var back := pivot_walk[-1] - t_px * char_height_m / height
	return pivot_first + _rising_index(pivot_walk, maxf(back, 0.0) + 1e-5)


func has_settle() -> bool:
	return has_transitions() and settle_from >= 1


## How long the settle lasts after arriving, as px of walking for a figure `height` px tall (0 without).
func settle_px(height: float) -> float:
	return settle_walk[-1] * height / char_height_m if has_settle() else 0.0


## The settle cell `rest_px` (px of walking time) after arriving, or -1 when there is none to play
## (not arrived, no settle, or already over: the standing cell follows).
func settle_cell(rest_px: float, height: float) -> int:
	if not has_settle() or rest_px < 0.0 or rest_px > settle_px(height):
		return -1
	# (a hair of tolerance so a boundary computed in px lands on its cell)
	return stop_first + settle_from + _rising_index(settle_walk, rest_px * char_height_m / height + 1e-5)


static func _distances(v: Variant) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if typeof(v) != TYPE_ARRAY or (v as Array).size() < 2 or (v as Array).size() > 256:
		return out
	for e: Variant in v:
		if not (e is float or e is int) or not is_finite(float(e)) or float(e) < 0.0 or float(e) > 10.0:
			return PackedFloat32Array()
		out.append(float(e))
	return out


func _clear_takes() -> void:
	start_first = -1
	stop_first = -1
	start_dist = PackedFloat32Array()
	stop_remain = PackedFloat32Array()
	_stand_cell = -1
	settle_from = -1
	settle_walk = PackedFloat32Array()
	pivot_first = -1
	pivot_walk = PackedFloat32Array()
	turn_first = -1
	turn_times = PackedFloat32Array()


## Loop phase in cycles [0, 1) for a figure at world x, as the walk has always been drawn (the
## rendered direction is right; `id_phase` breaks lockstep, see phase_for_id).
func abs_phase(x: float, facing: float, height: float, id_phase: float) -> float:
	return fposmod(x * (1.0 if facing >= 0.0 else -1.0) / stride_px(height) + id_phase, 1.0)


## Loop cell showing phase `phase` (cycles).
func loop_cell(phase: float) -> int:
	return clampi(int(floorf(fposmod(phase, 1.0) * float(frames))), 0, frames - 1)


static func _wrap(c: float) -> float:
	return c - roundf(c)


## TI1: how a walk segment fits the takes. `since`: px walked from where the segment began (INF:
## unknown); `remain`: px to where it ends (INF: unknown); `from_stand`/`to_stand`: they stand still
## there (else they are walking on, in the ordinary step); `region_px`: when `since` is unknown, the
## straight distance known to be walked before the stop take (it bounds the approach).
## Tries start + stop, then stop alone, then start alone; returns {ok, start, stop, warp, region_px,
## b (region start, segment px or remaining px), phase_b, delta, m (region length), by_remain}.
func walk_fit(abs_now: float, height: float, since: float, remain: float, from_stand: bool, to_stand: bool,
		region_px: float = INF) -> Dictionary:
	var none := {"ok": false, "start": false, "stop": false, "warp": 0.0, "region_px": 0.0}
	if not has_transitions():
		return none
	var s_known := since < INF
	var r_known := remain < INF
	var try_start := from_stand and s_known and r_known
	var try_stop := to_stand and r_known
	var plans: Array = []
	if try_start and try_stop:
		plans.append([true, true])
	if try_stop:
		plans.append([false, true])
	if try_start:
		plans.append([true, false])
	for pl: Array in plans:
		var f := _fit(abs_now, height, since, remain, pl[0], pl[1], to_stand, region_px)
		if f["ok"]:
			return f
	return none


func _fit(abs_now: float, height: float, since: float, remain: float, use_start: bool, use_stop: bool,
		to_stand: bool, region_px: float) -> Dictionary:
	var st := stride_px(height)
	var k := height / char_height_m
	var ls := start_dist[-1] * k
	var le := stop_remain[0] * k
	var out := {"ok": false, "start": use_start, "stop": use_stop, "warp": 0.0, "region_px": 0.0}
	var target := NAN
	if use_stop:
		target = stop_entry_phase
	elif use_start and not to_stand:
		target = abs_now + remain / st # meet the ordinary step where the segment ends
	if since < INF:
		var w := since + remain
		var b := ls if use_start else 0.0
		var e := w - le if use_stop else w
		var m := e - b
		if m < 0.0:
			return out
		var phase_b := start_exit_phase if use_start else abs_now - (since - b) / st
		var delta := 0.0
		if not is_nan(target):
			delta = _wrap(target - phase_b - m / st)
			if m <= 0.0:
				if absf(delta) > 0.5 / float(frames):
					return out
				delta = 0.0
			elif absf(delta) * st / m > WARP_CAP:
				return out
		out.merge({"ok": true, "warp": delta * st / m if m > 0.0 else 0.0, "region_px": m, "b": b,
				"phase_b": phase_b, "delta": delta, "m": m, "by_remain": false}, true)
		return out
	# Unknown start: the approach is the last stretch before the stop take.
	if not use_stop or use_start:
		return out
	var a := minf(float(APPROACH_STRIDES) * st, region_px)
	if a <= 0.0:
		return out
	var r0 := le + a
	var phase_b := abs_now + (remain - r0) / st
	var delta := _wrap(stop_entry_phase - phase_b - a / st)
	if absf(delta) * st / a > WARP_CAP:
		return out
	out.merge({"ok": true, "warp": delta * st / a, "region_px": a, "b": r0, "phase_b": phase_b, "delta": delta,
			"m": a, "by_remain": true}, true)
	return out


## TI1: the cell for a walking figure: Vector2i(cell, mode). Same arguments as walk_fit. Without
## takes, or when nothing fits, this is exactly today's loop cell (MODE_LOOP).
func plan_walk(abs_now: float, height: float, since: float, remain: float, from_stand: bool, to_stand: bool,
		region_px: float = INF) -> Vector2i:
	var plain := Vector2i(loop_cell(abs_now), MODE_LOOP)
	var f := walk_fit(abs_now, height, since, remain, from_stand, to_stand, region_px)
	if not f["ok"]:
		return plain
	var st := stride_px(height)
	var k := height / char_height_m
	var le := stop_remain[0] * k
	var ls := start_dist[-1] * k
	if f["start"] and since < ls:
		return Vector2i(start_first + _rising_index(start_dist, since / k), MODE_START)
	if f["stop"] and remain <= le:
		var i := _falling_index(stop_remain, remain / k)
		# With a settle, the walk holds its first cell; the rest plays after arriving (settle_cell).
		return Vector2i(stop_first + (mini(i, settle_from) if has_settle() else i), MODE_STOP)
	var u: float
	if f["by_remain"]:
		if remain >= float(f["b"]):
			return plain
		u = float(f["b"]) - remain
	else:
		u = maxf(since - float(f["b"]), 0.0)
	var m: float = f["m"]
	var ph: float = float(f["phase_b"]) + u / st + (float(f["delta"]) * u / m if m > 0.0 else 0.0)
	return Vector2i(loop_cell(ph), MODE_ADJUSTED if absf(float(f["delta"])) > 0.0 or f["start"] else MODE_LOOP)


## Largest index whose value is <= v (table rising from 0).
static func _rising_index(t: PackedFloat32Array, v: float) -> int:
	var i := t.bsearch(v, true)
	if i < t.size() and t[i] == v:
		return i
	return clampi(i - 1, 0, t.size() - 1)


## Largest index whose value is >= v (table falling to 0).
static func _falling_index(t: PackedFloat32Array, v: float) -> int:
	var i := 0
	while i + 1 < t.size() and t[i + 1] >= v:
		i += 1
	return i


func tier_sizes() -> Array[int]:
	return _sizes.duplicate()


## Metadata of one tier: cell [w, h], sole_y, centre_x, char_px (as loaded).
func tier_meta(px: int) -> Dictionary:
	var t: Dictionary = _tiers[px]
	var c: Vector2 = t["cell"]
	return {"cell": [c.x, c.y], "sole_y": t["sole_y"], "centre_x": t["centre_x"], "char_px": t["char_px"]}


## Frame of a cycle of `count` frames after walking `distance` px with a stride of `stride` px.
static func frame_for_distance(distance: float, stride: float, count: int) -> int:
	if stride <= 0.0 or count < 1:
		return 0
	return clampi(int(floorf(fposmod(distance, stride) / stride * float(count))), 0, count - 1)


## One stride in world px for a figure drawn `height` px tall.
func stride_px(height: float) -> float:
	return height * stride_m / char_height_m


## Walk frame for a figure at world x `x`, facing +1 right / -1 left. The cycle is rendered facing
## right, so a mirrored (left-walking) figure advances as x decreases.
func walk_frame(x: float, facing: float, height: float) -> int:
	return frame_for_distance(x * (1.0 if facing >= 0.0 else -1.0), stride_px(height), frames)


## `phase` in [0, 1): where this person's cycle starts (phase_for_id), so that people walking side
## by side are not in step. One stride of travel is still exactly one cycle (feet stay planted).
func frame_for(x: float, facing: float, height: float, walking: bool, phase: float = 0.0) -> int:
	if not walking:
		return stand_cell()
	var stride := stride_px(height)
	return frame_for_distance(x * (1.0 if facing >= 0.0 else -1.0) + phase * stride, stride, frames)


## A fixed phase in [0, 1) for a person id (an integer hash: same id, same phase, every run).
static func phase_for_id(id: int) -> float:
	var h := (id * 2654435761) & 0xFFFFFFFF
	h = ((h ^ (h >> 15)) * 2246822519) & 0xFFFFFFFF
	h = h ^ (h >> 13)
	return float(h & 0xFFFF) / 65536.0


## Smallest atlas whose character height covers `screen_px` (the figure's height on screen).
func tier_for(screen_px: float) -> int:
	for s: int in _sizes:
		if float(s) >= screen_px:
			return s
	return _sizes[-1]


## How much the largest atlas is magnified for a figure `screen_px` tall on screen (0 when none).
func magnification(screen_px: float) -> float:
	var top := float(_sizes[-1])
	return screen_px / top if screen_px > top else 0.0


## The sprite for a figure `height` world px tall with its feet at `foot`, at `screen_scale`
## window pixels per world pixel.
func quad(foot: Vector2, facing: float, height: float, frame: int, screen_scale: float) -> Quad:
	var q := Quad.new()
	q.tier = tier_for(height * screen_scale)
	var t: Dictionary = _tiers[q.tier]
	var cell: Vector2 = t["cell"]
	var k := height / float(t["char_px"])
	var cx: float = t["centre_x"]
	if facing < 0.0:
		cx = cell.x - cx
	q.dest = Rect2(foot.x - cx * k, foot.y - float(t["sole_y"]) * k, cell.x * k, cell.y * k)
	var c := clampi(frame, 0, cells - 1)
	q.src = Rect2(cell.x * float(c % columns), cell.y * float(c / columns), cell.x, cell.y)
	q.flip = facing < 0.0
	return q
