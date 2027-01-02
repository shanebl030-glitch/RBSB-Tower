## Classifies a save file against a target build with that build's own reader
## (SAFE-UPDATES-DESIGN §6.3, T8; SU2b-2).
##
## Modes:
## - **check-save** (builds made with the updater): `-- --check-save=FILE` prints
##   `RBSB-CHECK-SAVE ok format=F day=D time=HH:MM` or `RBSB-CHECK-SAVE refused <reason>`.
## - **save-info** (the legacy 6526a9b build): `-- --save-info=FILE` prints
##   `<name>: OK - Day D · HH:MM, …, format F, saved …` or `<name>: NOT READABLE - <reason>`.
##
## Isolation: the reader never sees the original file or the real data folder.
## - It gets a **copy**, in a fresh private throwaway folder.
## - It runs with a cleared environment: throwaway HOME and XDG folders, PATH=/usr/bin:/bin,
##   LC_ALL=C. The engine log it writes lands in the throwaway folder (measured on 6526a9b).
## - `timeout -k 2` kills a hang.
## - The copy is hashed afterwards. A reader that changed it is not trusted (`unreadable`).
## - The throwaway folder is removed afterwards.
##
## Statuses, which tell apart what James 8077934920 asked for:
## | Status | Meaning |
## |---|---|
## | missing | no file |
## | empty | zero bytes |
## | unsupported | a save whose declared format is newer than the target reads; not run |
## | openable | the target's reader opens it; with its format and day/time |
## | damaged | the reader refuses it; with its reason |
## | unreadable | the reader could not give a verdict (a link or special file, a hang, a crash, output it cannot parse, or it changed its copy) |
## Created By Shane BlackbuRn
class_name SaveClassifier
extends RefCounted

const MARK := "RBSB-CHECK-SAVE "


static func classify(io: UpdaterIO, command: PackedStringArray, mode: String, file: String, max_format: int,
		scratch_parent: String, timeout_s: int = 30) -> UpdaterResult:
	if not mode in ["check-save", "save-info"] or command.is_empty() or timeout_s < 1:
		return UpdaterResult.failure("bad_request", "Invalid reader mode, command or time limit.")
	if not UpdaterIO.exists_any(file):
		return UpdaterResult.success({"status": "missing"})
	if io.kind_of(file) != "file":
		return UpdaterResult.success({"reason": "not a regular file (never followed)", "status": "unreadable"})
	var size := FileAccess.get_size(file)
	if size == 0:
		return UpdaterResult.success({"status": "empty"})
	var header := SaveSnapshot.header_of("slot", FileAccess.get_file_as_bytes(file) if size <= SaveSnapshot.MAX_HEADER_BYTES else PackedByteArray())
	if header.get("status") == "save" and int(header.schema) > max_format:
		return UpdaterResult.success({"format": header.schema, "reason": "format %d is newer than the target reads (up to %d)" % [header.schema, max_format],
				"status": "unsupported"})
	var work := scratch_parent.path_join("reader-" + Crypto.new().generate_random_bytes(8).hex_encode())
	if io.mkdir_private(work) != OK:
		return UpdaterResult.failure("io_failed", "Could not create a throwaway folder for the save reader.")
	var result := _run(io, command, mode, file, work, timeout_s)
	if io.remove_tree(work) != OK:
		return UpdaterResult.failure("io_failed", "Could not remove the save reader's throwaway folder %s." % work)
	return result


static func _run(io: UpdaterIO, command: PackedStringArray, mode: String, file: String, work: String, timeout_s: int) -> UpdaterResult:
	var home := work.path_join("home")
	var data := work.path_join("data")
	for d: String in [home, data, work.path_join("in")]:
		if io.mkdir_private(d) != OK:
			return UpdaterResult.failure("io_failed", "Could not prepare the save reader's throwaway folder.")
	var copy := work.path_join("in").path_join(file.get_file())
	if io.copy_file(file, copy) != OK or UpdaterIO.sha256_file(copy) != UpdaterIO.sha256_file(file):
		return UpdaterResult.failure("io_failed", "Could not copy the save for the reader.")
	var sha := UpdaterIO.sha256_file(copy)
	var args := PackedStringArray(["-k", "2", str(timeout_s), "env", "-i", "HOME=" + home, "XDG_DATA_HOME=" + data,
			"XDG_CONFIG_HOME=" + home.path_join(".config"), "XDG_CACHE_HOME=" + home.path_join(".cache"),
			"PATH=/usr/bin:/bin", "LC_ALL=C"])
	args.append_array(command)
	args.append_array(["--headless", "--", "--%s=%s" % [mode, copy]])
	var out: Array = []
	var code := SafeExec.execute("timeout", args, out, true)
	var text: String = out[0] if not out.is_empty() else ""
	var wrote_log := not _find_logs(data).is_empty()
	if code == 124 or code == 137:
		return UpdaterResult.success({"reason": "the reader did not finish within %d s and was stopped" % timeout_s, "status": "unreadable"})
	if UpdaterIO.sha256_file(copy) != sha:
		return UpdaterResult.success({"reason": "the reader changed its copy of the file", "status": "unreadable"})
	var v := _parse_check(text, code) if mode == "check-save" else _parse_info(text, copy.get_file(), code)
	v["wrote_log"] = wrote_log
	return UpdaterResult.success(v)


