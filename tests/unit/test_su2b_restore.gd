## SU2b-3 / T9, T10: executing save plans as one journaled transaction (SAFE-UPDATES-DESIGN §6.5,
## §8). Synthetic fixtures in throwaway folders only; never a real save or profile.
## Created By Shane BlackbuRn
extends TestCase

var DIR := ProjectSettings.globalize_path(TestCase.scratch("su2b_restore"))
var DATA := DIR.path_join("data")
var SAVES := DATA.path_join("saves")
var BACKUPS := DIR.path_join("backups")
var ASIDE := DIR.path_join("set-aside")
var JOURNAL := DIR.path_join("journal")
var snapshot := ""


func before_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)
	for d: String in [SAVES, BACKUPS, ASIDE, JOURNAL]:
		DirAccess.make_dir_recursive_absolute(d)
	snapshot = ""


func after_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)


static func _save(schema: int, day: int) -> String:
	return "{\"checksum\":\"x\",\"format\":\"rbsb-tower-save\",\"schema_version\":%d,\"state\":{\"day\":%d}}" % [schema, day]


func _put(rel: String, text: String, mode := 420, mtime := "") -> void:
	var p := DATA.path_join(rel)
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(p)
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	FileAccess.set_unix_permissions(p, mode)
	# A fixed time for every file, so runs of the same fixture compare exactly.
	OS.execute("touch", ["-m", "-d", mtime if mtime != "" else "@1766000000.000000001", p])


## A tower played in an older version (snapshot S), then advanced by a newer version (format 10,
## which the target cannot read), a new slot 2, a damaged slot 3 and an unfinished .tmp.
func _fixture() -> void:
	_put("saves/slot_1.rbsbsave", _save(9, 12), 416, "@1766600000.123456789")
	_put("saves/slot_1.rbsbsave.bak", _save(9, 11), 384, "@1766500000.5")
	_put("saves/slot_1.v7-1.rbsbsave", _save(7, 1))
	_put("saves/slot_3.rbsbsave", _save(9, 30), 420, "@1766400000.25")
	_put("settings.cfg", "[display]\nfullscreen=false\n", 384, "@1766300000")
	var s := SaveSnapshot.take(UpdaterIO.new(), DATA, BACKUPS, "first-run", 1, "0.2.0-beta2", "first-start")
	check(s.ok, "snapshot S: %s" % s.error)
	snapshot = s.value if s.ok else ""
	_put("saves/slot_1.rbsbsave", _save(10, 19))
	_put("saves/slot_1.rbsbsave.bak", _save(10, 18))
	_put("saves/slot_2.rbsbsave", _save(10, 4), 400)
	_put("saves/slot_3.rbsbsave", "damaged{{{")
	_put("saves/slot_3.rbsbsave.tmp", "{\"format\":\"rbsb")
	_put("settings.cfg", "[display]\nfullscreen=true\n[new]\nkey=1\n")


## Header-based classification for a target that reads formats up to `max_format`. (T8 covers the
## real readers; these tests are about the plan and its execution.)
static func _classifier(max_format: int) -> Callable:
	return func(path: String) -> Dictionary:
		var h := SaveSnapshot.header_of("slot", FileAccess.get_file_as_bytes(path))
		match h.status:
			"save":
				if int(h.schema) > max_format:
					return {"format": h.schema, "status": "unsupported"}
				return {"day_time": "Day %d" % int(JSON.parse_string(FileAccess.get_file_as_string(path))["state"]["day"]), "format": h.schema, "status": "openable"}
			"empty":
				return {"status": "empty"}
		return {"reason": h.status, "status": "damaged"}


func _paths(seq: int, aside_source := "") -> Dictionary:
	return {"aside_parent": ASIDE, "aside_source": aside_source, "backups": BACKUPS, "data": DATA, "digest": "0123456789abcdef",
			"journal": JOURNAL, "seq": seq, "snapshot": snapshot, "version": "0.2.0-beta2"}


