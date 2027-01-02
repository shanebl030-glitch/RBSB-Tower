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
## - **Commit with clean-up:** the commit record lists the folders to remove after it, so a
##   crash right after the commit still has its clean-up redone (James 8077064547 point 1).
## - **Validated first:** before recovery acts at all, the whole log is read with every error
##   checked, and the whole record sequence is validated. That covers the states, the order, the
##   numbers, intent/done pairs with identical arguments, the step names, the exact argument
##   schemas, and every path confined under the caller's roots (payloads under the journal
##   folder). Anything unexpected stops recovery, changes nothing and keeps the evidence
##   (`journal_corrupt`, `journal_unreadable`).
## - **Torn last line:** a crash in mid-append leaves a partial final line, which is ignored. Its
##   step had not started, because steps act only after their intent is synced.
## - **Damaged earlier line:** recovery stops, changes nothing, and keeps the log for inspection.
## Created By Shane BlackbuRn
class_name Journal
extends RefCounted

const LOG := "journal.log"
const MAX_RECORD := 65536

const STEPS := ["trust-write", "stage-verified", "place-version", "move-dir", "remove-tree", "stage-copy",
		"set-aside", "place", "make-dir", "aside-file", "restore-file"]

var io: UpdaterIO
var dir := ""
var roots := PackedStringArray()
var committed := false
var _n := 0
var _cleanup := PackedStringArray()


## `p_roots`: the folders every journaled path must lie strictly inside.
func _init(p_io: UpdaterIO, p_dir: String, p_roots: PackedStringArray) -> void:
	io = p_io
	dir = p_dir
	roots = p_roots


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
	# The same checks recovery applies: exact schema, confined paths, no symlinked folder between a
	# root and the path. Refused before the intent is written.
	if _check_args(step, args) != "" or _unsafe(args) != "":
		return ERR_INVALID_PARAMETER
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
## `cleanup`: folders to remove once committed (also redone by recovery after a crash).
func commit(cleanup: PackedStringArray = PackedStringArray()) -> Error:
	_cleanup = cleanup
	var line: String = CanonicalJson.encode({"args": {"cleanup": Array(cleanup)}, "n": 0, "state": "commit", "step": "commit"}).value
	var e := io.append(log_path(), line + "\n")
	if e != OK:
		return e
	committed = true
	return io.sync([log_path(), dir])


## Ends the transaction: the commit's clean-up, payloads, then the log are removed, and the folder
## is synced.
func finish() -> Error:
	var e := _run_cleanup(io, _cleanup)
	if e == OK:
		e = _clear_payloads()
	if e == OK:
		e = io.remove_file(log_path())
	if e == OK:
		e = io.sync([dir])
	return e


static func _run_cleanup(p_io: UpdaterIO, paths: PackedStringArray) -> Error:
	for p: String in paths:
		if UpdaterIO.exists_any(p):
			var e := p_io.remove_tree(p)
			if e == OK:
				e = p_io.sync([p.get_base_dir()])
			if e != OK:
				return e
	return OK


