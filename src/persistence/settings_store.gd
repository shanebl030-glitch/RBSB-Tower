## Player preferences stored in user://settings.cfg (never inside save files).
class_name SettingsStore
extends RefCounted

const PATH := "user://settings.cfg"

var fullscreen: bool = false
var vsync: bool = true
var show_fps: bool = false
var show_grid: bool = true
var path: String = PATH


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return # Missing or unreadable file: keep defaults.
	fullscreen = _as_bool(cfg.get_value("display", "fullscreen", fullscreen), fullscreen)
	vsync = _as_bool(cfg.get_value("display", "vsync", vsync), vsync)
	show_fps = _as_bool(cfg.get_value("display", "show_fps", show_fps), show_fps)
	show_grid = _as_bool(cfg.get_value("view", "show_grid", show_grid), show_grid)


func save_settings() -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("display", "vsync", vsync)
	cfg.set_value("display", "show_fps", show_fps)
	cfg.set_value("view", "show_grid", show_grid)
	return cfg.save(path)


static func _as_bool(v: Variant, fallback: bool) -> bool:
	return v if typeof(v) == TYPE_BOOL else fallback
