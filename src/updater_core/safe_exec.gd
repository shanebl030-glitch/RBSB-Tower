## Runs a program with its arguments passed literally: never through a shell.
##
## Why: on Godot 4.7.2 (measured on the official build and a distribution build) OS.execute runs the
## command through /bin/sh with each argument placed inside double quotes, whether or not output is
## read. `$NAME`, `$(...)`, backquotes and `"` in an argument are therefore interpreted: a folder
## named "$(touch x)" runs `touch x`, and dpkg-query's "${Version}" arrives empty.
## OS.execute_with_pipe and OS.create_process use execvp and pass arguments as given (measured).
##
## execute() mirrors OS.execute: the program's exit code, its standard output appended to `output`
## as one string, standard error included only when `read_stderr` is true (otherwise discarded), and
## 127 when the program cannot be started. It runs `/bin/sh -c 'exec "$0" "$@"' program args...`
## through execute_with_pipe: the script is fixed, and "$0"/"$@" hand the arguments to exec without
## evaluating them; the shell is only there to redirect standard error and report 127.
## Created By Shane BlackbuRn
class_name SafeExec
extends RefCounted

const _MERGE := "exec \"$0\" \"$@\" 2>&1"
const _DISCARD := "exec \"$0\" \"$@\" 2>/dev/null"
const _CHUNK := 65536


static func execute(program: String, arguments: PackedStringArray, output: Array = [], read_stderr: bool = false) -> int:
	var argv := PackedStringArray(["-c", _MERGE if read_stderr else _DISCARD, program])
	argv.append_array(arguments)
	var p := OS.execute_with_pipe("/bin/sh", argv, true)
	if p.is_empty():
		return -1
	var stdio: FileAccess = p.stdio
	var bytes := PackedByteArray()
	while true:
		var chunk := stdio.get_buffer(_CHUNK)
		if chunk.is_empty():
			break
		bytes.append_array(chunk)
	stdio.close()
	(p.stderr as FileAccess).close()
	var pid: int = p.pid
	while OS.is_process_running(pid):
		OS.delay_msec(1)
	output.append(bytes.get_string_from_utf8())
	return OS.get_process_exit_code(pid)


## Starts a program and does not wait for it (OS.create_process passes arguments literally).
static func spawn(program: String, arguments: PackedStringArray) -> int:
	return OS.create_process(program, arguments)
