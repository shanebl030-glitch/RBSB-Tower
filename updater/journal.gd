## Write-ahead transaction journal (SAFE-UPDATES-DESIGN §8.1–8.3).
##
## `journal.log` holds one canonical-JSON record per line: {args, n, state, step}, where state is
## begin, intent, done, undone or commit.
##
## Each step:
## 1. appends `intent` and syncs the log and its folder;
## 2. acts (the step itself syncs what it changed);
## 3. appends `done` and syncs.
##
## Recovery runs before anything else:
## - **No commit:** every step that has an intent is undone, in reverse order. Each undo is
##   idempotent, checks the hashes it expects, and is recorded as `undone`, so a kill during
##   recovery is recovered again.
## - **Commit present:** unfinished post-commit steps are redone.
## - **Torn last line:** a crash in mid-append leaves a partial final line, which is ignored. Its
##   step had not started, because steps act only after their intent is synced.
## - **Damaged earlier line:** recovery stops, changes nothing, and keeps the log for inspection.
## Created By Shane BlackbuRn
class_name Journal
extends RefCounted

const LOG := "journal.log"
const MAX_RECORD := 65536

var io: UpdaterIO
var dir := ""
var committed := false
var _n := 0


func _init(p_io: UpdaterIO, p_dir: String) -> void:
	io = p_io
	dir = p_dir


func log_path() -> String:
	return dir.path_join(LOG)


func begin(kind: String) -> Error:
	if UpdaterIO.exists_any(log_path()):
		return ERR_BUSY
	var e := _clear_payloads()
	if e != OK:
		return e
	return _record("begin", kind, {})


## Stores bytes a step needs for redo or undo, before the step's intent. Returns the path.
func payload(bytes: PackedByteArray) -> String:
	_n += 1
	var p := dir.path_join("payload-%d.bin" % _n)
	if io.write_new(p, bytes) != OK or io.sync([p, dir]) != OK:
		return ""
	return p


## A payload folder of files (name -> bytes).
func payload_files(files: Dictionary) -> String:
	_n += 1
	var p := dir.path_join("payload-%d" % _n)
	if io.mkdir_private(p) != OK:
		return ""
	var paths: Array = []
	for name: String in files:
		if io.write_new(p.path_join(name), files[name]) != OK:
			return ""
		paths.append(p.path_join(name))
	paths.append(p)
	paths.append(dir)
	return p if io.sync(paths) == OK else ""


## Runs one journaled step (JournalSteps): intent, act, done.
func run(step: String, args: Dictionary) -> Error:
	_n += 1
	var n := _n
	var e := _record("intent", step, args, n)
	if e != OK:
		return e
	e = JournalSteps.do_step(io, step, args)
	if e != OK:
		return e
	return _record("done", step, args, n)


## Replaces a file atomically through the journal (§8.1 trust-write), keeping `<path>.prev`.
func trust_write(path: String, bytes: PackedByteArray) -> Error:
	var p := payload(bytes)
	if p == "":
		return ERR_FILE_CANT_WRITE
	return run("trust-write", {"new_sha": RsaKey.sha256_hex(bytes), "old_sha": UpdaterIO.sha256_file(path),
			"path": path, "payload": p})


## `committed` turns true as soon as the commit line is in the log: if only the sync after it
## fails, recovery will still find it and complete the transaction, so the caller must report it as
## committed.
func commit() -> Error:
	var line: String = CanonicalJson.encode({"args": {}, "n": 0, "state": "commit", "step": "commit"}).value
	var e := io.append(log_path(), line + "\n")
	if e != OK:
		return e
	committed = true
	return io.sync([log_path(), dir])


## Ends the transaction: payloads, then the log, are removed, and the folder is synced.
func finish() -> Error:
	var e := _clear_payloads()
	if e == OK:
		e = io.remove_file(log_path())
	if e == OK:
		e = io.sync([dir])
	return e


func _clear_payloads() -> Error:
	for n: String in DirAccess.get_files_at(dir):
		if n.begins_with("payload-"):
			var e := io.remove_file(dir.path_join(n))
			if e != OK:
				return e
	for n: String in DirAccess.get_directories_at(dir):
		if n.begins_with("payload-"):
			var e := io.remove_tree(dir.path_join(n))
			if e != OK:
				return e
	return OK