func _plan(choices := {3: "restore_from_backup"}, direction := "older", max_format := 9, aside_source := "") -> Dictionary:
	var req := SaveRestore.plan_request(DATA, snapshot, aside_source, _classifier(max_format), direction, "before 0.2.0-beta2", "0.2.0-beta1")
	check(req.ok, "plan request: %s" % req.error)
	var p := SavePlan.build(req.value, choices)
	check(p.ok, "plan: %s" % p.error)
	return p.value if p.ok else {}


func _stat(p: String) -> String:
	var out: Array = []
	OS.execute("stat", ["-c", "%a %.9Y %s", p], out)
	return (out[0] as String).strip_edges()


func _state(root := DATA) -> Dictionary:
	var out := {}
	var o: Array = []
	OS.execute("find", [root, "-type", "f"], o)
	for p: String in (o[0] as String).strip_edges().split("\n", false):
		out[p.trim_prefix(root + "/")] = _stat(p) + " " + UpdaterIO.sha256_file(p)
	return out


func _asides() -> PackedStringArray:
	return DirAccess.get_directories_at(ASIDE)


func test_a_three_slot_plan_restores_with_original_metadata_and_keeps_everything_aside() -> void:
	_fixture()
	var before := _state()
	var plan := _plan()
	var r := SaveRestore.execute(UpdaterIO.new(), plan.ops, _paths(2))
	check(r.ok, "executed: %s" % r.error)
	if not r.ok:
		return
	var s_files := _state(snapshot.path_join("files"))
	var after := _state()
	var desc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(snapshot.path_join(SaveSnapshot.DESCRIPTION)))
	for e: Dictionary in desc.files:
		if e.path in ["saves/slot_1.rbsbsave", "saves/slot_1.rbsbsave.bak", "saves/slot_3.rbsbsave", "settings.cfg"]:
			var st := _stat(DATA.path_join(e.path)).split(" ")
			check_eq(UpdaterIO.sha256_file(DATA.path_join(e.path)), e.sha256, "%s: S's bytes" % e.path)
			check_eq(st[0], "%o" % int(e.mode), "%s: original mode" % e.path)
			check_eq(st[1].replace(".", ""), e.mtime_ns, "%s: original nanosecond time" % e.path)
	check(not after.has("saves/slot_2.rbsbsave"), "slot 2 (made in the newer version) is empty in the target")
	check(not after.has("saves/slot_3.rbsbsave.tmp"), ".tmp set aside")
	check_eq(after.get("saves/slot_1.v7-1.rbsbsave"), before.get("saves/slot_1.v7-1.rbsbsave"), ".v7 copy untouched")
	check(s_files.size() > 0, "S unchanged and readable")
	check(SaveSnapshot.verify(snapshot).ok, "S still verifies")
	# Everything moved is in one set-aside folder, with its original bytes, mode and time.
	check_eq(_asides().size(), 1, "one set-aside folder")
	var aside := ASIDE.path_join(_asides()[0]) if _asides().size() == 1 else ""
	check(RegEx.create_from_string("^[0-9]{8}T[0-9]{6}Z-2-from-0\\.2\\.0-beta2-01234567$").search(aside.get_file()) != null, "named <UTC>-<seq>-from-<version>-<digest>: %s" % aside.get_file())
	var kept := _state(aside)
	for rel: String in ["saves/slot_1.rbsbsave", "saves/slot_1.rbsbsave.bak", "saves/slot_2.rbsbsave", "saves/slot_3.rbsbsave", "saves/slot_3.rbsbsave.tmp", "settings.cfg"]:
		check_eq(kept.get(rel), before.get(rel), "%s kept aside exactly (bytes, mode, time)" % rel)
	check_eq(kept.size(), 6, "nothing else in the set-aside folder")
	# A pre-operation snapshot of the state before the restore exists and verifies.
	var pre: String = r.value.pre_snapshot
	check(SaveSnapshot.verify(pre).ok, "pre-restore snapshot verifies")
	var pre_desc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(pre.path_join(SaveSnapshot.DESCRIPTION)))
	check_eq(pre_desc.files.size(), before.size(), "it holds every file from before")
	check(not FileAccess.file_exists(JOURNAL.path_join(Journal.LOG)), "journal closed")


