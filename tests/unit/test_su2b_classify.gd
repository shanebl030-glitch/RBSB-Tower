## SU2b-2 / T8: classifying saves with the target build's real reader (SAFE-UPDATES-DESIGN §6.3).
## Runs this project's game as the target, one file per run, on a copy, with a throwaway home and
## data folder, under a time limit. Synthetic corpus only.
## Created By Shane BlackbuRn
extends TestCase

var DIR := ProjectSettings.globalize_path(TestCase.scratch("su2b_classify"))
var CORPUS := DIR.path_join("corpus")
var SCRATCH := DIR.path_join("scratch")


func before_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)
	DirAccess.make_dir_recursive_absolute(SCRATCH)


func after_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)


func _game() -> PackedStringArray:
	return PackedStringArray([OS.get_executable_path(), "--path", ProjectSettings.globalize_path("res://")])


func _classify(file: String, mode := "check-save", command := PackedStringArray(), timeout_s := 60) -> UpdaterResult:
	return SaveClassifier.classify(UpdaterIO.new(), command if not command.is_empty() else _game(), mode, file,
			SaveCodec.SCHEMA_VERSION, SCRATCH, timeout_s)


func test_both_readers_agree_with_the_real_loader_on_the_whole_corpus() -> void:
	var names := SaveCorpus.write(CORPUS)
	var rules := shipped_rules()
	for n: String in names:
		var f := CORPUS.path_join(n + ".rbsbsave")
		var sha := FileAccess.get_sha256(f)
		var size := FileAccess.get_size(f)
		var truth := size > 0 and size <= SaveCodec.MAX_FILE_BYTES and SaveCodec.decode(FileAccess.get_file_as_string(f), rules).ok
		for mode: String in ["check-save", "save-info"]:
			var r := _classify(f, mode)
			check(r.ok, "%s/%s: classified (%s)" % [n, mode, r.error])
			if not r.ok:
				continue
			check_eq(r.value.status == "openable", truth, "%s/%s: verdict %s agrees with Load (%s)" % [n, mode, r.value.status, r.value.get("reason", "")])
			if truth and r.value.status == "openable":
				check_eq(r.value.format, SaveCodec.decode(FileAccess.get_file_as_string(f), rules).schema_version, "%s/%s: format" % [n, mode])
			check_eq(FileAccess.get_sha256(f), sha, "%s/%s: the original is never changed" % [n, mode])
		check_eq(DirAccess.get_directories_at(SCRATCH).size(), 0, "%s: no throwaway folder left" % n)


func test_missing_empty_unsupported_and_damaged_are_told_apart() -> void:
	var names := SaveCorpus.write(CORPUS)
	check(names.size() > 0, "corpus")
	var by := func(n: String) -> Dictionary:
		var r := _classify(CORPUS.path_join(n + ".rbsbsave"))
		return r.value if r.ok else {"status": "error " + r.error}
	check_eq(SaveClassifier.classify(UpdaterIO.new(), _game(), "check-save", CORPUS.path_join("nothing.rbsbsave"), 9, SCRATCH).value.status, "missing", "missing")
	check_eq(by.call("bad-empty").status, "empty", "empty")
	check_eq(by.call("bad-newer-format").status, "unsupported", "a newer format than the target reads")
	check_eq(by.call("bad-checksum").status, "damaged", "damaged")
	check_eq(by.call("bad-not-json").status, "damaged", "not JSON is damaged")
	var ok: Dictionary = by.call("f9-lift-through-office")
	check_eq(ok.status, "openable", "openable")
	check_eq(ok.format, 9, "with its format")
	check(RegEx.create_from_string("^Day [0-9]+ [0-9]{2}:[0-9]{2}$").search(ok.day_time) != null, "and its day and time: %s" % ok.day_time)
	OS.execute("ln", ["-s", CORPUS.path_join("f3.rbsbsave"), CORPUS.path_join("link.rbsbsave")])
	check_eq(by.call("link").status, "unreadable", "a link is never followed")


func test_the_reader_never_writes_to_the_real_data_folder() -> void:
	SaveCorpus.write(CORPUS)
	var real_logs := ProjectSettings.globalize_path("user://logs")
	var before := _listing(real_logs)
	var r := _classify(CORPUS.path_join("f7-mid-journey.rbsbsave"))
	check(r.ok and r.value.status == "openable", "classified: %s" % r.error)
	check(r.value.get("wrote_log", false), "the engine log landed in the throwaway folder")
	check_eq(_listing(real_logs), before, "this user's real log folder is unchanged")


func _listing(dir: String) -> String:
	var out: Array = []
	OS.execute("sh", ["-c", "ls -la --time-style=full-iso \"$1\" 2>/dev/null; true", "sh", dir], out)
	return out[0]


func test_a_hanging_reader_is_killed() -> void:
	SaveCorpus.write(CORPUS)
	var start := Time.get_ticks_msec()
	var r := _classify(CORPUS.path_join("f3.rbsbsave"), "check-save", PackedStringArray(["sh", "-c", "sleep 60", "sh"]), 2)
	var took := Time.get_ticks_msec() - start
	check(r.ok and r.value.status == "unreadable", "a hang is reported unreadable: %s" % (r.value if r.ok else r.error))
	check(took < 10000, "and killed within the limit (%d ms)" % took)
	check_eq(DirAccess.get_directories_at(SCRATCH).size(), 0, "no throwaway folder left")


func test_a_reader_that_changes_its_file_is_not_trusted() -> void:
	SaveCorpus.write(CORPUS)
	var f := CORPUS.path_join("f3.rbsbsave")
	var sha := FileAccess.get_sha256(f)
	var writer := PackedStringArray(["sh", "-c", "f=\"${3#--check-save=}\"; echo x >> \"$f\"; echo 'RBSB-CHECK-SAVE ok format=3 day=1 time=00:00'", "sh"])
	var r := _classify(f, "check-save", writer)
	check(r.ok and r.value.status == "unreadable", "a reader that wrote to its copy is not trusted: %s" % (r.value if r.ok else r.error))
	check_eq(FileAccess.get_sha256(f), sha, "the original was never handed to it")