func _record(state: String, step: String, args: Dictionary, n: int = 0) -> Error:
	var line := CanonicalJson.encode({"args": args, "n": n, "state": state, "step": step})
	if not line.ok or (line.value as String).length() > MAX_RECORD:
		return ERR_INVALID_DATA
	var e := io.append(log_path(), (line.value as String) + "\n")
	if e != OK:
		return e
	return io.sync([log_path(), dir])


## Brings the journal folder to a consistent state. See the class comment.
static func recover(io: UpdaterIO, p_dir: String) -> UpdaterResult:
	var j := Journal.new(io, p_dir)
	if io.remove_file(j.log_path() + ".new") != OK:
		return _incomplete("could not remove an unfinished log rewrite")
	if not UpdaterIO.exists_any(j.log_path()):
		var c := j._clear_payloads()
		return UpdaterResult.success(null, {"rolled_back": false}) if c == OK else _incomplete("could not clear old payloads")
	if UpdaterIO.is_link(j.log_path()):
		return UpdaterResult.failure("journal_corrupt", "The journal is a link; recovery stopped and changed nothing.")
	var text := FileAccess.get_file_as_string(j.log_path())
	var lines := text.split("\n")
	lines.remove_at(lines.size() - 1) # the part after the last newline: empty, or a torn record
	var records: Array[Dictionary] = []
	for line: String in lines:
		var p := CanonicalJson.parse_strict(line.to_ascii_buffer(), MAX_RECORD)
		var ok := p.ok and typeof(p.value) == TYPE_DICTIONARY and (p.value as Dictionary).size() == 4
		for k: String in ["args", "n", "state", "step"]:
			ok = ok and (p.value as Dictionary).has(k)
		if not ok:
			return UpdaterResult.failure("journal_corrupt", "The update journal is damaged; recovery stopped and changed nothing. It was kept for inspection.")
		records.append(p.value)
	if not text.ends_with("\n") and text != "":
		# A torn last line (a crash in mid-append) must go before recovery appends anything:
		# otherwise the next record would be glued onto it and look like a damaged middle record.
		# The log is rewritten to its complete lines atomically.
		var keep := "\n".join(lines) + "\n" if not lines.is_empty() else ""
		var tmp := j.log_path() + ".new"
		var e := io.write_new(tmp, keep.to_ascii_buffer())
		if e == OK:
			e = io.sync([tmp])
		if e == OK:
			e = io.rename_over(tmp, j.log_path())
		if e == OK:
			e = io.sync([p_dir])
		if e != OK:
			return _incomplete("could not remove a torn journal record")
	var commit_at := -1
	var steps: Dictionary = {} # n -> {step, args, done, undone}
	var order: Array[int] = []
	for i in records.size():
		var r := records[i]
		match r.state:
			"commit":
				commit_at = i
			"intent":
				steps[r.n] = {"step": r.step, "args": r.args, "done": false, "undone": false, "after_commit": commit_at >= 0}
				order.append(r.n)
			"done":
				if steps.has(r.n):
					steps[r.n].done = true
			"undone":
				if steps.has(r.n):
					steps[r.n].undone = true
	if commit_at >= 0:
		for n: int in order:
			var s: Dictionary = steps[n]
			if s.after_commit and not s.done:
				if JournalSteps.do_step(io, s.step, s.args) != OK:
					return _incomplete("a clean-up step could not be completed")
		return UpdaterResult.success(null, {"rolled_back": false}) if j.finish() == OK else _incomplete("could not close the journal")
	order.reverse()
	for n: int in order:
		var s: Dictionary = steps[n]
		if s.undone:
			continue
		if JournalSteps.undo_step(io, s.step, s.args) != OK:
			return _incomplete("step '%s' could not be undone" % s.step)
		if j._record("undone", s.step, s.args, n) != OK:
			return _incomplete("could not record the undo")
	return UpdaterResult.success(null, {"rolled_back": true}) if j.finish() == OK else _incomplete("could not close the journal")


static func _incomplete(why: String) -> UpdaterResult:
	return UpdaterResult.failure("recovery_incomplete",
			"Recovery could not finish (%s). Nothing will be started; the journal was kept and recovery runs again next time." % why)
