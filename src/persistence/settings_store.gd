## Player preferences stored in user://settings.cfg (never inside save files).
class_name SettingsStore
extends RefCounted

const PATH := "user://settings.cfg"
## Interface size choices (multiplies the automatic fit-to-window scale). Larger than 100% is not
## offered: at the 1024x720 minimum window the layout already uses all of the space.
const UI_SCALES: Array[float] = [1.0, 0.9, 0.8]
const UI_SCALE_NAMES: Array[String] = ["100%", "90%", "80%"]
## Frame-rate cap choices (0 = no cap; vertical sync may still limit it).
const FPS_CAPS: Array[int] = [0, 30, 60, 120, 144]
## B1 People style: the Classic procedural figures or the pre-rendered MakeHuman sprites (used
## only when their private atlases are installed). Classic stays the rollback. Owner decision
## 2026-12-30: an exported build with the private sets installed starts with MakeHuman (the game
## sets default_people_style before loading); every other build starts with Classic.
const PEOPLE_CLASSIC := "classic"
const PEOPLE_MAKEHUMAN := "makehuman"
const PEOPLE_STYLES: Array[String] = [PEOPLE_CLASSIC, PEOPLE_MAKEHUMAN]

var fullscreen: bool = false
var vsync: bool = true
var show_fps: bool = false
var show_grid: bool = true
var ui_scale: float = 1.0
var max_fps: int = 0
var people_style: String = PEOPLE_CLASSIC
## True once the player has picked a style in Settings: that choice is kept whatever the default.
var people_style_chosen: bool = false
## The style used while the player has made no choice (not stored: decided by the build).
var default_people_style: String = PEOPLE_CLASSIC
## Stage 3 integration (James 8302881646): Interiors (in development): Classic (today's drawing, the rollback),
## or the 2.5D interiors with tops only (A) or with side faces (B); InteriorDepth.STYLES. The private dev build
## starts on B (the game sets default_interior_style before loading); every other build starts Classic.
var interior_style: String = InteriorDepth.STYLE_CLASSIC
var interior_style_chosen: bool = false
var default_interior_style: String = InteriorDepth.STYLE_CLASSIC
var path: String = PATH


func load_settings() -> void:
	people_style = default_people_style
	people_style_chosen = false
	interior_style = default_interior_style
	interior_style_chosen = false
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return # Missing or unreadable file: keep defaults.
	fullscreen = _as_bool(cfg.get_value("display", "fullscreen", fullscreen), fullscreen)
	vsync = _as_bool(cfg.get_value("display", "vsync", vsync), vsync)
	show_fps = _as_bool(cfg.get_value("display", "show_fps", show_fps), show_fps)
	show_grid = _as_bool(cfg.get_value("view", "show_grid", show_grid), show_grid)
	var scale: Variant = cfg.get_value("display", "ui_scale", ui_scale)
	if typeof(scale) in [TYPE_FLOAT, TYPE_INT] and UI_SCALES.has(float(scale)):
		ui_scale = float(scale)
	var cap: Variant = cfg.get_value("display", "max_fps", max_fps)
	if typeof(cap) == TYPE_INT and FPS_CAPS.has(cap):
		max_fps = cap
	# Files from builds before the choice was recorded hold no "people_style_chosen": their
	# "classic" was simply the old default, but "makehuman" could only have been picked.
	var style: Variant = cfg.get_value("graphics", "people_style", "")
	var chosen: bool = typeof(style) == TYPE_STRING and style == PEOPLE_MAKEHUMAN
	if cfg.has_section_key("graphics", "people_style_chosen"):
		chosen = _as_bool(cfg.get_value("graphics", "people_style_chosen", false), false)
	if chosen and typeof(style) == TYPE_STRING and PEOPLE_STYLES.has(style):
		people_style = style
		people_style_chosen = true
	var interiors: Variant = cfg.get_value("graphics", "interior_style", "")
	var picked := _as_bool(cfg.get_value("graphics", "interior_style_chosen", false), false)
	if picked and typeof(interiors) == TYPE_STRING and InteriorDepth.STYLES.has(interiors):
		interior_style = interiors
		interior_style_chosen = true


## The player picks an Interiors style in Settings: kept from now on, whatever the build's default.
func choose_interior_style(style: String) -> void:
	if InteriorDepth.STYLES.has(style):
		interior_style = style
		interior_style_chosen = true


## The player picks a people style in Settings: kept from now on, whatever the build's default.
func choose_people_style(style: String) -> void:
	if PEOPLE_STYLES.has(style):
		people_style = style
		people_style_chosen = true


func save_settings() -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("display", "vsync", vsync)
	cfg.set_value("display", "show_fps", show_fps)
	cfg.set_value("view", "show_grid", show_grid)
	cfg.set_value("display", "ui_scale", ui_scale)
	cfg.set_value("display", "max_fps", max_fps)
	cfg.set_value("graphics", "people_style", people_style)
	# A style that differs from the default can only have been set on purpose (tests, imports).
	cfg.set_value("graphics", "people_style_chosen", people_style_chosen or people_style != default_people_style)
	cfg.set_value("graphics", "interior_style", interior_style)
	cfg.set_value("graphics", "interior_style_chosen", interior_style_chosen or interior_style != default_interior_style)
	return cfg.save(path)


static func _as_bool(v: Variant, fallback: bool) -> bool:
	return v if typeof(v) == TYPE_BOOL else fallback
