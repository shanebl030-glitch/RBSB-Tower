## Test helper (T10, real low space): in ROOT (data/, backups/, set-aside/, journal/):
## - `snapshot`: takes the snapshot S of data/ and prints its path;
## - `restore S`: plans a rollback to a target reading formats up to 9 (header classification) and
##   executes it. With --fill-during-restore, the filesystem is filled (leaving 64 KiB) at the first
##   copy of the restore itself, after the free-space check and the pre-restore snapshot passed.
## Prints RESTORE_RESULT <ok|code> <message>.
## Usage: godot --headless --path . --script res://tools/su2/restore_probe.gd -- ROOT snapshot|restore [S] [--fill-during-restore]
## Created By Shane BlackbuRn
extends SceneTree


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() < 2:
		print("usage: restore_probe.gd -- ROOT snapshot|restore [S] [--fill-during-restore]")
		quit(2)
		return
	var root: String = a[0]
	var p := {"aside_parent": root.path_join("set-aside"), "aside_source": "", "backups": root.path_join("backups"),
			"data": root.path_join("data"), "digest": "0123456789abcdef", "journal": root.path_join("journal"), "seq": 2,
			"snapshot": "", "version": "probe"}
	var io := UpdaterIO.new()
	if a[1] == "snapshot":
		var s := SaveSnapshot.take(io, p.data, p.backups, "first-run", 1, "probe", "first-start")
		print("SNAPSHOT %s" % (s.value if s.ok else "failed " + s.error))
		quit(0 if s.ok else 1)
		return
	p.snapshot = a[2]
	if a.has("--fill-during-restore"):
		var filled := [false]
		io.before_op = func(op: String, _n: int) -> void:
			if op == "copy" and not filled[0] and not DirAccess.get_directories_at(p.aside_parent).is_empty():
				filled[0] = true
				var free := io.free_bytes(root)
				SafeExec.execute("dd", ["if=/dev/zero", "of=" + root.path_join("filler.bin"), "bs=4096",
						"count=%d" % maxi((free - 65536) / 4096, 0)], [], true)
	var classify := func(path: String) -> Dictionary:
		var h := SaveSnapshot.header_of("slot", FileAccess.get_file_as_bytes(path))
		if h.status != "save":
			return {"status": "damaged"}
		return {"day_time": "Day 1 00:00", "format": h.schema, "status": "openable" if int(h.schema) <= 9 else "unsupported"}
	var req := SaveRestore.plan_request(p.data, p.snapshot, "", classify, "older", "probe", "target")
	var plan := SavePlan.build(req.value, {}) if req.ok else req
	if not plan.ok:
		print("RESTORE_RESULT %s %s" % [plan.code, plan.error])
		quit(1)
		return
	var r := SaveRestore.execute(io, plan.value.ops, p)
	print("RESTORE_RESULT %s %s" % ["ok" if r.ok else r.code, r.error])
	quit(0 if r.ok else 1)
