## SU2a: the write-ahead journal and recovery (SAFE-UPDATES-DESIGN §8.1–8.3, T4 core). A kill or
## an injected failure at every operation leaves exactly the old or the new state after recovery,
## including a kill during recovery itself.
## Created By Shane BlackbuRn
extends TestCase

var DIR := ProjectSettings.globalize_path(TestCase.scratch("su2_journal"))
var JDIR := DIR.path_join("journal")
var TRUST := DIR.path_join("trust.json")
var ROOTS := PackedStringArray([DIR])
const OLD := "{\"old\":1}"
const NEW := "{\"new\":2}"


func before_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)
	DirAccess.make_dir_recursive_absolute(JDIR)
	var f := FileAccess.open(TRUST, FileAccess.WRITE)
	f.store_string(OLD)
	f.close()


func after_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)


func _write_trust(io: UpdaterIO) -> Error:
	var j := Journal.new(io, JDIR, ROOTS)
	var e := j.begin("test")
	if e == OK:
		e = j.trust_write(TRUST, NEW.to_ascii_buffer())
	if e == OK:
		e = j.commit()
	if e == OK:
		e = j.finish()
	if e != OK and not io.killed:
		Journal.recover(io, JDIR, ROOTS)
	return e


func _leftovers() -> PackedStringArray:
	var out := PackedStringArray()
	for n: String in DirAccess.get_files_at(DIR):
		if n != "trust.json" and n != "trust.json.prev":
			out.append(n)
	for n: String in DirAccess.get_files_at(JDIR):
		out.append("journal/" + n)
	return out


func test_a_clean_transaction_writes_the_new_state_and_keeps_prev() -> void:
	var io := UpdaterIO.new()
	check_eq(_write_trust(io), OK, "commits")
	check_eq(FileAccess.get_file_as_string(TRUST), NEW, "new trust")
	check_eq(FileAccess.get_file_as_string(TRUST + ".prev"), OLD, "previous kept")
	check_eq(_leftovers(), PackedStringArray(), "journal and temporary files are gone")
	check(io.op_names().has("sync"), "it synced")
	var r := Journal.recover(UpdaterIO.new(), JDIR, ROOTS)
	check(r.ok and not r.info.get("rolled_back", false), "recovery afterwards has nothing to do")


func test_write_ahead_order_intent_synced_before_the_step_done_after() -> void:
	var io := UpdaterIO.new()
	_write_trust(io)
	var ops := io.op_names()
	var first_rename := ops.find("rename_over")
	var first_append := ops.find("append")
	check(first_append >= 0 and first_append < first_rename, "the intent record is written before the step acts")
	check_eq(ops[first_append + 1], "sync", "and synced before anything else")


func test_a_kill_at_every_operation_recovers_to_exactly_old_or_new() -> void:
	var clean := UpdaterIO.new()
	_write_trust(clean)
	var total := clean.ops
	check(total > 8, "the clean run has %d operations" % total)
	for k in range(1, total + 1):
		before_each()
		var io := UpdaterIO.new()
		io.kill_op = k
		_write_trust(io)
		var r := Journal.recover(UpdaterIO.new(), JDIR, ROOTS)
		check(r.ok, "kill at op %d: recovery succeeds (%s)" % [k, r.error])
		var now := FileAccess.get_file_as_string(TRUST)
		check(now == OLD or now == NEW, "kill at op %d: trust is old or new, never a mixture ('%s')" % [k, now])
		check_eq(_leftovers(), PackedStringArray(), "kill at op %d: no temporary files or journal left" % k)