## Runs the plan with `setup` applied to a fresh UpdaterIO, then recovers (twice when asked).
func _run_and_recover(setup: Callable, kill_recovery := 0) -> Dictionary:
	_fixture()
	var before := _state()
	var plan := _plan()
	var io := UpdaterIO.new()
	setup.call(io)
	var r := SaveRestore.execute(io, plan.ops, _paths(2))
	if kill_recovery > 0:
		var io2 := UpdaterIO.new()
		io2.kill_op = kill_recovery
		SaveRestore.recover(io2, _paths(2))
	var rec := SaveRestore.recover(UpdaterIO.new(), _paths(2))
	return {"before": before, "io": io, "r": r, "rec": rec}


func _golden_after() -> Dictionary:
	_fixture()
	var r := SaveRestore.execute(UpdaterIO.new(), _plan().ops, _paths(2))
	check(r.ok, "golden run: %s" % r.error)
	var out := _state()
	before_each()
	return out


func _check_whole(label: String, out: Dictionary, golden: Dictionary) -> String:
	if not out.rec.ok:
		fail("%s: recovery failed: %s" % [label, out.rec.error])
		return ""
	var now := _state()
	var which := "before" if now == out.before else ("after" if now == golden else "")
	if which == "":
		fail("%s: the data is neither the old nor the new state" % label)
		return ""
	check(not FileAccess.file_exists(JOURNAL.path_join(Journal.LOG)), "%s: journal closed" % label)
	check(SaveSnapshot.verify(snapshot).ok, "%s: S intact" % label)
	if which == "before":
		check(_asides().is_empty() or _state(ASIDE.path_join(_asides()[0])).is_empty(), "%s: nothing left aside after undo" % label)
	else:
		check_eq(_asides().size(), 1, "%s: the originals are kept aside" % label)
	return which


func test_a_kill_at_every_operation_recovers_to_the_old_or_the_new_state() -> void:
	var golden := _golden_after()
	_fixture()
	var count_io := UpdaterIO.new()
	check(SaveRestore.execute(count_io, _plan().ops, _paths(2)).ok, "count run")
	var total := count_io.ops
	before_each()
	check(total > 30, "the transaction has many operations (%d)" % total)
	var seen := {}
	for k in range(1, total + 1):
		var out := _run_and_recover(func(io: UpdaterIO) -> void: io.kill_op = k)
		seen[_check_whole("kill at %d" % k, out, golden)] = true
		before_each()
	check(seen.has("before") and seen.has("after"), "both outcomes reached: %s" % [seen.keys()])


func test_a_kill_during_recovery_is_recovered_again() -> void:
	var golden := _golden_after()
	for k: int in [12, 20, 28, 36]:
		for rk: int in [1, 3, 6]:
			var out := _run_and_recover(func(io: UpdaterIO) -> void: io.kill_op = k, rk)
			_check_whole("kill at %d, recovery killed at %d" % [k, rk], out, golden)
			before_each()


func test_a_failure_at_every_operation_reports_honestly_and_leaves_a_whole_state() -> void:
	var golden := _golden_after()
	_fixture()
	var count_io := UpdaterIO.new()
	SaveRestore.execute(count_io, _plan().ops, _paths(2))
	var total := count_io.ops
	before_each()
	for k in range(1, total + 1):
		var out := _run_and_recover(func(io: UpdaterIO) -> void: io.fail_op = k)
		var which := _check_whole("failure at %d" % k, out, golden)
		var r: UpdaterResult = out.r
		if which == "before":
			check(not r.ok or k > total, "failure at %d: reported as failed" % k)
			if not r.ok:
				check(r.error.contains("Nothing was changed") or r.code == "low_space" or r.code == "io_failed" and not r.info.get("committed", false),
						"failure at %d: says nothing changed: %s" % [k, r.error])
		elif not r.ok:
			check(r.info.get("committed", false), "failure at %d after commit: reported as committed: %s" % [k, r.error])
		before_each()