func _clear_payloads() -> Error:
	for n: String in DirAccess.get_files_at(dir):
		if n.begins_with("payload-") or (n.begins_with("restore-") and n.ends_with(".id")):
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
static func recover(io: UpdaterIO, p_dir: String, p_roots: PackedStringArray) -> UpdaterResult:
	JournalSteps.preserved = PackedStringArray()
	var j := Journal.new(io, p_dir, p_roots)
	if not UpdaterIO.exists_any(j.log_path()):
		if io.remove_file(j.log_path() + ".new") != OK:
			return _incomplete("could not remove an unfinished log rewrite")
		var c := j._clear_payloads()
		return UpdaterResult.success(null, {"preserved": [], "rolled_back": false}) if c == OK else _incomplete("could not clear old payloads")
	var read := io.read_all(j.log_path())
	if read.err != OK:
		return UpdaterResult.failure("journal_unreadable",
				"The update journal could not be read (%s). Recovery stopped, changed nothing and kept it; nothing will be started." % error_string(read.err))
	var bytes: PackedByteArray = read.bytes
	var text := bytes.get_string_from_ascii()
	if text.to_ascii_buffer() != bytes:
		return _corrupt("it is not plain text")
	var lines := text.split("\n")
	lines.remove_at(lines.size() - 1) # the part after the last newline: empty, or a torn record
	var records: Array[Dictionary] = []
	for line: String in lines:
		var p := CanonicalJson.parse_strict(line.to_ascii_buffer(), MAX_RECORD)
		if not p.ok or typeof(p.value) != TYPE_DICTIONARY:
			return _corrupt("a record is not canonical JSON")
		records.append(p.value)
	var problem := j._validate(records)
	if problem != "":
		return _corrupt(problem)
	for r: Dictionary in records:
		var unsafe := j._unsafe(r.args) if r.state == "intent" else ""
		if r.state == "commit":
			for p: String in r.args.cleanup:
				unsafe = j._unsafe({"path": p}) if unsafe == "" else unsafe
		if unsafe != "":
			return UpdaterResult.failure("journal_unsafe_path",
					"A journaled path now passes through a symlinked folder (%s). Recovery stopped, changed nothing and kept the journal; nothing will be started." % unsafe)
	if io.remove_file(j.log_path() + ".new") != OK:
		return _incomplete("could not remove an unfinished log rewrite")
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
	var commit_rec: Dictionary = {}
	var steps: Dictionary = {} # n -> {step, args, done, undone, after_commit}
	var order: Array[int] = []
	for r: Dictionary in records:
		match r.state:
			"commit":
				commit_rec = r
			"intent":
				steps[r.n] = {"step": r.step, "args": r.args, "done": false, "undone": false, "after_commit": not commit_rec.is_empty()}
				order.append(r.n)
			"done":
				steps[r.n].done = true
			"undone":
				steps[r.n].undone = true
	if not commit_rec.is_empty():
		for n: int in order:
			var s: Dictionary = steps[n]
			if s.after_commit and not s.done:
				if JournalSteps.do_step(io, s.step, s.args) != OK:
					return _incomplete("a clean-up step could not be completed")
		j._cleanup = PackedStringArray(commit_rec.args.cleanup)
		if j._run_cleanup(io, j._cleanup) != OK or j._resync(records) != OK:
			return _incomplete("could not finish the clean-up and flush it to disk")
		return UpdaterResult.success(null, {"preserved": Array(JournalSteps.preserved), "rolled_back": false}) if j.finish() == OK else _incomplete("could not close the journal")
	order.reverse()
	for n: int in order:
		var s: Dictionary = steps[n]
		if s.undone:
			continue
		if JournalSteps.undo_step(io, s.step, s.args) != OK:
			return _incomplete("step '%s' could not be undone" % s.step)
		if j._record("undone", s.step, s.args, n) != OK:
			return _incomplete("could not record the undo")
	if j._resync(records) != OK:
		return _incomplete("could not flush the restored state to disk")
	return UpdaterResult.success(null, {"preserved": Array(JournalSteps.preserved), "rolled_back": true}) if j.finish() == OK else _incomplete("could not close the journal")


## Syncs every existing folder a journaled step touched, and their parents, before the journal
## is discarded. A remove, rename or chmod may have happened while the sync after it failed, and
## an undo or redo that finds nothing left to do would not sync on its own (James 8077934920
## point 2). Any failure keeps the journal.
func _resync(records: Array[Dictionary]) -> Error:
	var seen := {}
	for r: Dictionary in records:
		var paths: Array = []
		if r.state == "intent":
			for k: String in ["path", "parent", "from", "to", "staging", "dest", "aside"]:
				if r.args.has(k):
					paths.append(r.args[k])
		elif r.state == "commit":
			paths.append_array(r.args.cleanup)
		for p: String in paths:
			for c: String in [p, p.get_base_dir()]:
				if DirAccess.dir_exists_absolute(c) and not UpdaterIO.is_link(c):
					seen[c] = true
	if seen.is_empty():
		return OK
	return io.sync(seen.keys())