static func _find_logs(dir: String) -> PackedStringArray:
	var out: Array = []
	SafeExec.execute("find", [dir, "-name", "*.log", "-type", "f"], out)
	return (out[0] as String).strip_edges().split("\n", false) if not out.is_empty() else PackedStringArray()


## The reader protocols (James 8080338494 #1). A verdict counts only when it is the single
## well-formed verdict line and the process exited with the status that protocol gives for it:
## - check-save: exactly one line starting `RBSB-CHECK-SAVE`; `ok` with exit 0, `refused` with
##   exit 1.
## - save-info (6526a9b): exactly one line starting `<file name>:`; its `--save-info` always
##   quits with 0 (game_controller.gd at that commit), so any other status is abnormal.
## Anything else (another status, a crash, no verdict, two verdicts, a malformed one) is
## `unreadable`: the reader did not give a trustworthy answer.
static func _lines(text: String) -> PackedStringArray:
	return text.replace("\r", "").split("\n", false)


static func _unreadable(why: String) -> Dictionary:
	return {"reason": why, "status": "unreadable"}


static func _parse_check(text: String, code: int) -> Dictionary:
	var marked: Array = Array(_lines(text)).filter(func(l: String) -> bool: return l.begins_with("RBSB-CHECK-SAVE"))
	if marked.size() != 1:
		return _unreadable("the reader gave %s" % ("no verdict" if marked.is_empty() else "%d verdicts" % marked.size()))
	var line: String = marked[0]
	var ok := RegEx.create_from_string("^RBSB-CHECK-SAVE ok format=([0-9]{1,4}) day=([0-9]{1,9}) time=([0-9]{2}:[0-9]{2})$").search(line)
	if ok != null:
		if code != 0:
			return _unreadable("the reader said ok but exited with status %d" % code)
		return {"day_time": "Day %s %s" % [ok.get_string(2), ok.get_string(3)], "format": int(ok.get_string(1)), "status": "openable"}
	var no := RegEx.create_from_string("^RBSB-CHECK-SAVE refused ([\\x20-\\x7e]{1,500})$").search(line)
	if no != null:
		if code != 1:
			return _unreadable("the reader refused the file but exited with status %d" % code)
		return {"reason": no.get_string(1), "status": "damaged"}
	return _unreadable("the reader's verdict is malformed")


static func _parse_info(text: String, name: String, code: int) -> Dictionary:
	var marked: Array = Array(_lines(text)).filter(func(l: String) -> bool: return l.begins_with(name + ":"))
	if marked.size() != 1:
		return _unreadable("the reader gave %s" % ("no verdict" if marked.is_empty() else "%d verdicts" % marked.size()))
	if code != 0:
		return _unreadable("the reader exited with status %d" % code)
	var line: String = marked[0]
	# The copy's name is a save file name (letters, digits, '.', '_', '-'), so '.' is the only
	# character with a meaning in a pattern.
	var esc := name.replace(".", "\\.")
	var ok := RegEx.create_from_string("^%s: OK - Day ([0-9]{1,9}) \\S+ ([0-9]{2}:[0-9]{2}), .*, format ([0-9]{1,4}), saved .*$" % esc).search(line)
	if ok != null:
		return {"day_time": "Day %s %s" % [ok.get_string(1), ok.get_string(2)], "format": int(ok.get_string(3)), "status": "openable"}
	var no := RegEx.create_from_string("^%s: NOT READABLE - (.{1,500})$" % esc).search(line)
	if no != null:
		return {"reason": no.get_string(1), "status": "damaged"}
	return _unreadable("the reader's verdict is malformed")