func test_low_space_refuses_before_anything_changes() -> void:
	_fixture()
	var before := _state()
	var io := UpdaterIO.new()
	io.fake_free_bytes = 1000
	var r := SaveRestore.execute(io, _plan().ops, _paths(2))
	check(not r.ok and r.code == "low_space", "refused: %s %s" % [r.code, r.error])
	check_eq(_state(), before, "data unchanged")
	check(_asides().is_empty(), "nothing set aside")
	check_eq(DirAccess.get_directories_at(BACKUPS).size(), 1, "no new backup left behind")


func test_a_file_appearing_at_a_restore_destination_is_never_overwritten_or_removed() -> void:
	_fixture()
	var before := _state()
	var plan := _plan({3: "restore_from_backup"})
	var io := UpdaterIO.new()
	var intruder := DATA.path_join("saves/slot_1.rbsbsave")
	# Once slot 1 has been set aside, another writer puts a new file there before the restore.
	io.before_op = func(op: String, _n: int) -> void:
		if op == "copy" and not FileAccess.file_exists(intruder) and DirAccess.get_directories_at(ASIDE).size() == 1:
			var f := FileAccess.open(intruder, FileAccess.WRITE)
			f.store_string("written by someone else")
			f.close()
	var r := SaveRestore.execute(io, plan.ops, _paths(2))
	check(not r.ok, "refused: %s" % r.error)
	check_eq(FileAccess.get_file_as_string(intruder), "written by someone else", "the other writer's file is kept")
	var now := _state()
	now.erase("saves/slot_1.rbsbsave")
	var then := before.duplicate()
	then.erase("saves/slot_1.rbsbsave")
	check_eq(now, then, "everything else back as it was")
	var kept := _asides()
	check(kept.size() == 1 and FileAccess.file_exists(ASIDE.path_join(kept[0]).path_join("saves/slot_1.rbsbsave")),
			"the original slot 1 stays safely in the set-aside folder rather than being lost")


func test_set_aside_on_another_filesystem_is_refused() -> void:
	if not DirAccess.dir_exists_absolute("/dev/shm"):
		return
	_fixture()
	var before := _state()
	var other := "/dev/shm/rbsb-su2b-restore-%d" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(other)
	var p := _paths(2)
	p.aside_parent = other
	var r := SaveRestore.execute(UpdaterIO.new(), _plan().ops, p)
	check(not r.ok and r.code == "different_filesystem", "refused: %s" % r.code)
	check_eq(_state(), before, "unchanged")
	TestCase.remove_tree(other)