## "" if every path argument lies under its root through real folders only; otherwise the first
## folder that is a link. A root itself must be a real folder; what lies above a root is the
## caller's choice and is not checked (same-user programs are out of scope, §3).
func _unsafe(args: Dictionary) -> String:
	for k: String in ["path", "parent", "from", "to", "staging", "dest", "aside", "source"]:
		if not args.has(k) or typeof(args[k]) != TYPE_STRING:
			continue
		var p: String = args[k]
		for root: String in roots:
			if not p.begins_with(root + "/"):
				continue
			if UpdaterIO.is_link(root) or not DirAccess.dir_exists_absolute(root):
				return root
			var cur := root
			for part: String in p.substr(root.length() + 1).get_base_dir().split("/", false):
				cur = cur.path_join(part)
				if UpdaterIO.is_link(cur):
					return cur
	return ""


static func _corrupt(why: String) -> UpdaterResult:
	return UpdaterResult.failure("journal_corrupt",
			"The update journal is damaged (%s). Recovery stopped, changed nothing and kept it for inspection; nothing will be started." % why)


# --- validation ---------------------------------------------------------------------------

## The whole record sequence, before recovery acts. Returns "" or what is wrong.
func _validate(records: Array[Dictionary]) -> String:
	if roots.is_empty():
		return "no allowed folders were given"
	for root: String in roots:
		if not _clean_abs(root):
			return "an allowed folder is not a clean absolute path"
	var open_n := -1
	var last_n := 0
	var committed_seen := false
	var undoing := false
	var undone_count := 0
	var order_n: Array[int] = []
	var owned := {}
	var intents: Dictionary = {}
	for i in records.size():
		var r := records[i]
		if r.size() != 4 or not (r.has("args") and r.has("n") and r.has("state") and r.has("step")):
			return "record %d does not have exactly args, n, state and step" % (i + 1)
		if typeof(r.args) != TYPE_DICTIONARY or typeof(r.n) != TYPE_INT or typeof(r.state) != TYPE_STRING or typeof(r.step) != TYPE_STRING:
			return "record %d has a field of the wrong type" % (i + 1)
		if (i == 0) != (r.state == "begin"):
			return "the journal must start with exactly one begin record"
		match r.state:
			"begin":
				if r.n != 0 or not r.args.is_empty() or not _matches(r.step, "^[a-z-]{1,32}$"):
					return "the begin record is malformed"
			"intent":
				if undoing or open_n != -1 or r.n <= last_n:
					return "step %d starts out of order" % r.n
				var bad := _check_args(r.step, r.args)
				if bad != "":
					return "step %d: %s" % [r.n, bad]
				intents[r.n] = r
				order_n.append(r.n)
				if not committed_seen:
					match r.step:
						"move-dir":
							owned[r.args.to] = true
						"stage-verified":
							owned[(r.args.parent as String).path_join(r.args.name)] = true
						"stage-copy":
							owned[r.args.staging] = true
				open_n = r.n
				last_n = r.n
			"done":
				if undoing or open_n == -1 or r.n != open_n or not _same(intents[open_n], r):
					return "a done record does not match the open step"
				open_n = -1
			"undone":
				# Recovery undoes every started step, newest first: the k-th undone record must
				# be exactly the k-th newest intent, with no step skipped.
				var expected: int = order_n[order_n.size() - 1 - undone_count] if undone_count < order_n.size() else -1
				if committed_seen or r.n != expected or not _same(intents[r.n], r):
					return "an undone record is out of place"
				undoing = true
				undone_count += 1
				open_n = -1
			"commit":
				if undoing or committed_seen or open_n != -1 or r.n != 0 or r.step != "commit":
					return "the commit record is out of place"
				if r.args.size() != 1 or not r.args.has("cleanup") or typeof(r.args.cleanup) != TYPE_ARRAY:
					return "the commit record's clean-up list is malformed"
				for p: Variant in r.args.cleanup:
					if not _inside(p):
						return "a clean-up folder lies outside the allowed folders"
					if not owned.has(p):
						return "a clean-up folder was not created or moved by this transaction"
				committed_seen = true
			_:
				return "record %d has an unknown state" % (i + 1)
	return ""


static func _same(a: Dictionary, b: Dictionary) -> bool:
	return a.n == b.n and a.step == b.step and CanonicalJson.encode(a.args).value == CanonicalJson.encode(b.args).value


static func _matches(v: Variant, pattern: String) -> bool:
	return typeof(v) == TYPE_STRING and RegEx.create_from_string(pattern).search(v) != null


