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
## B1 People style: the Classic procedural figures (default and rollback until B1 is accepted) or
## the pre-rendered MakeHuman sprites (used only when their private atlases are installed).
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
var path: String = PATH


func load_settings() -> void:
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
	var style: Variant = cfg.get_value("graphics", "people_style", people_style)
	if typeof(style) == TYPE_STRING and PEOPLE_STYLES.has(style):
		people_style = style


func save_settings() -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("display", "vsync", vsync)
	cfg.set_value("display", "show_fps", show_fps)
	cfg.set_value("view", "show_grid", show_grid)
	cfg.set_value("display", "ui_scale", ui_scale)
	cfg.set_value("display", "max_fps", max_fps)
	cfg.set_value("graphics", "people_style", people_style)
	return cfg.save(path)


static func _as_bool(v: Variant, fallback: bool) -> bool:
	return v if typeof(v) == TYPE_BOOL else fallback