func test_an_injected_failure_at_every_operation_rolls_back_before_commit() -> void:
	var clean := UpdaterIO.new()
	_write_trust(clean)
	for k in range(1, clean.ops + 1):
		before_each()
		var io := UpdaterIO.new()
		io.fail_op = k
		var e := _write_trust(io)
		var now := FileAccess.get_file_as_string(TRUST)
		if e != OK:
			check(now == OLD or now == NEW, "failure at op %d: rolled back, or complete if it failed after commit ('%s')" % [k, now])
		check(Journal.recover(UpdaterIO.new(), JDIR, ROOTS).ok, "failure at op %d: a later recovery is clean" % k)
		var after := FileAccess.get_file_as_string(TRUST)
		check(after == OLD or after == NEW, "failure at op %d: consistent" % k)
		check_eq(_leftovers(), PackedStringArray(), "failure at op %d: nothing left" % k)


func test_a_kill_during_recovery_is_itself_recovered() -> void:
	var clean := UpdaterIO.new()
	_write_trust(clean)
	var tried := 0
	for k in range(1, clean.ops + 1):
		before_each()
		var io := UpdaterIO.new()
		io.kill_op = k
		_write_trust(io)
		var probe := UpdaterIO.new()
		Journal.recover(probe, JDIR, ROOTS)
		for r in range(1, probe.ops + 1):
			before_each()
			var io2 := UpdaterIO.new()
			io2.kill_op = k
			_write_trust(io2)
			var rk := UpdaterIO.new()
			rk.kill_op = r
			Journal.recover(rk, JDIR, ROOTS)
			var final := Journal.recover(UpdaterIO.new(), JDIR, ROOTS)
			tried += 1
			var now := FileAccess.get_file_as_string(TRUST)
			check(final.ok and (now == OLD or now == NEW), "kill at op %d, then at recovery op %d: consistent" % [k, r])
			check_eq(_leftovers(), PackedStringArray(), "kill %d/%d: nothing left" % [k, r])
	check(tried > 10, "%d double-kill cases were tried" % tried)


func test_a_torn_last_record_is_ignored_and_a_corrupt_middle_record_stops_recovery() -> void:
	var io := UpdaterIO.new()
	var j := Journal.new(io, JDIR, ROOTS)
	check_eq(j.begin("test"), OK, "begun")
	var f := FileAccess.open(JDIR.path_join(Journal.LOG), FileAccess.READ_WRITE)
	f.seek_end()
	f.store_string("{\"n\":2,\"st")
	f.close()
	check(Journal.recover(UpdaterIO.new(), JDIR, ROOTS).ok, "a torn final record (a crash mid-append) is ignored")
	before_each()
	j = Journal.new(UpdaterIO.new(), JDIR, ROOTS)
	j.begin("test")
	f = FileAccess.open(JDIR.path_join(Journal.LOG), FileAccess.READ_WRITE)
	f.seek_end()
	f.store_string("garbage\n{\"n\":3}\n")
	f.close()
	var r := Journal.recover(UpdaterIO.new(), JDIR, ROOTS)
	check(not r.ok and r.code == "journal_corrupt", "a damaged record in the middle stops recovery: %s" % r.error)
	check(FileAccess.file_exists(JDIR.path_join(Journal.LOG)), "and the journal is kept for inspection")
	check_eq(FileAccess.get_file_as_string(TRUST), OLD, "nothing was changed")


func test_a_second_transaction_cannot_start_over_an_unrecovered_one() -> void:
	var io := UpdaterIO.new()
	io.kill_op = 6
	_write_trust(io)
	var j := Journal.new(UpdaterIO.new(), JDIR, ROOTS)
	check_eq(j.begin("other"), ERR_BUSY, "begin refuses while a journal awaits recovery")


# --- SU2a hardening (James 8077064547 point 2) ------------------------------------------------

## A transaction stopped after its trust-write step is done (begin, intent 1, done 1).
func _stopped_log() -> Array[Dictionary]:
	var io := UpdaterIO.new()
	var j := Journal.new(io, JDIR, ROOTS)
	j.begin("test")
	j.trust_write(TRUST, NEW.to_ascii_buffer())
	var out: Array[Dictionary] = []
	for line: String in FileAccess.get_file_as_string(JDIR.path_join(Journal.LOG)).split("\n", false):
		out.append(JSON.parse_string(line))
	return out