func test_three_upgrades_and_rollbacks_never_lose_a_tower() -> void:
	# Version A reads formats up to 9, version B up to 10. Each cycle: B first runs (snapshot S),
	# B advances slot 1 and makes slot 2, roll back to A (restore S, B's towers set aside), A
	# advances slot 1, re-update to B choosing to swap slot 1 back and bring slot 2 back.
	_put("saves/slot_1.rbsbsave", _save(9, 1))
	var every := {}
	# B first runs: the snapshot S of A's state.
	var s0 := SaveSnapshot.take(UpdaterIO.new(), DATA, BACKUPS, "first-run", 1, "0.3.0-b", "first-start")
	check(s0.ok, "S: %s" % s0.error)
	snapshot = s0.value
	for cycle in 3:
		var seq := 10 + cycle * 10
		# B plays: slot 1 advances in format 10, slot 2 is a new tower.
		_put("saves/slot_1.rbsbsave", _save(10, 100 + cycle))
		_put("saves/slot_2.rbsbsave", _save(10, 200 + cycle))
		for f: String in ["saves/slot_1.rbsbsave", "saves/slot_2.rbsbsave"]:
			every[UpdaterIO.sha256_file(DATA.path_join(f))] = "%s in B, cycle %d" % [f, cycle]
		# Roll back to A: A's tower restored from S, B's towers kept aside.
		var back := _plan({}, "older", 9)
		var pb := _paths(seq + 1)
		pb.version = "0.3.0-b"
		var r1 := SaveRestore.execute(UpdaterIO.new(), back.ops, pb)
		check(r1.ok, "cycle %d: rollback: %s" % [cycle, r1.error])
		if not r1.ok:
			return
		check(FileAccess.get_file_as_string(DATA.path_join("saves/slot_1.rbsbsave")).contains("\"schema_version\":9"), "cycle %d: A's tower back" % cycle)
		check(not FileAccess.file_exists(DATA.path_join("saves/slot_2.rbsbsave")), "cycle %d: B's new tower aside, slot 2 empty in A" % cycle)
		# A plays on.
		_put("saves/slot_1.rbsbsave", _save(9, 50 + cycle))
		every[UpdaterIO.sha256_file(DATA.path_join("saves/slot_1.rbsbsave"))] = "slot 1 in A, cycle %d" % cycle
		# Re-update to B with progress on both timelines: swap B's slot 1 back (A's goes aside),
		# bring slot 2 back.
		var newest: String = r1.value.aside_dir
		snapshot = ""
		var fwd := _plan({1: "swap", 2: "restore_aside"}, "newer", 10, newest)
		var pf := _paths(seq + 2, newest)
		pf.version = "0.3.0-a"
		var r2 := SaveRestore.execute(UpdaterIO.new(), fwd.ops, pf)
		check(r2.ok, "cycle %d: re-update: %s" % [cycle, r2.error])
		if not r2.ok:
			return
		check(FileAccess.get_file_as_string(DATA.path_join("saves/slot_1.rbsbsave")).contains("\"day\":%d" % (100 + cycle)), "cycle %d: B's slot 1 back" % cycle)
		check(FileAccess.file_exists(DATA.path_join("saves/slot_2.rbsbsave")), "cycle %d: slot 2 back" % cycle)
		# The snapshot taken just before B ran again holds A's latest state: it is S next time.
		snapshot = r2.value.pre_snapshot
	# Every tower ever written is still somewhere: in the data, a snapshot or a set-aside folder.
	var found := {}
	for root: String in [DATA, BACKUPS, ASIDE]:
		var o: Array = []
		OS.execute("find", [root, "-type", "f", "-name", "slot_*"], o)
		for p: String in (o[0] as String).strip_edges().split("\n", false):
			found[UpdaterIO.sha256_file(p)] = true
	for sha: String in every:
		check(found.has(sha), "%s (%s) still kept" % [every[sha], sha.left(8)])
	check_eq(_asides().size(), 6, "two set-aside folders per cycle, none overwritten")


