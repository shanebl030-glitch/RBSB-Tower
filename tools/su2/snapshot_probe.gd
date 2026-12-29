## Test helper: takes a snapshot of DATA into BACKUPS and prints the result.
## With --fill-after-check, the first copy is preceded by filling BACKUPS' filesystem (leaving
## 64 KiB), so the copy meets a real "no space left on device" after the free-space check passed.
## Usage: godot --headless --path . --script res://tools/su2/snapshot_probe.gd -- DATA BACKUPS [--fill-after-check]
## Created By Shane BlackbuRn
extends SceneTree


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		print("usage: snapshot_probe.gd -- DATA BACKUPS [--fill-after-check]")
		quit(2)
		return
	var io := UpdaterIO.new()
	var backups: String = args[1]
	if args.has("--fill-after-check"):
		var filled := [false]
		io.before_op = func(op: String, _n: int) -> void:
			if op == "copy" and not filled[0]:
				filled[0] = true
				var free := io.free_bytes(backups)
				SafeExec.execute("dd", ["if=/dev/zero", "of=" + backups.path_join("filler.bin"), "bs=4096",
						"count=%d" % maxi((free - 65536) / 4096, 0)], [], true)
	var r := SaveSnapshot.take(io, args[0], backups, "probe", 1, "probe", "test")
	print("SNAPSHOT_RESULT %s %s" % ["ok" if r.ok else r.code, r.error])
	quit(0 if r.ok else 1)
