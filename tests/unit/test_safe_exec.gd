## SafeExec: running a program with arguments that are passed literally, never interpreted by a
## shell. Measured on Godot 4.7.2 (official and distribution builds): OS.execute runs the command
## through /bin/sh with each argument inside double quotes, so `$NAME`, `$(...)`, backquotes and
## `"` in an argument are interpreted. A folder the player names "$(touch x)" would run `touch x`.
## Every runtime call in the game and the updater goes through SafeExec; a guard test keeps it so.
## Created By Shane BlackbuRn
extends TestCase

const P := preload("res://tests/pkg3_fixtures.gd")
const HOSTILE := ["$HOME", "$(touch %s/dollar)", "`touch %s/backquote`", "say \"hi\"", "it's", "back\\slash", "two  spaces", "new\nline", "-n"]

var _tmp := ""


func before_each() -> void:
	_tmp = OS.get_user_data_dir().path_join("safe_exec_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(_tmp)


func after_each() -> void:
	SafeExec.execute("rm", ["-rf", "--", _tmp])


func _hostile() -> PackedStringArray:
	var out := PackedStringArray()
	for h: String in HOSTILE:
		out.append(h % _tmp if h.contains("%s") else h)
	return out


func _no_markers(why: String) -> void:
	check(not FileAccess.file_exists(_tmp.path_join("dollar")) and not FileAccess.file_exists(_tmp.path_join("backquote")),
			"%s: nothing in an argument was run" % why)


func test_arguments_arrive_exactly_as_given() -> void:
	var args := _hostile()
	var out: Array = []
	var printf_args := PackedStringArray(["%s\\001"]) # \001 separators (a NUL would end the decoded text)
	printf_args.append_array(args)
	check_eq(SafeExec.execute("printf", printf_args, out), 0, "printf ran")
	var got := (out[0] as String).split(char(1), false) if not out.is_empty() else PackedStringArray()
	check_eq(Array(got), Array(args), "every argument arrived unchanged")
	_no_markers("printf")


func test_exit_codes_and_stderr_follow_the_os_execute_contract() -> void:
	var out: Array = []
	check_eq(SafeExec.execute("sh", ["-c", "echo out; echo err >&2; exit 3"], out), 3, "the exit code is returned")
	check_eq((out[0] as String).strip_edges(), "out", "stderr is left out unless asked for")
	out.clear()
	SafeExec.execute("sh", ["-c", "echo out; echo err >&2; exit 3"], out, true)
	check_eq((out[0] as String).strip_edges(), "out\nerr", "and included when asked for")
	check_eq(SafeExec.execute("no-such-program-for-rbsb", [], []), 127, "a missing program is exit 127")
	check_eq(SafeExec.execute("true", []), 0, "output may be ignored")


func test_large_output_is_read_whole() -> void:
	var out: Array = []
	check_eq(SafeExec.execute("seq", ["1", "200000"], out), 0, "ran")
	check_eq((out[0] as String).length(), 1288895, "all of the output")
	out.clear()
	check_eq(SafeExec.execute("sh", ["-c", "seq 1 200000 >&2; echo done"], out), 0, "a lot of discarded stderr does not stall it")


func test_the_updaters_file_tools_handle_a_hostile_folder_name_literally() -> void:
	var dir := _tmp.path_join("Downloads $(touch %s/dollar) `touch %s/backquote` \"q\"" % [_tmp, _tmp])
	check_eq(DirAccess.make_dir_recursive_absolute(dir), OK, "a folder with a hostile name exists")
	var io := UpdaterIO.new()
	var src := dir.path_join("a.txt")
	var f := FileAccess.open(src, FileAccess.WRITE)
	f.store_string("data")
	f.close()
	check_eq(io.kind_of(src), "file", "stat reads it")
	check_eq(io.copy_file(src, dir.path_join("b.txt")), OK, "cp copies it")
	check_eq(FileAccess.get_file_as_string(dir.path_join("b.txt")), "data", "the copy is right")
	check(io.free_bytes(dir) > 0, "df reads its free space")
	_no_markers("stat, cp and df")


func test_an_update_file_in_a_hostile_folder_is_checked_not_executed() -> void:
	var dir := _tmp.path_join("dl $(touch %s/dollar) `touch %s/backquote`" % [_tmp, _tmp])
	DirAccess.make_dir_recursive_absolute(dir)
	var deb := P.deb(dir)
	var fields := DebFileCheck.control_fields(deb)
	check_eq(fields.get("Package", ""), "rbsb-tower-beta", "dpkg-deb reads the package in that folder")
	check(DebFileCheck.newer("0.2.0~beta2", "0.2.0~beta1"), "dpkg compares versions")
	check_eq(DebFileCheck._file_kind(deb), "regular file", "stat sees an ordinary file")
	_no_markers("dpkg-deb, dpkg and stat")


func test_installed_version_reads_dpkg_query_output_literally() -> void:
	# The ${Status} and ${Version} format fields must reach dpkg-query unexpanded (they were
	# expanded to nothing through the shell, so the installed game saw no installed version).
	var out: Array = []
	SafeExec.execute("printf", ["%s", "${Status}|${Version}"], out)
	check_eq(out[0], "${Status}|${Version}", "format fields are passed as written")


func test_no_game_updater_or_tool_code_calls_os_execute_directly() -> void:
	var offenders: PackedStringArray = []
	var stack: Array[String] = ["res://src", "res://updater", "res://tools"]
	while not stack.is_empty():
		var d: String = stack.pop_back()
		if d == "res://src/prototype":
			continue
		for name: String in DirAccess.get_files_at(d):
			if not name.ends_with(".gd") or d.path_join(name) == "res://src/updater_core/safe_exec.gd":
				continue
			var text := FileAccess.get_file_as_string(d.path_join(name))
			if RegEx.create_from_string("\\bOS\\.(execute|create_process)\\s*\\(").search(text) != null:
				offenders.append(d.path_join(name))
		for sub: String in DirAccess.get_directories_at(d):
			stack.append(d.path_join(sub))
	check(offenders.is_empty(), "every runtime command goes through SafeExec: %s" % ", ".join(offenders))