## The new steps are held to exact schemas: a tampered journal is refused, and nothing is acted on.
func test_tampered_restore_journals_are_refused_before_recovery_acts() -> void:
	var good := {"dest": SAVES.path_join("slot_1.rbsbsave"), "mode": 420, "mtime_ns": "1766600000123456789",
			"sha": "a".repeat(64), "source": BACKUPS.path_join("x/files/saves/slot_1.rbsbsave"), "staging": SAVES.path_join(".rbsb-restore-0123456789abcdef")}
	var cases := {
		"staging in another folder": good.merged({"staging": DATA.path_join(".rbsb-restore-0123456789abcdef")}, true),
		"staging with another name": good.merged({"staging": SAVES.path_join("slot_2.rbsbsave")}, true),
		"source outside the roots": good.merged({"source": "/etc/passwd"}, true),
		"malformed time": good.merged({"mtime_ns": "12:00"}, true),
		"mode too large": good.merged({"mode": 4095}, true),
		"extra argument": good.merged({"extra": 1}, true),
	}
	var p := _paths(2)
	for what: String in cases:
		var j := Journal.new(UpdaterIO.new(), JOURNAL, SaveRestore._roots(p))
		DirAccess.remove_absolute(j.log_path())
		var lines := [
			CanonicalJson.encode({"args": {}, "n": 0, "state": "begin", "step": "restore"}).value,
			CanonicalJson.encode({"args": cases[what], "n": 1, "state": "intent", "step": "restore-file"}).value]
		var f := FileAccess.open(j.log_path(), FileAccess.WRITE)
		f.store_string("\n".join(lines) + "\n")
		f.close()
		var r := SaveRestore.recover(UpdaterIO.new(), p)
		check(not r.ok and r.code == "journal_corrupt", "%s: refused (%s)" % [what, r.code])
		check(FileAccess.file_exists(j.log_path()), "%s: journal kept for inspection" % what)
	DirAccess.remove_absolute(JOURNAL.path_join(Journal.LOG))
	var aside := {"from": SAVES.path_join("slot_1.rbsbsave"), "sha": "b".repeat(64), "to": "/tmp/elsewhere/slot_1.rbsbsave"}
	var f2 := FileAccess.open(JOURNAL.path_join(Journal.LOG), FileAccess.WRITE)
	f2.store_string(CanonicalJson.encode({"args": {}, "n": 0, "state": "begin", "step": "restore"}).value + "\n"
			+ CanonicalJson.encode({"args": aside, "n": 1, "state": "intent", "step": "aside-file"}).value + "\n")
	f2.close()
	check_eq(SaveRestore.recover(UpdaterIO.new(), p).code, "journal_corrupt", "a set-aside target outside the roots is refused")


## A set-aside folder with the name this restore would use (kept from an earlier attempt in the
## same second) is never reused or nested into: the restore takes the next free name.
func test_an_existing_set_aside_name_is_never_reused() -> void:
	_fixture()
	var taken := []
	var now := int(Time.get_unix_time_from_system())
	for dt in 4:
		var t := Time.get_datetime_dict_from_unix_time(now + dt)
		var n := "%04d%02d%02dT%02d%02d%02dZ-2-from-0.2.0-beta2-01234567" % [t.year, t.month, t.day, t.hour, t.minute, t.second]
		DirAccess.make_dir_recursive_absolute(ASIDE.path_join(n).path_join("saves"))
		var f := FileAccess.open(ASIDE.path_join(n).path_join("saves/slot_1.rbsbsave"), FileAccess.WRITE)
		f.store_string("kept from an earlier attempt")
		f.close()
		taken.append(n)
	var r := SaveRestore.execute(UpdaterIO.new(), _plan().ops, _paths(2))
	check(r.ok, "restored: %s" % r.error)
	if r.ok:
		check(not taken.has(r.value.aside_dir.get_file()), "a new name: %s" % r.value.aside_dir.get_file())
	for n: String in taken:
		check_eq(FileAccess.get_file_as_string(ASIDE.path_join(n).path_join("saves/slot_1.rbsbsave")), "kept from an earlier attempt", "%s untouched" % n)


