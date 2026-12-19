## Engine logger that records every error/warning raised while tests run, so a test that
## triggers a script error fails even if its own assertions pass.
class_name ErrorCapture
extends Logger

var _mutex := Mutex.new()
var _errors: PackedStringArray = PackedStringArray()


func _log_error(function: String, file: String, line: int, code: String, rationale: String,
		_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
	var kind := "WARNING" if error_type == ERROR_TYPE_WARNING else "ERROR"
	var text := "%s: %s (%s:%d %s)" % [kind, rationale if not rationale.is_empty() else code, file, line, function]
	_mutex.lock()
	_errors.append(text)
	_mutex.unlock()


func _log_message(_message: String, _error: bool) -> void:
	pass


## Returns and clears the errors collected so far.
func take() -> PackedStringArray:
	_mutex.lock()
	var copy := _errors.duplicate()
	_errors.clear()
	_mutex.unlock()
	return copy
