## PKG3c (SAFE-UPDATES-DESIGN §23.7f): Install from file, as the game runs it, before and after
## the root helper. TEST keys only. External commands (pkexec, dpkg-query) go through an injected
## runner, so no test needs root or a desktop; the reader check runs real fake-reader commands.
## Order that must hold: trust present -> description and file verified -> no unsaved changes ->
## verified snapshot -> the new build reads every slot -> hand-off -> the package system confirms.
## Anything that stops a step must stop every later one, with a plain reason.
## Created By Shane BlackbuRn
extends TestCase

const F := preload("res://tests/su1_fixtures.gd")

var _tmp := ""
var _calls: Array = [] # [cmd, args] as the runner saw them
var _replies: Dictionary = {} # cmd -> {"code": int, "output": String}


func before_each() -> void:
	_tmp = OS.get_user_data_dir().path_join("pkg3c_test_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(_tmp)
	_calls.clear()
	_replies = {"pkexec": {"code": 0, "output": "Installing"},
		"dpkg-query": {"code": 0, "output": "install ok installed|0.2.0~beta2"}}


func after_each() -> void:
	OS.execute("chmod", ["-R", "u+w", "--", _tmp])
	OS.execute("rm", ["-rf", "--", _tmp])


func _runner(cmd: String, args: PackedStringArray) -> Dictionary:
	_calls.append([cmd, args])
	return _replies.get(cmd, {"code": 127, "output": "no such command"})


func _updater() -> DebUpdate:
	return DebUpdate.new(UpdaterIO.new(), _runner)


func _pkexec_calls() -> int:
	return _calls.filter(func(c: Array) -> bool: return c[0] == "pkexec").size()


## A real .deb holding `opt/rbsb-tower-beta/RBSB-Tower.x86_64` (a shell script standing in for the
## new build's reader) unless `with_reader` is false.
func _deb(version := "0.2.0~beta2", with_reader := true, reader_body := "echo 'RBSB-CHECK-SAVE ok format=15 day=1 time=08:00'") -> String:
	var root := _tmp.path_join("build_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(root.path_join("DEBIAN"))
	DirAccess.make_dir_recursive_absolute(root.path_join("opt/rbsb-tower-beta"))
	var c := FileAccess.open(root.path_join("DEBIAN/control"), FileAccess.WRITE)
	c.store_string("Package: rbsb-tower-beta\nVersion: %s\nArchitecture: amd64\nMaintainer: Test <test@example.invalid>\nDescription: PKG3c test package\n" % version)
	c.close()
	if with_reader:
		var exe := root.path_join("opt/rbsb-tower-beta/RBSB-Tower.x86_64")
		var f := FileAccess.open(exe, FileAccess.WRITE)
		f.store_string("#!/bin/sh\n%s\n" % reader_body)
		f.close()
		OS.execute("chmod", ["0755", exe])
	var out := _tmp.path_join("rbsb-tower-beta_%s_amd64.deb" % version)
	var log: Array = []
	check_eq(OS.execute("dpkg-deb", ["--root-owner-group", "--build", root, out], log, true), 0, "test package built: %s" % [log])
	OS.execute("rm", ["-rf", "--", root])
	return out


## Writes `<deb>.manifest.json` and `.sig` next to the package, signed by test key `k`.
func _describe(deb: String, n := 2, k := 0) -> Dictionary:
	var version := "0.2.0~beta%d" % n
	var bytes := FileAccess.get_file_as_bytes(deb)
	var m := {"manifest_version": 2, "kind": "deb", "product": "RBSB-Tower", "channel": "beta",
		"platform": "linux-x86_64", "package": "rbsb-tower-beta", "architecture": "amd64",
		"version": version, "sequence": n, "build_commit": "0123456789abcdef0123456789abcdef01234567",
		"key_id": F.key_id(F.key(k)), "notes": "Test beta %d." % n,
		"deb": {"name": deb.get_file(), "size": bytes.size(), "sha256": F.sha256(bytes)}}
	var canonical := F.canonical(m)
	var w := FileAccess.open(deb + ".manifest.json", FileAccess.WRITE)
	w.store_buffer(canonical)
	w.close()
	w = FileAccess.open(deb + ".manifest.json.sig", FileAccess.WRITE)
	w.store_buffer(F.sign_bytes(canonical, F.key(k)))
	w.close()
	return m


func _trust() -> TrustState:
	return TrustState.bootstrap(F.pem(F.key(0))).value


## The installed package's folder, with its trust file (or none).
func _install_dir(with_trust := true) -> String:
	var d := _tmp.path_join("opt")
	DirAccess.make_dir_recursive_absolute(d.path_join("trust"))
	if with_trust:
		var w := FileAccess.open(d.path_join(DebUpdate.TRUST_FILE), FileAccess.WRITE)
		w.store_buffer(_trust().to_bytes())
		w.close()
	return d


## A beta data folder with the given slot files (slot -> content).
func _data(slots: Dictionary) -> String:
	var d := _tmp.path_join("data")
	DirAccess.make_dir_recursive_absolute(d.path_join("saves"))
	for s: int in slots:
		var w := FileAccess.open(d.path_join("saves/slot_%d.rbsbsave" % s), FileAccess.WRITE)
		w.store_string(slots[s])
		w.close()
	return d


# --- trust: is Install from file set up in this build? -----------------------------------------

func test_without_a_trust_file_install_from_file_is_not_set_up() -> void:
	var r := DebUpdate.load_trust(_install_dir(false))
	check(not r.ok and r.code == "not_set_up", "no trust file: not set up (%s)" % r.code)
	check(r.error.contains("no release key"), "the reason says why: %s" % r.error)


func test_the_packaged_trust_file_loads_and_a_damaged_one_is_refused() -> void:
	var d := _install_dir()
	var r := DebUpdate.load_trust(d)
	check(r.ok, "the trust file loads: %s" % r.error)
	if r.ok:
		check_eq((r.value as TrustState).usable_keys()[0].key_id, F.key_id(F.key(0)), "with the packaged key")
	var w := FileAccess.open(d.path_join(DebUpdate.TRUST_FILE), FileAccess.WRITE)
	w.store_string("{\"keys\":[]}")
	w.close()
	var bad := DebUpdate.load_trust(d)
	check(not bad.ok and bad.code == "bad_trust", "a damaged trust file is refused (%s)" % bad.code)


# --- the chosen file and its description --------------------------------------------------------

func test_a_signed_newer_package_with_its_description_is_ready() -> void:
	var deb := _deb()
	_describe(deb)
	var r := _updater().check(deb, _trust(), "0.2.0~beta1")
	check(r.ok, "ready: %s" % r.error)
	if r.ok:
		check_eq(r.value.manifest.version, "0.2.0~beta2", "the signed version")
		check_eq(r.value.manifest_path, deb + ".manifest.json", "the description beside the package")
		check_eq(r.value.signature_path, deb + ".manifest.json.sig", "the signature beside it")
	check_eq(_calls.size(), 0, "checking runs nothing through the runner")


func test_a_package_without_its_description_or_signature_is_refused() -> void:
	var deb := _deb()
	var r := _updater().check(deb, _trust(), "0.2.0~beta1")
	check(not r.ok and r.code == "no_description", "no description: %s" % r.code)
	_describe(deb)
	DirAccess.remove_absolute(deb + ".manifest.json.sig")
	var s := _updater().check(deb, _trust(), "0.2.0~beta1")
	check(not s.ok and s.code == "no_signature", "no signature: %s" % s.code)


func test_untrusted_tampered_and_older_packages_are_refused() -> void:
	var deb := _deb()
	_describe(deb, 2, 1)
	var u := _updater().check(deb, _trust(), "0.2.0~beta1")
	check(not u.ok and u.code == "bad_signature", "signed by an untrusted key: %s" % u.code)
	_describe(deb)
	var f := FileAccess.open(deb, FileAccess.READ_WRITE)
	f.seek(f.get_length() - 1)
	f.store_8(0)
	f.close()
	var t := _updater().check(deb, _trust(), "0.2.0~beta1")
	check(not t.ok and t.code == "hash_mismatch", "changed after signing: %s" % t.code)
	var deb3 := _deb("0.2.0~beta3")
	_describe(deb3, 3)
	var o := _updater().check(deb3, _trust(), "0.2.0~beta3")
	check(not o.ok and o.code == "not_newer", "the installed version again: %s" % o.code)


func test_an_oversized_description_is_refused_before_it_is_read_whole() -> void:
	var deb := _deb()
	_describe(deb)
	var w := FileAccess.open(deb + ".manifest.json", FileAccess.WRITE)
	w.store_buffer(_zeros(ManifestVerifier.MAX_MANIFEST_BYTES + 1))
	w.close()
	var r := _updater().check(deb, _trust(), "0.2.0~beta1")
	check(not r.ok and r.code == "manifest_too_large", "too large: %s" % r.code)


func _zeros(n: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(n)
	return b


# --- the whole install, in order -------------------------------------------------------------

func test_unsaved_changes_stop_the_install_before_anything_is_done() -> void:
	var deb := _deb()
	_describe(deb)
	var up := _updater()
	var plan := up.check(deb, _trust(), "0.2.0~beta1")
	var data := _data({1: "x"})
	var r := up.install(plan.value, true, data)
	check(not r.ok and r.code == "save_first", "save first: %s" % r.code)
	check(r.error.contains("Save"), "the reason asks to save: %s" % r.error)
	check(not DirAccess.dir_exists_absolute(data.path_join("backups")), "no snapshot was taken")
	check_eq(_pkexec_calls(), 0, "nothing was handed to the package system")


func test_a_slot_the_new_build_cannot_read_stops_the_install_after_the_snapshot() -> void:
	var deb := _deb("0.2.0~beta2", true,
			"f=\"${3#--check-save=}\"; case \"$f\" in *slot_2*) echo 'RBSB-CHECK-SAVE refused damaged header';; *) echo 'RBSB-CHECK-SAVE ok format=15 day=1 time=08:00';; esac")
	_describe(deb)
	var up := _updater()
	var plan := up.check(deb, _trust(), "0.2.0~beta1")
	var data := _data({1: "tower one", 2: "tower two"})
	var before := UpdaterIO.sha256_file(data.path_join("saves/slot_2.rbsbsave"))
	var r := up.install(plan.value, false, data)
	check(not r.ok and r.code == "save_unreadable", "an unreadable slot stops it: %s (%s)" % [r.code, r.error])
	check(r.error.contains("slot 2"), "the reason names the slot: %s" % r.error)
	check_eq(_pkexec_calls(), 0, "nothing was handed to the package system")
	check_eq(UpdaterIO.sha256_file(data.path_join("saves/slot_2.rbsbsave")), before, "the save is unchanged")
	check(r.info.get("snapshot", "") != "" and SaveSnapshot.verify(r.info.snapshot).ok, "a verified snapshot was taken first")


func test_a_package_without_a_reader_stops_the_install() -> void:
	var deb := _deb("0.2.0~beta2", false)
	_describe(deb)
	var up := _updater()
	var r := up.install(up.check(deb, _trust(), "0.2.0~beta1").value, false, _data({1: "x"}))
	check(not r.ok and r.code == "no_reader", "no reader in the package: %s" % r.code)
	check_eq(_pkexec_calls(), 0, "nothing was handed over")


func test_the_reader_runs_from_a_private_unpacked_copy_that_is_removed_afterwards() -> void:
	var deb := _deb("0.2.0~beta2", true, "echo \"RBSB-CHECK-SAVE ok format=15 day=1 time=08:00\"; echo \"$0\" > /dev/null")
	_describe(deb)
	var up := _updater()
	var data := _data({1: "x"})
	var r := up.install(up.check(deb, _trust(), "0.2.0~beta1").value, false, data)
	check(r.ok, "installs: %s" % r.error)
	var left := DirAccess.get_directories_at(data.path_join("backups")) if DirAccess.dir_exists_absolute(data.path_join("backups")) else PackedStringArray()
	for d: String in left:
		check(not d.begins_with("unpack-"), "no unpacked build left in the backups folder: %s" % d)
	check(not DirAccess.dir_exists_absolute(data.path_join("update-check")), "the unpacked build was removed")


func test_a_good_install_hands_exactly_the_three_files_to_the_helper_and_confirms() -> void:
	var deb := _deb()
	_describe(deb)
	var up := _updater()
	var plan := up.check(deb, _trust(), "0.2.0~beta1")
	var r := up.install(plan.value, false, _data({1: "tower"}))
	check(r.ok, "installed: %s" % r.error)
	check_eq(_pkexec_calls(), 1, "one hand-off")
	var hand: Array = _calls.filter(func(c: Array) -> bool: return c[0] == "pkexec")[0]
	check_eq(Array(hand[1]), [DebUpdate.HELPER, deb, deb + ".manifest.json", deb + ".manifest.json.sig"],
			"pkexec runs only the helper, with the package, description and signature")
	check(_calls.any(func(c: Array) -> bool: return c[0] == "dpkg-query"), "the package system is asked afterwards")
	check_eq(r.value.get("version"), "0.2.0~beta2", "the installed version")
	check(SaveSnapshot.verify(r.value.get("snapshot", "")).ok, "the snapshot is kept and verifies")


func test_an_empty_data_folder_needs_no_reader_verdicts() -> void:
	var deb := _deb("0.2.0~beta2", true, "exit 9")
	_describe(deb)
	var up := _updater()
	var r := up.install(up.check(deb, _trust(), "0.2.0~beta1").value, false, _data({}))
	check(r.ok, "no saves: nothing for the reader to refuse: %s" % r.error)


func test_each_hand_off_outcome_has_its_own_plain_reason() -> void:
	var cases: Array = [[126, "cancelled"], [127, "cancelled"], [3, "helper_refused"], [4, "apt_failed"], [1, "install_failed"]]
	for c: Array in cases:
		_calls.clear()
		_replies["pkexec"] = {"code": c[0], "output": "Refused: example reason."}
		var deb := _deb()
		_describe(deb)
		var up := _updater()
		var r := up.install(up.check(deb, _trust(), "0.2.0~beta1").value, false, _data({}))
		check(not r.ok and r.code == c[1], "pkexec exit %d -> %s (got %s)" % [c[0], c[1], r.code])
		if c[1] != "install_failed": # an unknown failure cannot promise that
			check(r.error.contains("unchanged"), "exit %d says the installed game is unchanged: %s" % [c[0], r.error])
		check(r.error != "", "exit %d has a plain reason" % c[0])
		if c[1] == "helper_refused":
			check(r.error.contains("example reason"), "the helper's own reason is shown: %s" % r.error)
		OS.execute("rm", ["-rf", "--", _tmp.path_join("data")])


func test_an_install_the_package_system_does_not_confirm_is_reported() -> void:
	_replies["dpkg-query"] = {"code": 0, "output": "install ok installed|0.2.0~beta1"}
	var deb := _deb()
	_describe(deb)
	var up := _updater()
	var r := up.install(up.check(deb, _trust(), "0.2.0~beta1").value, false, _data({}))
	check(not r.ok and r.code == "not_confirmed", "not confirmed: %s" % r.code)
	check(r.error.contains("0.2.0~beta1"), "says what is installed: %s" % r.error)


func test_the_file_is_checked_again_just_before_the_hand_off() -> void:
	var deb := _deb()
	_describe(deb)
	var up := _updater()
	var plan := up.check(deb, _trust(), "0.2.0~beta1")
	var f := FileAccess.open(deb, FileAccess.READ_WRITE)
	f.seek(100)
	f.store_8(0x55)
	f.close()
	var r := up.install(plan.value, false, _data({}))
	check(not r.ok and r.code == "hash_mismatch", "a file changed after it was checked is refused: %s" % r.code)
	check_eq(_pkexec_calls(), 0, "nothing was handed over")
