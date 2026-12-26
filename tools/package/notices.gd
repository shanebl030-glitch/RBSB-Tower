## Writes the third-party notices for the exported game (ThirdPartyNotices, the same text the
## game shows in About & Credits > Third-party notices). Used by tools/package.sh.
## Created By Shane BlackbuRn
## Usage: godot --headless --script tools/package/notices.gd -- <output file>
extends SceneTree


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: -- <output file>")
		quit(1)
		return
	var f := FileAccess.open(args[0], FileAccess.WRITE)
	if f == null:
		push_error("cannot write %s" % args[0])
		quit(1)
		return
	f.store_string(ThirdPartyNotices.text())
	f.close()
	quit(0)