func _write_log(records: Array) -> void:
	var text := ""
	for r: Variant in records:
		text += (r if typeof(r) == TYPE_STRING else CanonicalJson.encode(CanonicalJson.normalize(r)).value) + "\n"
	var f := FileAccess.open(JDIR.path_join(Journal.LOG), FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _expect_refused(records: Array, why: String, code := "journal_corrupt") -> void:
	before_each()
	var base := _stopped_log()
	var trust_now := FileAccess.get_file_as_string(TRUST)
	_write_log(records if not records.is_empty() else base)
	var payloads := DirAccess.get_files_at(JDIR).size()
	var r := Journal.recover(UpdaterIO.new(), JDIR, ROOTS)
	check(not r.ok and r.code == code, "%s: refused as %s (%s %s)" % [why, code, r.code, r.error])
	check_eq(FileAccess.get_file_as_string(TRUST), trust_now, "%s: trust untouched" % why)
	check_eq(DirAccess.get_files_at(JDIR).size(), payloads, "%s: journal and payloads kept as evidence" % why)


func test_the_whole_record_sequence_is_validated_before_any_recovery_action() -> void:
	var b := _stopped_log()
	check_eq(b.size(), 3, "baseline: begin, intent, done")
	var begin: Dictionary = b[0]
	var intent: Dictionary = b[1]
	var done: Dictionary = b[2]
	var with := func(r: Dictionary, k: String, v: Variant) -> Dictionary:
		var c := r.duplicate(true)
		c[k] = v
		return c
	var args_with := func(r: Dictionary, k: String, v: Variant) -> Dictionary:
		var c := r.duplicate(true)
		c.args[k] = v
		return c
	var commit := {"args": {"cleanup": []}, "n": 0, "state": "commit", "step": "commit"}
	_expect_refused([begin, intent, with.call(done, "state", "finished")], "unknown state")
	_expect_refused([begin, intent, intent, done], "duplicate intent number")
	_expect_refused([begin, with.call(intent, "n", 3), done], "done for a different number")
	_expect_refused([begin, intent, args_with.call(done, "path", DIR.path_join("other.json"))], "done with different arguments")
	_expect_refused([begin, intent, with.call(done, "step", "remove-tree")], "done for a different step")
	_expect_refused([begin, done], "done without intent")
	_expect_refused([begin, intent, done, done], "done twice")
	_expect_refused([begin, intent, commit], "commit while a step is still open")
	_expect_refused([begin, intent, done, commit, commit], "commit twice")
	_expect_refused([intent, done], "no begin record")
	_expect_refused([begin, begin, intent, done], "a second begin")
	_expect_refused([begin, with.call(intent, "n", "1"), done], "number of the wrong type")
	_expect_refused([begin, with.call(intent, "step", "format-disk"), done], "unknown step")
	_expect_refused([begin, args_with.call(intent, "path", "/etc/passwd"), args_with.call(done, "path", "/etc/passwd")], "path outside the allowed roots")
	_expect_refused([begin, args_with.call(intent, "path", DIR + "/../x"), args_with.call(done, "path", DIR + "/../x")], "path with ..")
	_expect_refused([begin, args_with.call(intent, "path", "trust.json"), args_with.call(done, "path", "trust.json")], "relative path")
	var outside_payload := DIR.path_join("payload-9.bin")
	_expect_refused([begin, args_with.call(intent, "payload", outside_payload), args_with.call(done, "payload", outside_payload)], "payload outside the journal folder")
	_expect_refused([begin, args_with.call(intent, "extra", 1), args_with.call(done, "extra", 1)], "unexpected argument")
	_expect_refused([begin, args_with.call(intent, "new_sha", 5), args_with.call(done, "new_sha", 5)], "argument of the wrong type")
	var undone: Dictionary = with.call(intent, "state", "undone")
	_expect_refused([begin, intent, done, commit, undone], "undo after commit")
	_expect_refused([begin, intent, done, undone, undone], "undone twice")
	_expect_refused([begin, intent, done, {"args": {"cleanup": ["/etc"]}, "n": 0, "state": "commit", "step": "commit"}], "commit clean-up outside the roots")
	_expect_refused([begin, intent, done, "{\"n\":3}"], "a short record that is valid JSON")


func test_an_unreadable_journal_fails_closed_and_is_kept() -> void:
	_stopped_log()
	var log := JDIR.path_join(Journal.LOG)
	var io := UpdaterIO.new()
	io.fail_op_name = "read"
	var r := Journal.recover(io, JDIR, ROOTS)
	check(not r.ok and r.code == "journal_unreadable", "a failed read is refused, not taken as empty: %s %s" % [r.code, r.error])
	check(FileAccess.file_exists(log), "the journal is kept")
	check_eq(FileAccess.get_file_as_string(TRUST), NEW, "the half-done state is left for a later recovery, untouched")
	DirAccess.rename_absolute(log, log + ".kept")
	DirAccess.make_dir_absolute(log)
	var r2 := Journal.recover(UpdaterIO.new(), JDIR, ROOTS)
	check(not r2.ok and r2.code == "journal_unreadable", "a journal that is a folder is refused: %s" % r2.code)
	check(DirAccess.dir_exists_absolute(log), "and left in place")
	check(FileAccess.file_exists(JDIR.path_join("payload-1.bin")), "payloads kept")
	DirAccess.remove_absolute(log)
	DirAccess.rename_absolute(log + ".kept", log)
	check(Journal.recover(UpdaterIO.new(), JDIR, ROOTS).ok, "once readable, recovery completes")
	check_eq(FileAccess.get_file_as_string(TRUST), OLD, "and rolls back")


func test_a_failure_whose_recovery_also_fails_reports_pending_recovery_not_unchanged() -> void:
	var clean := UpdaterIO.new()
	_write_trust(clean)
	var tried := 0
	for k in range(3, clean.ops):
		before_each()
		var io := UpdaterIO.new()
		io.fail_from = k # the disk stops accepting writes from operation k on
		var r := UpdateTransactions.journaled_trust_write(io, JDIR, ROOTS, TRUST, NEW.to_ascii_buffer())
		if r.ok:
			continue
		tried += 1
		check(r.info.get("recovery_pending", false), "fail from op %d: recovery is reported pending" % k)
		check(not r.error.contains("Nothing was changed"), "fail from op %d: never claims nothing changed: %s" % [k, r.error])
		check(r.error.contains("recovery"), "fail from op %d: says recovery must run" % k)
		check(Journal.recover(UpdaterIO.new(), JDIR, ROOTS).ok, "fail from op %d: a later recovery completes" % k)
		var now := FileAccess.get_file_as_string(TRUST)
		check(now == OLD or now == NEW, "fail from op %d: consistent" % k)
	check(tried > 3, "%d cases where recovery could not run" % tried)


# --- SU2b carry-forward (James 8077934920 points 1 and 2) -------------------------------------

func test_carry_forward_sequence_rules() -> void:
	var b := _stopped_log()
	var begin: Dictionary = b[0]
	var intent: Dictionary = b[1]
	var done: Dictionary = b[2]
	var neg := done.duplicate(true)
	neg.n = -1
	_expect_refused([begin, neg], "done with n=-1 and no open step")
	_expect_refused([begin, intent, done, neg], "done with n=-1 after the step closed")
	# Two steps, undone must cover them exactly in reverse: undoing step 1 while skipping step 2
	# is refused.
	var intent2 := intent.duplicate(true)
	intent2.n = 2
	var done2 := done.duplicate(true)
	done2.n = 2
	var undone1 := intent.duplicate(true)
	undone1.state = "undone"
	_expect_refused([begin, intent, done, intent2, done2, undone1], "undo that skips the later step")
	var victim := DIR.path_join("victim")
	_expect_refused([begin, intent, done, {"args": {"cleanup": [victim]}, "n": 0, "state": "commit", "step": "commit"}],
			"clean-up of a folder this transaction did not create or move")


func test_paths_with_a_symlinked_folder_under_the_root_are_refused() -> void:
	var real := DIR.path_join("real")
	DirAccess.make_dir_absolute(real)
	var elsewhere := DIR.path_join("elsewhere")
	DirAccess.make_dir_absolute(elsewhere)
	var f := FileAccess.open(real.path_join("t.json"), FileAccess.WRITE)
	f.store_string(OLD)
	f.close()
	OS.execute("ln", ["-s", real, DIR.path_join("sub")])
	var j := Journal.new(UpdaterIO.new(), JDIR, ROOTS)
	check_eq(j.begin("test"), OK, "begun")
	check(j.trust_write(DIR.path_join("sub/t.json"), NEW.to_ascii_buffer()) != OK, "a step through a symlinked folder is refused before its intent")
	check_eq(FileAccess.get_file_as_string(real.path_join("t.json")), OLD, "nothing written through the link")
	check(not FileAccess.get_file_as_string(JDIR.path_join(Journal.LOG)).contains("intent"), "no intent was recorded")
	check(Journal.recover(UpdaterIO.new(), JDIR, ROOTS).ok, "the empty transaction recovers")
	# A link swapped in after the intent was written: recovery refuses before acting.
	DirAccess.remove_absolute(DIR.path_join("sub"))
	DirAccess.rename_absolute(real, DIR.path_join("sub"))
	var io := UpdaterIO.new()
	io.kill_op = 9
	var j2 := Journal.new(io, JDIR, ROOTS)
	j2.begin("test")
	j2.trust_write(DIR.path_join("sub/t.json"), NEW.to_ascii_buffer())
	DirAccess.rename_absolute(DIR.path_join("sub"), DIR.path_join("moved"))
	OS.execute("ln", ["-s", elsewhere, DIR.path_join("sub")])
	var r := Journal.recover(UpdaterIO.new(), JDIR, ROOTS)
	check(not r.ok and r.code == "journal_unsafe_path", "recovery refuses a symlinked folder on a journaled path: %s %s" % [r.code, r.error])
	check_eq(DirAccess.get_files_at(elsewhere).size(), 0, "nothing was written through it")
	check(FileAccess.file_exists(JDIR.path_join(Journal.LOG)), "the journal is kept")


func test_recovery_resyncs_affected_folders_and_keeps_the_journal_while_syncs_fail() -> void:
	# A committed transaction whose clean-up removal happened but whose following sync failed.
	var victim := DIR.path_join("staging-old")
	DirAccess.make_dir_absolute(victim)
	DirAccess.make_dir_absolute(DIR.path_join("moved-from"))
	var io := UpdaterIO.new()
	var j := Journal.new(io, JDIR, ROOTS)
	check_eq(j.begin("test"), OK, "begun")
	check_eq(j.run("move-dir", {"from": DIR.path_join("moved-from"), "mode": 493, "to": victim.path_join("x")}), OK, "a move into the folder")
	check_eq(j.commit(PackedStringArray([victim.path_join("x")])), OK, "committed with clean-up")
	io.fail_always_name = "sync"
	check(j.finish() != OK, "finishing fails while syncs fail")
	check(not DirAccess.dir_exists_absolute(victim.path_join("x")), "the removal itself happened")
	var bad := UpdaterIO.new()
	bad.fail_always_name = "sync"
	var r := Journal.recover(bad, JDIR, ROOTS)
	check(not r.ok and r.code == "recovery_incomplete", "recovery does not discard the journal while syncs fail: %s" % r.code)
	check(FileAccess.file_exists(JDIR.path_join(Journal.LOG)), "the journal is kept")
	var good := UpdaterIO.new()
	check(Journal.recover(good, JDIR, ROOTS).ok, "a later recovery completes")
	check(good.synced.has(victim), "and it re-synced the clean-up folder's parent although nothing was left to remove")
	check_eq(DirAccess.get_files_at(JDIR).size(), 0, "journal closed")

