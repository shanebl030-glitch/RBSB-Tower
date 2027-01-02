## SU2a: the updater's checked I/O layer and its fault injection (SAFE-UPDATES-DESIGN §8.3,
## §8.6, §14.3 (d); James 8076232906 point 2). Throwaway folders only.
## Created By Shane BlackbuRn
extends TestCase

var DIR := ProjectSettings.globalize_path(TestCase.scratch("su2_io"))


func before_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)
	DirAccess.make_dir_recursive_absolute(DIR)


func after_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)


func _bytes(s: String) -> PackedByteArray:
	return s.to_utf8_buffer()


func test_private_folders_are_exclusive_0700_owned_and_never_links() -> void:
	var io := UpdaterIO.new()
	var p := DIR.path_join("private")
	check_eq(io.mkdir_private(p), OK, "created")
	check_eq(FileAccess.get_unix_permissions(p), 448, "mode 0700, checked")
	check_eq(io.mkdir_private(p), ERR_ALREADY_EXISTS, "a second create is refused")
	OS.execute("ln", ["-s", DIR.path_join("elsewhere"), DIR.path_join("link")])
	check(io.mkdir_private(DIR.path_join("link")) != OK, "a dangling link in the way is refused")
	check(not DirAccess.dir_exists_absolute(DIR.path_join("elsewhere")), "and its target is not created")
	check_eq(io.owner_and_mode(p), "%d 700" % io.uid(), "owner and mode read back with stat")


func test_new_files_are_exclusive_and_links_are_never_followed() -> void:
	var io := UpdaterIO.new()
	var f := DIR.path_join("a.txt")
	check_eq(io.write_new(f, _bytes("one")), OK, "written")
	check_eq(io.write_new(f, _bytes("two")), ERR_ALREADY_EXISTS, "an existing file is refused")
	check_eq(FileAccess.get_file_as_string(f), "one", "and kept")
	OS.execute("ln", ["-s", DIR.path_join("target"), DIR.path_join("dangling")])
	check(io.write_new(DIR.path_join("dangling"), _bytes("x")) != OK, "writing through a dangling link is refused")
	check(not FileAccess.file_exists(DIR.path_join("target")), "the link target was not created")


func test_no_replace_rename_never_overwrites_or_nests() -> void:
	var io := UpdaterIO.new()
	DirAccess.make_dir_absolute(DIR.path_join("src"))
	DirAccess.make_dir_absolute(DIR.path_join("dst"))
	io.write_new(DIR.path_join("dst/keep"), _bytes("keep"))
	check_eq(io.rename_noreplace(DIR.path_join("src"), DIR.path_join("dst")), ERR_ALREADY_EXISTS, "an existing folder is refused")
	check(DirAccess.dir_exists_absolute(DIR.path_join("src")), "the source stays")
	check_eq(DirAccess.get_directories_at(DIR.path_join("dst")).size(), 0, "nothing nested")
	check_eq(io.rename_noreplace(DIR.path_join("src"), DIR.path_join("new")), OK, "a free name works")
	check(DirAccess.dir_exists_absolute(DIR.path_join("new")) and not DirAccess.dir_exists_absolute(DIR.path_join("src")), "moved")


func test_an_injected_failure_does_nothing_and_a_write_failure_is_a_short_write() -> void:
	var io := UpdaterIO.new()
	io.fail_op = 1
	check(io.mkdir_private(DIR.path_join("x")) != OK, "the first operation fails")
	check(not DirAccess.dir_exists_absolute(DIR.path_join("x")), "and did nothing")
	check_eq(io.mkdir_private(DIR.path_join("x")), OK, "the next one works")
	var io2 := UpdaterIO.new()
	io2.fail_op = 1
	check(io2.write_new(DIR.path_join("short.bin"), _bytes("0123456789")) != OK, "a failed write reports failure")
	check_eq(FileAccess.get_file_as_string(DIR.path_join("short.bin")), "01234", "after a short write of half the bytes")


func test_a_kill_stops_every_later_operation() -> void:
	var io := UpdaterIO.new()
	io.kill_op = 3 # mkdir_private is two operations: create, then chmod
	check_eq(io.mkdir_private(DIR.path_join("a")), OK, "operations 1-2 run")
	check(io.mkdir_private(DIR.path_join("b")) != OK, "operation 3 is the crash")
	check(io.killed, "the process counts as killed")
	check(io.mkdir_private(DIR.path_join("c")) != OK, "nothing runs after a kill")
	check(not DirAccess.dir_exists_absolute(DIR.path_join("b")) and not DirAccess.dir_exists_absolute(DIR.path_join("c")), "and nothing happened")


func test_sync_and_chmod_results_are_checked() -> void:
	var io := UpdaterIO.new()
	var f := DIR.path_join("f")
	io.write_new(f, _bytes("x"))
	check_eq(io.sync([f, DIR]), OK, "sync of a file and its folder")
	check(io.sync([DIR.path_join("missing")]) != OK, "sync of a missing path is an error, not ignored")
	check_eq(io.chmod(f, 256), OK, "chmod 0400")
	check_eq(FileAccess.get_unix_permissions(f), 256, "applied")
	check(io.chmod(DIR.path_join("missing"), 420) != OK, "chmod of a missing path is an error")


# --- SU2b carry-forward (James 8077934920) ----------------------------------------------------

func test_entry_kinds_are_read_without_locale_dependent_text() -> void:
	var io := UpdaterIO.new()
	io.write_new(DIR.path_join("f"), _bytes("x"))
	io.write_new(DIR.path_join("e"), PackedByteArray())
	DirAccess.make_dir_absolute(DIR.path_join("d"))
	OS.execute("ln", ["-s", DIR.path_join("f"), DIR.path_join("l")])
	check_eq(io.kind_of(DIR.path_join("f")), "file", "regular file (from the raw st_mode bits)")
	check_eq(io.kind_of(DIR.path_join("e")), "file", "an empty file is still a regular file")
	check_eq(io.kind_of(DIR.path_join("d")), "dir", "folder")
	check_eq(io.kind_of(DIR.path_join("l")), "link", "a link is reported as a link, not followed")
	check_eq(io.kind_of(DIR.path_join("none")), "", "missing")


func test_sha256_of_empty_input_is_the_standard_value_without_engine_errors() -> void:
	var empty := "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
	check_eq(RsaKey.sha256_hex(PackedByteArray()), empty, "empty bytes")
	var io := UpdaterIO.new()
	io.write_new(DIR.path_join("empty"), PackedByteArray())
	check_eq(UpdaterIO.sha256_file(DIR.path_join("empty")), empty, "empty file")


func test_syncs_are_recorded_and_a_persistent_failure_keeps_failing() -> void:
	var io := UpdaterIO.new()
	io.write_new(DIR.path_join("f"), _bytes("x"))
	check_eq(io.sync([DIR.path_join("f"), DIR]), OK, "synced")
	check(io.synced.has(DIR) and io.synced.has(DIR.path_join("f")), "the synced paths are recorded")
	var bad := UpdaterIO.new()
	bad.fail_always_name = "sync"
	check(bad.sync([DIR]) != OK and bad.sync([DIR]) != OK, "every sync fails, not only the first")
	check_eq(bad.mkdir_private(DIR.path_join("ok")), OK, "other operations still work")

