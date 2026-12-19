## Checks on the project's own resource files that keep exports reproducible.
extends TestCase


## Godot 4.7 stores a unique_id for every node in a scene. A node written without one is given a
## random id each time the scene is exported, which made two exports of the same commit produce
## different .pck files (the cause of the local/CI pack checksum mismatch in 0.1.0 QA).
func test_every_scene_node_has_a_stable_unique_id() -> void:
	var scenes := _files_with_extension("res://", ".tscn")
	check(not scenes.is_empty(), "At least one scene found")
	for path: String in scenes:
		var text := FileAccess.get_file_as_string(path)
		for line: String in text.split("\n"):
			if line.begins_with("[node "):
				check(line.contains(" unique_id="), "%s: node header has unique_id: %s" % [path, line])


func _files_with_extension(dir_path: String, ext: String) -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	for f: String in d.get_files():
		if f.ends_with(ext):
			out.append(dir_path.path_join(f))
	for sub: String in d.get_directories():
		if sub.begins_with(".") or sub in ["build", "test-output", "addons"]:
			continue
		out.append_array(_files_with_extension(dir_path.path_join(sub), ext))
	return out
