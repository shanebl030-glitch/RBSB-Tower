## SU2a: the write-ahead journal and recovery (SAFE-UPDATES-DESIGN §8.1–8.3, T4 core). A kill or
## an injected failure at every operation leaves exactly the old or the new state after recovery,
## including a kill during recovery itself.
## Created By Shane BlackbuRn
extends TestCase

var DIR := ProjectSettings.globalize_path(TestCase.scratch("su2_journal"))
var JDIR := DIR.path_join("journal")
var TRUST := DIR.path_join("trust.json")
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
	var j := Journal.new(io, JDIR)
	var e := j.begin("test")
	if e == OK:
		e = j.trust_write(TRUST, NEW.to_ascii_buffer())
	if e == OK:
		e = j.commit()
	if e == OK:
		e = j.finish()
	if e != OK and not io.killed:
		Journal.recover(io, JDIR)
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
	var r := Journal.recover(UpdaterIO.new(), JDIR)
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
		var r := Journal.recover(UpdaterIO.new(), JDIR)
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
		check(Journal.recover(UpdaterIO.new(), JDIR).ok, "failure at op %d: a later recovery is clean" % k)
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
		Journal.recover(probe, JDIR)
		for r in range(1, probe.ops + 1):
			before_each()
			var io2 := UpdaterIO.new()
			io2.kill_op = k
			_write_trust(io2)
			var rk := UpdaterIO.new()
			rk.kill_op = r
			Journal.recover(rk, JDIR)
			var final := Journal.recover(UpdaterIO.new(), JDIR)
			tried += 1
			var now := FileAccess.get_file_as_string(TRUST)
			check(final.ok and (now == OLD or now == NEW), "kill at op %d, then at recovery op %d: consistent" % [k, r])
			check_eq(_leftovers(), PackedStringArray(), "kill %d/%d: nothing left" % [k, r])
	check(tried > 10, "%d double-kill cases were tried" % tried)


func test_a_torn_last_record_is_ignored_and_a_corrupt_middle_record_stops_recovery() -> void:
	var io := UpdaterIO.new()
	var j := Journal.new(io, JDIR)
	check_eq(j.begin("test"), OK, "begun")
	var f := FileAccess.open(JDIR.path_join(Journal.LOG), FileAccess.READ_WRITE)
	f.seek_end()
	f.store_string("{\"n\":2,\"st")
	f.close()
	check(Journal.recover(UpdaterIO.new(), JDIR).ok, "a torn final record (a crash mid-append) is ignored")
	before_each()
	j = Journal.new(UpdaterIO.new(), JDIR)
	j.begin("test")
	f = FileAccess.open(JDIR.path_join(Journal.LOG), FileAccess.READ_WRITE)
	f.seek_end()
	f.store_string("garbage\n{\"n\":3}\n")
	f.close()
	var r := Journal.recover(UpdaterIO.new(), JDIR)
	check(not r.ok and r.code == "journal_corrupt", "a damaged record in the middle stops recovery: %s" % r.error)
	check(FileAccess.file_exists(JDIR.path_join(Journal.LOG)), "and the journal is kept for inspection")
	check_eq(FileAccess.get_file_as_string(TRUST), OLD, "nothing was changed")


func test_a_second_transaction_cannot_start_over_an_unrecovered_one() -> void:
	var io := UpdaterIO.new()
	io.kill_op = 6
	_write_trust(io)
	var j := Journal.new(UpdaterIO.new(), JDIR)
	check_eq(j.begin("other"), ERR_BUSY, "begin refuses while a journal awaits recovery")
