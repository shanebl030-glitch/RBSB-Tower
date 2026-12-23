## Lists every file inside an exported .pck by mounting it with the engine (no extraction), with
## its size, one path per line, sorted. Used by tools/package.sh so the asset gate can check what
## the game data really contains. Created By Shane BlackbuRn
## Usage: godot --headless --script tools/package/pck_contents.gd -- <game.pck> <output file>
extends SceneTree


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or not ProjectSettings.load_resource_pack(args[0], false):
		push_error("usage: -- <game.pck> <output file> (and the pack must load)")
		quit(1)
		return
	var files: PackedStringArray = []
	_walk("res://", files)
	files.sort()
	var f := FileAccess.open(args[1], FileAccess.WRITE)
	if f == null:
		quit(1)
		return
	f.store_string("# Files inside %s (listed by Godot %s)\n" % [args[0].get_file(), Engine.get_version_info()["string"]])
	f.store_string("# sha256 %s\n" % FileAccess.get_sha256(args[0]))
	for p: String in files:
		f.store_string("%s\t%d\n" % [p.trim_prefix("res://"), FileAccess.get_size(p)])
	f.close()
	quit(0)


func _walk(dir: String, out: PackedStringArray) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	d.include_hidden = true
	for f: String in d.get_files():
		out.append(dir.path_join(f))
	for sub: String in d.get_directories():
		_walk(dir.path_join(sub), out)
