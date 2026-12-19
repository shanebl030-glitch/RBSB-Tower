## Minimal test base class (no third-party test framework is used).
## Test methods are named `test_*`; they may `await` (integration tests use frames).
class_name TestCase
extends RefCounted

var _failures: PackedStringArray = PackedStringArray()
var _assertions: int = 0
## Set by the runner: the SceneTree, for integration tests that need nodes and frames.
var tree: SceneTree
## Substrings of engine errors a test deliberately provokes (e.g. invalid file access).
var expected_engine_errors: Array[String] = []


func before_each() -> void:
	pass


func after_each() -> void:
	pass


func failures() -> PackedStringArray:
	return _failures


func reset_results() -> void:
	_failures = PackedStringArray()
	_assertions = 0


func assertion_count() -> int:
	return _assertions


func check(condition: bool, message: String) -> bool:
	_assertions += 1
	if not condition:
		_failures.append(message)
	return condition


func check_eq(actual: Variant, expected: Variant, message: String = "") -> bool:
	_assertions += 1
	if typeof(actual) != typeof(expected) or actual != expected:
		_failures.append("%s (expected %s, got %s)" % [message, var_to_str(expected), var_to_str(actual)])
		return false
	return true


func fail(message: String) -> void:
	_assertions += 1
	_failures.append(message)


## Loads the shipped rules; every test relies on them being valid.
func shipped_rules() -> GameRules:
	var rules := GameRules.load_default()
	check(rules.is_valid(), "shipped rules must be valid: %s" % ", ".join(rules.errors))
	return rules


func wait_frames(count: int) -> void:
	for i in count:
		await tree.process_frame
