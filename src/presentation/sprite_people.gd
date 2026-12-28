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

## One sprite to draw: where (world px), which atlas cell, mirrored or not.
class Quad:
	var tier: int
	var dest: Rect2
	var src: Rect2
	var flip: bool


var frames: int = 0
var held_frame: int = 0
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
		if img.get_width() != cw * sp.frames or img.get_height() != ch:
			return null
		sp.textures[px] = ImageTexture.create_from_image(img)
		sp._tiers[px] = {"cell": Vector2(cw, ch), "sole_y": float(td.get("sole_y", ch)), "centre_x": float(td.get("centre_x", cw / 2.0)),
				"char_px": px}
		sp._sizes.append(px)
	if sp._sizes.is_empty():
		return null
	sp._sizes.sort()
	return sp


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
		return held_frame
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
	q.src = Rect2(cell.x * float(clampi(frame, 0, frames - 1)), 0.0, cell.x, cell.y)
	q.flip = facing < 0.0
	return q
