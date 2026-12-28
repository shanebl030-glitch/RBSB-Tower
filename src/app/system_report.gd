## Plain-text report of this computer and how the game is running on it (renderer, GPU and
## driver, OS, CPU, memory, display, window and frame settings), for hardware testing and bug
## reports. Offline: nothing is sent anywhere. Contains no user name, host name or file paths.
class_name SystemReport
extends RefCounted

const FILE_NAME := "system-report.txt"
## Adapter names that mean OpenGL is running on the CPU, not a GPU.
const SOFTWARE_MARKERS: Array[String] = ["llvmpipe", "softpipe", "swiftshader", "software rasterizer", "swrast"]


static func is_software_renderer(adapter_name: String) -> bool:
	var n := adapter_name.to_lower()
	for m: String in SOFTWARE_MARKERS:
		if n.contains(m):
			return true
	return false


static func build() -> String:
	var lines: PackedStringArray = []
	lines.append("RBSB-Tower system report")
	lines.append("Created By Shane BlackbuRn")
	lines.append("Generated: %s UTC" % Time.get_datetime_string_from_system(true, true))
	lines.append("")
	lines.append("[Game]")
	lines.append("Version: %s" % ProjectSettings.get_setting("application/config/version", "unknown"))
	lines.append("Build: %s" % BuildInfo.label())
	var install := InstallInfo.current()
	lines.append("Install: %s" % install.summary())
	lines.append("Data folder: %s" % install.shown_data_dir())
	lines.append("Engine: Godot %s" % Engine.get_version_info().get("string", "unknown"))
	lines.append("Debug build: %s" % ("yes" if OS.is_debug_build() else "no"))
	lines.append("")
	lines.append("[Rendering]")
	var adapter := RenderingServer.get_video_adapter_name()
	lines.append("Renderer: %s (%s driver)" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_current_rendering_driver_name()])
	lines.append("GPU: %s" % (adapter if adapter != "" else "unknown"))
	lines.append("GPU vendor: %s" % RenderingServer.get_video_adapter_vendor())
	lines.append("GPU type: %s" % _adapter_type(RenderingServer.get_video_adapter_type()))
	lines.append("Graphics API: %s" % RenderingServer.get_video_adapter_api_version())
	var driver := OS.get_video_adapter_driver_info()
	lines.append("Driver: %s" % (" ".join(driver) if not driver.is_empty() and " ".join(driver).strip_edges() != "" else "not reported"))
	lines.append("Hardware acceleration: %s" % ("NO - software rendering on the CPU" if is_software_renderer(adapter) else "yes"))
	var vram := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
	lines.append("Video memory used by the game: %s" % (_mib(vram) if vram > 0 else "not reported"))
	lines.append("")
	lines.append("[System]")
	var distro := OS.get_distribution_name()
	var version := OS.get_version()
	lines.append("OS: %s (%s)" % [distro if distro.contains(version) else "%s %s" % [distro, version], OS.get_name()])
	lines.append("CPU: %s (%d threads)" % [OS.get_processor_name(), OS.get_processor_count()])
	var mem := OS.get_memory_info()
	lines.append("Memory: %s total, %s available" % [_mib(int(mem.get("physical", -1))), _mib(int(mem.get("available", -1)))])
	var used := OS.get_static_memory_usage()
	if used > 0: # only tracked by debug builds
		lines.append("Game memory use: %s" % _mib(used))
	lines.append("")
	lines.append("[Display]")
	lines.append("Display server: %s" % DisplayServer.get_name())
	if DisplayServer.get_name() != "headless":
		var screen := DisplayServer.window_get_current_screen()
		var hz := DisplayServer.screen_get_refresh_rate(screen)
		lines.append("Screen: %s at %s, %d dpi, scale %.2f (%d screen%s)" % [
			_size(DisplayServer.screen_get_size(screen)), "%.0f Hz" % hz if is_finite(hz) and hz > 0.0 else "unknown refresh rate",
			DisplayServer.screen_get_dpi(screen), DisplayServer.screen_get_scale(screen),
			DisplayServer.get_screen_count(), "" if DisplayServer.get_screen_count() == 1 else "s"])
		lines.append("Window: %s, %s" % [_size(DisplayServer.window_get_size()), _mode(DisplayServer.window_get_mode())])
		lines.append("Vertical sync: %s" % ("off" if DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_DISABLED else "on"))
	lines.append("Frame rate cap: %s" % ("off" if Engine.max_fps == 0 else "%d fps" % Engine.max_fps))
	if Engine.get_frames_drawn() > 120: # meaningless straight after starting
		lines.append("Frame rate now: %.0f fps" % Engine.get_frames_per_second())
	lines.append("")
	lines.append("Nothing in this report is sent anywhere. Share it only if you choose to.")
	return "\n".join(lines)


## Writes the report next to the saves (user://system-report.txt) through a temporary file, so
## an interrupted write never leaves a half report. Returns the absolute path, or "" on failure.
static func save(text: String, dir: String = "user://") -> String:
	var path := dir.path_join(FILE_NAME)
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(text + "\n")
	f.close()
	if DirAccess.rename_absolute(tmp, path) != OK:
		DirAccess.remove_absolute(tmp)
		return ""
	return ProjectSettings.globalize_path(path)


static func _mib(bytes: int) -> String:
	if bytes < 0:
		return "unknown"
	if bytes >= 1024 * 1024 * 1024:
		return "%.1f GiB" % (bytes / 1073741824.0)
	return "%.0f MiB" % (bytes / 1048576.0)


static func _size(v: Vector2i) -> String:
	return "%d×%d" % [v.x, v.y]


static func _adapter_type(t: RenderingDevice.DeviceType) -> String:
	match t:
		RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
			return "integrated"
		RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
			return "discrete"
		RenderingDevice.DEVICE_TYPE_VIRTUAL_GPU:
			return "virtual"
		RenderingDevice.DEVICE_TYPE_CPU:
			return "CPU (software)"
	return "not reported"


static func _mode(m: DisplayServer.WindowMode) -> String:
	match m:
		DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
			return "fullscreen"
		DisplayServer.WINDOW_MODE_MAXIMIZED:
			return "maximized"
		DisplayServer.WINDOW_MODE_MINIMIZED:
			return "minimized"
	return "windowed"
