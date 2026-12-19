## Headless test runner.
##   godot --headless --path . --script res://tests/run_tests.gd [-- --filter=<text>]
## Exit code 0 when every test passes, 1 otherwise. Writes test-output/test-results.json.
extends SceneTree

const SUITE_DIRS: Array[String] = ["res://tests/unit", "res://tests/integration"]


func _initialize() -> void:
	_run.call_deferred()


var _capture := ErrorCapture.new()


func _run() -> void:
	OS.add_logger(_capture)
	# Private fixture folder for this process; start empty even if a PID is reused.
	TestCase.remove_tree(TestCase.run_dir())
	DirAccess.make_dir_recursive_absolute(TestCase.run_dir())
	var filter := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--filter="):
			filter = arg.trim_prefix("--filter=")
	var started := Time.get_ticks_msec()
	var passed := 0
	var failed := 0
	var assertions := 0
	var report: Array[Dictionary] = []
	for dir_path: String in SUITE_DIRS:
		for file_name: String in _list_scripts(dir_path):
			_capture.take()
			var script: GDScript = load(dir_path.path_join(file_name))
			var load_errors := _capture.take()
			if script == null or not script.can_instantiate() or not load_errors.is_empty():
				print("  FAIL  %s (script failed to load)" % file_name)
				for e: String in load_errors:
					print("        - %s" % e)
				report.append({"name": file_name, "result": "fail", "reasons": Array(load_errors)})
				failed += 1
				continue
			var methods: Array[String] = []
			for m: Dictionary in script.get_script_method_list():
				var method_name: String = m["name"]
				if method_name.begins_with("test_") and not methods.has(method_name):
					methods.append(method_name)
			methods.sort()
			for method_name: String in methods:
				var full_name := "%s::%s" % [file_name.get_basename(), method_name]
				if not filter.is_empty() and not full_name.contains(filter):
					continue
				var test: TestCase = script.new()
				test.tree = self
				test.reset_results()
				_capture.take()
				await test.before_each()
				await test.call(method_name)
				await test.after_each()
				assertions += test.assertion_count()
				var engine_errors := _capture.take()
				for e: String in engine_errors:
					if not test.expected_engine_errors.any(func(pattern: String) -> bool: return e.contains(pattern)):
						test.fail("engine reported %s" % e)
				if test.failures().is_empty() and test.assertion_count() > 0:
					passed += 1
					print("  PASS  %s (%d checks)" % [full_name, test.assertion_count()])
					report.append({"name": full_name, "result": "pass", "checks": test.assertion_count()})
				else:
					failed += 1
					var reasons := test.failures()
					if test.assertion_count() == 0:
						reasons.append("test made no assertions")
					print("  FAIL  %s" % full_name)
					for reason: String in reasons:
						print("        - %s" % reason)
					report.append({"name": full_name, "result": "fail", "reasons": Array(reasons)})
	var elapsed := Time.get_ticks_msec() - started
	print("")
	print("RESULT: %d passed, %d failed, 0 skipped, %d checks, %.1fs" % [passed, failed, assertions, elapsed / 1000.0])
	_write_report(report, passed, failed, assertions, elapsed)
	TestCase.remove_tree(TestCase.run_dir())
	OS.remove_logger(_capture)
	quit(0 if failed == 0 and passed > 0 else 1)


func _list_scripts(dir_path: String) -> Array[String]:
	var names: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return names
	for f: String in dir.get_files():
		if f.begins_with("test_") and f.ends_with(".gd"):
			names.append(f)
	names.sort()
	return names


func _write_report(report: Array[Dictionary], passed: int, failed: int, assertions: int, elapsed: int) -> void:
	var out_dir := ProjectSettings.globalize_path("res://").path_join("test-output")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var f := FileAccess.open(out_dir.path_join("test-results.json"), FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"engine": Engine.get_version_info()["string"],
		"passed": passed, "failed": failed, "skipped": 0, "checks": assertions,
		"elapsed_ms": elapsed, "tests": report,
	}, "\t"))
	f.close()
