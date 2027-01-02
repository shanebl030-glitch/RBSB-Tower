## Test helper: runs UpdaterIO.rename_noreplace(src, dst) and prints its result code.
## Usage: godot --headless --path . --script res://tools/su2/rename_probe.gd -- SRC DST
## Created By Shane BlackbuRn
extends SceneTree


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		print("usage: rename_probe.gd -- SRC DST")
		quit(2)
		return
	var e := UpdaterIO.new().rename_noreplace(args[0], args[1])
	print("RENAME_RESULT %s" % error_string(e))
	quit(0 if e == OK else 1)