## James 8080338494 #2, executed: moving a kept-aside tower into a free slot that holds an orphan
## .bak, with and without the tower's own .bak.
func test_a_tower_moved_to_a_free_slot_takes_its_own_bak_and_the_orphan_is_kept_aside() -> void:
	for with_bak: bool in [true, false]:
		before_each()
		_put("saves/slot_1.rbsbsave", _save(9, 15))
		_put("saves/slot_1.rbsbsave.bak", _save(9, 14))
		_put("saves/slot_3.rbsbsave.bak", "orphan from an old tower")
		var src := ASIDE.path_join("20261225T000000Z-1-from-0.3.0-b-01234567")
		DirAccess.make_dir_recursive_absolute(src.path_join("saves"))
		for pair: Array in [["slot_1.rbsbsave", _save(10, 19)], ["slot_1.rbsbsave.bak", _save(10, 18)]]:
			if pair[0].ends_with(".bak") and not with_bak:
				continue
			var f := FileAccess.open(src.path_join("saves").path_join(pair[0]), FileAccess.WRITE)
			f.store_string(pair[1])
			f.close()
		var slot1: String = _state().get("saves/slot_1.rbsbsave")
		var slot1_bak: String = _state().get("saves/slot_1.rbsbsave.bak")
		var plan := _plan({1: "to_slot:3"}, "newer", 10, src)
		var r := SaveRestore.execute(UpdaterIO.new(), plan.ops, _paths(5, src))
		var label := "with its .bak" if with_bak else "without a .bak"
		check(r.ok, "%s: executed: %s" % [label, r.error])
		if not r.ok:
			continue
		check_eq(FileAccess.get_file_as_string(DATA.path_join("saves/slot_3.rbsbsave")), _save(10, 19), "%s: the tower is in slot 3" % label)
		if with_bak:
			check_eq(FileAccess.get_file_as_string(DATA.path_join("saves/slot_3.rbsbsave.bak")), _save(10, 18), "%s: its own .bak came with it" % label)
		else:
			check(not FileAccess.file_exists(DATA.path_join("saves/slot_3.rbsbsave.bak")), "%s: no .bak paired with it" % label)
		check_eq(FileAccess.get_file_as_string(r.value.aside_dir.path_join("saves/slot_3.rbsbsave.bak")), "orphan from an old tower", "%s: the orphan is kept aside" % label)
		check_eq(_state().get("saves/slot_1.rbsbsave"), slot1, "%s: slot 1 untouched" % label)
		check_eq(_state().get("saves/slot_1.rbsbsave.bak"), slot1_bak, "%s: slot 1's .bak untouched" % label)
		check(FileAccess.file_exists(src.path_join("saves/slot_1.rbsbsave")), "%s: the source stays kept aside" % label)


# --- James 8080338494 #3: identical content is not ownership ---

func _inode(p: String) -> String:
	var o: Array = []
	OS.execute("stat", ["-c", "%d:%i:%.9W", p], o) # with the birth time: inode numbers are reused
	return (o[0] as String).strip_edges()


## Another writer puts a file with exactly the bytes being restored at the destination. It must be
## kept, untouched (same inode), and named in the report; the original stays set aside.
func _foreign_same_bytes(label: String, hook_op: String, kill: bool, after_ours: bool) -> void:
	_fixture()
	var dest := DATA.path_join("saves/slot_1.rbsbsave")
	var bytes := _save(9, 12) # S's slot 1: exactly what the restore brings back
	var foreign := [""]
	var io := UpdaterIO.new()
	io.before_op = func(op: String, n: int) -> void:
		if foreign[0] != "" or op != hook_op or DirAccess.get_directories_at(ASIDE).is_empty():
			return
		var aside_dir := ASIDE.path_join(DirAccess.get_directories_at(ASIDE)[0])
		if not FileAccess.file_exists(aside_dir.path_join("saves/slot_1.rbsbsave")):
			return # the original must be safely set aside first
		if after_ours != FileAccess.file_exists(dest):
			return
		var listing := DirAccess.open(SAVES)
		listing.include_hidden = true
		var staged := Array(listing.get_files()).any(func(x: String) -> bool: return x.begins_with(".rbsb-restore-"))
		if op == "rename_noreplace" and not staged:
			return # only the restore's own rename of its staged copy
		if after_ours:
			DirAccess.remove_absolute(dest) # ours replaced by theirs: same bytes, another inode
		var f := FileAccess.open(dest, FileAccess.WRITE)
		f.store_string(bytes)
		f.close()
		foreign[0] = _inode(dest)
		if kill:
			io.kill_op = n
	var r := SaveRestore.execute(io, _plan().ops, _paths(2))
	io.before_op = Callable() # the hook holds `io`: break the cycle
	check(foreign[0] != "", "%s: the other writer acted" % label)
	check(not r.ok, "%s: not reported as a clean restore" % label)
	var rec := SaveRestore.recover(UpdaterIO.new(), _paths(2))
	check(rec.ok, "%s: recovery completes: %s" % [label, rec.error])
	check(FileAccess.file_exists(dest) and _inode(dest) == foreign[0], "%s: the other writer's file is kept (same device, inode and birth time)" % label)
	check_eq(FileAccess.get_file_as_string(dest), bytes, "%s: and unchanged" % label)
	var report := r.error + " " + str(rec.info.get("preserved", []))
	check(report.contains("slot_1.rbsbsave"), "%s: the kept file is named in the report: %s" % [label, report])
	var kept := _asides()
	check(kept.size() == 1 and FileAccess.file_exists(ASIDE.path_join(kept[0]).path_join("saves/slot_1.rbsbsave")),
			"%s: the original slot 1 stays safely set aside" % label)
	check(not FileAccess.file_exists(JOURNAL.path_join(Journal.LOG)), "%s: journal closed" % label)
	before_each()


