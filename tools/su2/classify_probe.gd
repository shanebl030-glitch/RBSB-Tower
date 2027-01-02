## Test helper (T8): classifies every <name>.rbsbsave in CORPUS with SaveClassifier and prints
## `CLASSIFY <name> <status>` lines.
## Usage: godot --headless --path . --script res://tools/su2/classify_probe.gd -- MODE MAX_FORMAT CORPUS COMMAND...
## Created By Shane BlackbuRn
extends SceneTree


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() < 4:
		print("usage: classify_probe.gd -- MODE MAX_FORMAT CORPUS COMMAND...")
		quit(2)
		return
	var scratch := OS.get_cache_dir().path_join("rbsb-classify-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(scratch)
	var names := Array(DirAccess.get_files_at(a[2]))
	names.sort()
	for n: String in names:
		if not n.ends_with(".rbsbsave"):
			continue
		var r := SaveClassifier.classify(UpdaterIO.new(), PackedStringArray(a.slice(3)), a[0], a[2].path_join(n), int(a[1]), scratch, 60)
		print("CLASSIFY %s %s" % [n.trim_suffix(".rbsbsave"), r.value.status if r.ok else "error"])
	DirAccess.remove_absolute(scratch)
	quit(0)
