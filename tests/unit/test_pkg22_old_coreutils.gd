## PKG2.2 (owner approval 8169883813: "PKG2 accepted with the coreutils limitation ... until a
## Mint 21/Ubuntu 22.04-compatible no-replace rename is implemented and verified").
##
## On coreutils older than 9.4 (Mint 21 / Ubuntu 22.04 ship 8.32), measured with Ubuntu's own
## 8.32 binaries:
## - `mv -n -T` already renames with renameat2(RENAME_NOREPLACE) (never replaces a file or a
##   folder), but exits 0 when it refuses, and has no `--no-copy`: across two bind mounts of one
##   filesystem (same device number) it gets EXDEV and silently copies, then deletes the source;
## - `cp --update=none` does not exist (`cp -n` is the same exclusive, never-replacing copy).
##
## So the I/O layer asks the tools what they support, once per UpdaterIO:
## - with `mv --no-copy` and `cp --update=none` (coreutils >= 9.4) it behaves exactly as before;
## - without them it copies with `cp -n`, and renames with `mv -n -T` only when the source and the
##   destination folder are on the same mount (findmnt's mount ID), so rename(2) cannot meet
##   EXDEV and mv never falls back to copying. Anything it can't confirm is refused before a
##   change, as before.
##
## The stand-ins below behave like coreutils 8.32 where it matters; the real 8.32 binaries are
## exercised by tools/tests/test_rename_bind_mount.sh (a real bind mount), and real Ubuntu 22.04 /
## Mint 21 systems by the package lifecycle test. Throwaway folders only.
## Created By Shane BlackbuRn
extends TestCase

var DIR := ProjectSettings.globalize_path(TestCase.scratch("pkg22"))
var BIN := DIR.path_join("old-bin")
var rules := GameRules.load_default()


func before_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)
	DirAccess.make_dir_recursive_absolute(BIN)
	DirAccess.make_dir_recursive_absolute(DIR.path_join("w"))
	# mv as in coreutils 8.32: no --no-copy, and a refused -n rename still exits 0.
	_script("mv", """#!/bin/sh
for a in "$@"; do [ "$a" = --no-copy ] && { echo "mv: unrecognized option '--no-copy'" >&2; exit 1; }; done
src=""; dst=""
for a in "$@"; do src="$dst"; dst="$a"; done
mv "$@"; rc=$?
if [ $rc -ne 0 ] && [ -e "$src" ] && [ -e "$dst" ]; then exit 0; fi
exit $rc
""")
	# cp as in coreutils 8.32: --update takes no argument.
	_script("cp", """#!/bin/sh
for a in "$@"; do case "$a" in --update=*) echo "cp: option '--update' doesn't allow an argument" >&2; exit 1;; esac; done
exec cp "$@"
""")
	# findmnt as installed (util-linux 2.37 on Mint 21 has the ID column); replaced per test.
	_script("findmnt", """#!/bin/sh
exec findmnt "$@"
""")


func after_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)


func _script(name: String, body: String) -> void:
	var p := BIN.path_join(name)
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(body)
	f.close()
	OS.execute("chmod", ["755", p])


func _old_io() -> UpdaterIO:
	var io := UpdaterIO.new()
	io.mv_tool = BIN.path_join("mv")
	io.cp_tool = BIN.path_join("cp")
	io.findmnt_tool = BIN.path_join("findmnt")
	return io