func test_a_same_bytes_file_written_before_our_rename_is_never_taken_or_removed() -> void:
	_foreign_same_bytes("failed no-replace", "rename_noreplace", false, false)


func test_a_same_bytes_file_written_before_a_crash_is_kept_by_recovery() -> void:
	_foreign_same_bytes("crash, then rollback", "copy", true, false)


func test_a_same_bytes_file_replacing_ours_is_kept_by_rollback() -> void:
	_foreign_same_bytes("after our rename", "sync", true, true)


## Without a birth time an identity never proves ownership, so nothing is removed or adopted on it.
func test_an_identity_without_a_birth_time_never_proves_ownership() -> void:
	var f := SAVES.path_join("x.rbsbsave")
	_put("saves/x.rbsbsave", "x")
	var io := UpdaterIO.new()
	var id := io.identity_of(f)
	check(RegEx.create_from_string("^[0-9]+:[0-9]+:[0-9]+$").search(id) != null, "this filesystem records birth times: %s" % id)
	check(JournalSteps._owned(io, f, id), "the recorded identity proves ownership")
	var no_birth := id.substr(0, id.rfind(":")) + ":-"
	check(not JournalSteps._owned(io, f, no_birth), "the same device and inode without a birth time does not")
	check(not JournalSteps._owned(io, f, ""), "no record proves nothing")
	DirAccess.remove_absolute(f)
	_put("saves/x.rbsbsave", "x")
	check(not JournalSteps._owned(io, f, id), "a new file with the same bytes (maybe the same inode number) is not ours")


## A `mv` that really moves the file but exits non-zero (a fake first on PATH) is an error, never a
## clean rename; a restore that meets it fails and recovers to a whole state.
func _with_fake_mv(body: Callable) -> void:
	var bin := DIR.path_join("fakebin")
	DirAccess.make_dir_recursive_absolute(bin)
	var f := FileAccess.open(bin.path_join("mv"), FileAccess.WRITE)
	f.store_string("#!/bin/sh\n/usr/bin/mv \"$@\"\nexit 1\n")
	f.close()
	FileAccess.set_unix_permissions(bin.path_join("mv"), 493) # 0755
	var old := OS.get_environment("PATH")
	OS.set_environment("PATH", bin + ":" + old)
	body.call()
	OS.set_environment("PATH", old)


func test_a_move_that_exits_non_zero_is_never_trusted() -> void:
	var a := SAVES.path_join("a")
	var b := SAVES.path_join("b")
	_put("saves/a", "x")
	_with_fake_mv(func() -> void:
		check_eq(UpdaterIO.new().rename_noreplace(a, b), ERR_FILE_CANT_WRITE, "moved but mv said it failed: an error"))
	check(not FileAccess.file_exists(a) and FileAccess.file_exists(b), "(the fake really moved it)")
	var golden := _golden_after()
	_fixture()
	var before := _state()
	var plan := _plan()
	var res := [null]
	_with_fake_mv(func() -> void:
		res[0] = SaveRestore.execute(UpdaterIO.new(), plan.ops, _paths(2)))
	var r: UpdaterResult = res[0]
	check(not r.ok, "the restore is not reported as done: %s" % r.error)
	var out := {"before": before, "rec": SaveRestore.recover(UpdaterIO.new(), _paths(2))}
	check(_check_whole("fake mv", out, golden) != "", "recovery leaves a whole state")