static func _clean_abs(v: Variant) -> bool:
	return typeof(v) == TYPE_STRING and (v as String).begins_with("/") and (v as String).length() <= 4096 \
			and (v as String).simplify_path() == v and not (v as String).contains("/..") and not (v as String).contains("/./") \
			and not (v as String).ends_with("/.") and (v as String) != "/"


## Strictly inside one of the roots.
func _inside(v: Variant) -> bool:
	if not _clean_abs(v):
		return false
	for root: String in roots:
		if (v as String).begins_with(root + "/"):
			return true
	return false


func _payload(v: Variant, folder: bool) -> bool:
	return _clean_abs(v) and (v as String).get_base_dir() == dir \
			and _matches((v as String).get_file(), "^payload-[0-9]{1,9}$" if folder else "^payload-[0-9]{1,9}\\.bin$")


static func _sha(v: Variant, allow_empty := false) -> bool:
	return (allow_empty and typeof(v) == TYPE_STRING and v == "") or _matches(v, "^[0-9a-f]{64}$")


static func _mode(v: Variant) -> bool:
	return typeof(v) == TYPE_INT and v >= 0 and v <= 511


## The exact argument schema of each step.
func _check_args(step: String, a: Dictionary) -> String:
	var keys := {
		"trust-write": ["new_sha", "old_sha", "path", "payload"],
		"stage-verified": ["archive", "manifest", "name", "parent"],
		"place-version": ["from", "manifest", "to"],
		"move-dir": ["from", "mode", "to"],
		"remove-tree": ["path"],
		"stage-copy": ["files", "payload", "staging"],
		"set-aside": ["aside", "dest", "mode"],
		"place": ["dest", "files", "staging"],
		"make-dir": ["path"],
		"aside-file": ["from", "sha", "to"],
		"restore-file": ["dest", "marker", "mode", "mtime_ns", "sha", "source", "staging"],
	}
	if not keys.has(step):
		return "unknown step"
	var want: Array = keys[step]
	var have := a.keys()
	have.sort()
	if have != want:
		return "unexpected or missing arguments"
	var ok := true
	match step:
		"trust-write":
			ok = _sha(a.new_sha) and _sha(a.old_sha, true) and _inside(a.path) and _payload(a.payload, false)
		"stage-verified":
			ok = _clean_abs(a.archive) and _payload(a.manifest, false) and _matches(a.name, "^staging-[0-9a-f]{16}$") and _inside(a.parent)
		"place-version":
			ok = _inside(a.from) and _payload(a.manifest, false) and _inside(a.to)
		"move-dir":
			ok = _inside(a.from) and _inside(a.to) and _mode(a.mode)
		"remove-tree":
			ok = _inside(a.path)
		"stage-copy", "place":
			ok = typeof(a.files) == TYPE_DICTIONARY and _inside(a.get("staging"))
			if step == "stage-copy":
				ok = ok and _payload(a.payload, true)
			else:
				ok = ok and _inside(a.dest)
			for n: Variant in (a.files as Dictionary).keys() if typeof(a.files) == TYPE_DICTIONARY else []:
				ok = ok and UpdateManifest.is_name(n, 96) and _sha(a.files[n])
		"set-aside":
			ok = _inside(a.aside) and _inside(a.dest) and _mode(a.mode)
		"make-dir":
			ok = _inside(a.path)
		"aside-file":
			ok = _inside(a.from) and _inside(a.to) and _sha(a.sha)
		"restore-file":
			ok = _inside(a.dest) and _inside(a.source) and _sha(a.sha) and _mode(a.mode) and _matches(a.mtime_ns, "^[0-9]{10,20}$") \
					and _inside(a.staging) and (a.staging as String).get_base_dir() == (a.dest as String).get_base_dir() \
					and _matches((a.staging as String).get_file(), "^\\.rbsb-restore-[0-9a-f]{16}$") \
					and _clean_abs(a.marker) and (a.marker as String).get_base_dir() == dir \
					and _matches((a.marker as String).get_file(), "^restore-[0-9a-f]{16}\\.id$")
	return "" if ok else "an argument is malformed or lies outside the allowed folders"


static func _incomplete(why: String) -> UpdaterResult:
	return UpdaterResult.failure("recovery_incomplete",
			"Recovery could not finish (%s). Nothing will be started; the journal was kept and recovery runs again next time." % why)