func _put(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _ino(path: String) -> String:
	var out: Array = []
	OS.execute("stat", ["-c", "%d:%i", "--", path], out)
	return (out[0] as String).strip_edges() if not out.is_empty() else ""


func test_the_tools_report_what_they_support() -> void:
	var old := _old_io()
	check(not old.mv_has_no_copy(), "the 8.32-like mv has no --no-copy")
	check(not old.cp_has_update_none(), "the 8.32-like cp has no --update=none")
	var cur := UpdaterIO.new()
	var out: Array = []
	OS.execute("mv", ["--version"], out)
	var v := (out[0] as String).get_slice("\n", 0).get_slice(" ", 3) if not out.is_empty() else ""
	var maj := v.get_slice(".", 0).to_int()
	var mnr := v.get_slice(".", 1).to_int()
	var new_enough := maj > 9 or (maj == 9 and mnr >= 4)
	check_eq(cur.mv_has_no_copy(), new_enough, "this system's mv (%s) is read correctly" % v)
	check_eq(cur.cp_has_update_none(), new_enough or (maj == 9 and mnr >= 3), "and its cp")


func test_old_coreutils_rename_a_file_and_a_folder_in_place() -> void:
	var io := _old_io()
	var w := DIR.path_join("w")
	_put(w.path_join("a.txt"), "one")
	var ino := _ino(w.path_join("a.txt"))
	check_eq(io.rename_noreplace(w.path_join("a.txt"), w.path_join("b.txt")), OK, "a file is renamed")
	check_eq(_ino(w.path_join("b.txt")), ino, "the same file (a rename, not a copy)")
	check(not UpdaterIO.exists_any(w.path_join("a.txt")), "the old name is gone")
	DirAccess.make_dir_absolute(w.path_join("d"))
	_put(w.path_join("d/k"), "k")
	ino = _ino(w.path_join("d"))
	check_eq(io.rename_noreplace(w.path_join("d"), w.path_join("e")), OK, "a folder is renamed")
	check_eq(_ino(w.path_join("e")), ino, "the same folder")
	check_eq(FileAccess.get_file_as_string(w.path_join("e/k")), "k", "with its contents")


func test_old_coreutils_never_replace_or_nest() -> void:
	var io := _old_io()
	var w := DIR.path_join("w")
	_put(w.path_join("src.txt"), "new")
	_put(w.path_join("dst.txt"), "keep")
	check_eq(io.rename_noreplace(w.path_join("src.txt"), w.path_join("dst.txt")), ERR_ALREADY_EXISTS, "an existing file is refused")
	check_eq(FileAccess.get_file_as_string(w.path_join("dst.txt")), "keep", "and kept")
	check_eq(FileAccess.get_file_as_string(w.path_join("src.txt")), "new", "the source stays")
	DirAccess.make_dir_absolute(w.path_join("sd"))
	DirAccess.make_dir_absolute(w.path_join("dd"))
	check_eq(io.rename_noreplace(w.path_join("sd"), w.path_join("dd")), ERR_ALREADY_EXISTS, "an existing (empty) folder is refused")
	check(DirAccess.dir_exists_absolute(w.path_join("sd")), "the source folder stays")
	check_eq(DirAccess.get_directories_at(w.path_join("dd")).size(), 0, "nothing nested")


## The mv itself refusing (a name that appeared after the check, which renameat2 catches) exits 0
## in 8.32: the result must still be "already exists", never OK.
func test_a_refusal_that_exits_zero_is_still_a_refusal() -> void:
	var io := _old_io()
	var w := DIR.path_join("w")
	_put(w.path_join("src.txt"), "new")
	_put(w.path_join("dst.txt"), "keep")
	# Skip the layer's own pre-check by calling mv the way rename_noreplace does.
	var out: Array = []
	var code := OS.execute(io.mv_tool, ["-n", "-T", "--", w.path_join("src.txt"), w.path_join("dst.txt")], out, true)
	check_eq(code, 0, "the stand-in, like 8.32, exits 0 on a refused rename")
	check_eq(FileAccess.get_file_as_string(w.path_join("dst.txt")), "keep", "nothing replaced")
	check_eq(io._noreplace_result(code, w.path_join("src.txt"), w.path_join("dst.txt"), _ino(w.path_join("src.txt"))), ERR_ALREADY_EXISTS,
			"and the layer reads it as a refusal")


## Two mounts (findmnt reports different mount IDs): refused before mv runs, nothing moved.
## A real bind mount is in tools/tests/test_rename_bind_mount.sh.
func test_old_coreutils_refuse_a_rename_between_two_mounts() -> void:
	var io := _old_io()
	var w := DIR.path_join("w")
	DirAccess.make_dir_absolute(w.path_join("a"))
	DirAccess.make_dir_absolute(w.path_join("b"))
	_put(w.path_join("a/f"), "data")
	_script("findmnt", """#!/bin/sh
for a in "$@"; do last="$a"; done
case "$last" in */b|*/b/*) echo 99;; *) echo 28;; esac
""")
	# An 8.32-like mv that records every rename it is asked for (its capability check is not one).
	_script("mv", """#!/bin/sh
case " $* " in *" --version "*) exit 1;; esac
echo called >> "%s"
exit 1
""" % DIR.path_join("mv-called"))
	check_eq(io.rename_noreplace(w.path_join("a/f"), w.path_join("b/f")), ERR_UNAVAILABLE, "refused: different mounts")
	check(not UpdaterIO.exists_any(DIR.path_join("mv-called")), "before mv ran")
	check_eq(FileAccess.get_file_as_string(w.path_join("a/f")), "data", "the source is untouched")
	check(not UpdaterIO.exists_any(w.path_join("b/f")), "nothing copied")


## Without a working findmnt the mount can't be confirmed: refused before anything happens.
func test_old_coreutils_refuse_when_the_mount_cannot_be_read() -> void:
	var io := _old_io()
	var w := DIR.path_join("w")
	_put(w.path_join("a.txt"), "one")
	_script("findmnt", """#!/bin/sh
exit 1
""")
	check_eq(io.rename_noreplace(w.path_join("a.txt"), w.path_join("b.txt")), ERR_UNAVAILABLE, "refused: mount unknown")
	check_eq(FileAccess.get_file_as_string(w.path_join("a.txt")), "one", "the source is untouched")
	check(not UpdaterIO.exists_any(w.path_join("b.txt")), "nothing made")


## With coreutils >= 9.4 nothing changes: --no-copy is still used, and findmnt is never needed.
func test_new_coreutils_keep_the_no_copy_rename() -> void:
	var io := UpdaterIO.new()
	if not io.mv_has_no_copy():
		check(true, "this system's mv has no --no-copy (covered by the old-coreutils tests)")
		return
	io.findmnt_tool = DIR.path_join("no-such-findmnt")
	var w := DIR.path_join("w")
	_put(w.path_join("a.txt"), "one")
	check_eq(io.rename_noreplace(w.path_join("a.txt"), w.path_join("b.txt")), OK, "renamed with mv --no-copy, without findmnt")


func test_old_coreutils_copy_exclusively_keeping_mode_and_time() -> void:
	var io := _old_io()
	var w := DIR.path_join("w")
	_put(w.path_join("s"), "payload")
	OS.execute("chmod", ["640", w.path_join("s")])
	OS.execute("touch", ["-m", "-d", "@1700000000.123456789", "--", w.path_join("s")])
	check_eq(io.copy_file(w.path_join("s"), w.path_join("c")), OK, "copied with cp -n")
	check_eq(FileAccess.get_file_as_string(w.path_join("c")), "payload", "same bytes")
	var st: Array = []
	OS.execute("stat", ["-c", "%a %.9Y", "--", w.path_join("c")], st)
	check_eq((st[0] as String).strip_edges(), "640 1700000000.123456789", "mode and nanosecond time kept")
	_put(w.path_join("taken"), "keep")
	check_eq(io.copy_file(w.path_join("s"), w.path_join("taken")), ERR_ALREADY_EXISTS, "an existing file is refused")
	check_eq(FileAccess.get_file_as_string(w.path_join("taken")), "keep", "and kept")


## The whole PKG2 import, backup snapshot included, on the 8.32-like tools.
func test_the_import_works_on_old_coreutils() -> void:
	var src := DIR.path_join("RBSB-Tower")
	var dst := DIR.path_join("RBSB-Tower-Beta")
	DirAccess.make_dir_recursive_absolute(dst)
	var state := TowerState.new(rules)
	for p: Array in [["lobby", 0, 0], ["lobby", 6, 0], ["office", 0, 1]]:
		check(state.build(p[0], p[1], p[2]).is_ok(), "fixture: build %s" % p[0])
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	DirAccess.make_dir_recursive_absolute(src.path_join("saves"))
	check(SaveStore.new(rules, src.path_join("saves")).save_slot(1, state, sim).ok, "fixture: saved")
	# The beta already has a tower: the snapshot must back it up first.
	DirAccess.make_dir_recursive_absolute(dst.path_join("saves"))
	check(SaveStore.new(rules, dst.path_join("saves")).save_slot(3, state, sim).ok, "fixture: the beta's own tower")
	var io := _old_io()
	var r := ProfileImport.new(rules).run(src, dst, {1: 2}, false, io)
	check(r.ok, "import ok on old coreutils: %s" % r.error)
	check(r.snapshot != "" and SaveSnapshot.verify(r.snapshot).ok, "the backup snapshot verifies")
	var store := SaveStore.new(rules, dst.path_join("saves"))
	check_eq(UpdaterIO.sha256_file(store.slot_path(2)), UpdaterIO.sha256_file(src.path_join("saves/slot_1.rbsbsave")), "the same bytes")
	check(store.load_slot(2).ok, "the imported tower loads")
	check(store.load_slot(3).ok, "the beta's own tower is untouched")
