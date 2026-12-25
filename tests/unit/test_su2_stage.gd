## SU2a: staging a verified release through the journal (James 8076232906 point 1 and 2).
## A kill or injected failure at every operation recovers to exactly "not staged" (old trust, no
## version folder) or "staged" (new trust record and a verified read-only version folder). A
## rotation is applied exactly once; retries, cancellation and restaging use the recorded digests;
## a revoked signer needs a fresh signature; the floor never drops after commit.
## Test keys are generated per run. Throwaway folders only.
## Created By Shane BlackbuRn
extends TestCase

const F := preload("res://tests/su1_fixtures.gd")

var ROOT := ProjectSettings.globalize_path(TestCase.scratch("su2_stage"))
var ARCH := ProjectSettings.globalize_path(TestCase.scratch("su2_stage_archives"))


func before_each() -> void:
	OS.execute("chmod", ["-R", "u+w", ARCH])
	TestCase.remove_tree(ARCH)
	DirAccess.make_dir_recursive_absolute(ARCH)
	_reset_root()


## A fresh sandbox root; the signed archives in ARCH are kept for the retry loops.
func _reset_root() -> void:
	OS.execute("chmod", ["-R", "u+w", ROOT])
	TestCase.remove_tree(ROOT)
	var t: TrustState = TrustState.bootstrap(F.pem(F.key(0))).value
	check(UpdateTransactions.create_root(ROOT, t.to_bytes()).ok, "sandbox root created")


func after_each() -> void:
	for d: String in [ROOT, ARCH]:
		OS.execute("chmod", ["-R", "u+w", d])
		TestCase.remove_tree(d)


## A signed release: [manifest bytes, signature, archive path, manifest dict].
func _release(seq: int, k: CryptoKey, rotation := {}, notes := "") -> Array:
	var fs := F.files()
	var archive := F.gz(F.ustar(F.good_entries(fs)))
	var path := ARCH.path_join("r%d-%d.tar.gz" % [seq, randi()])
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(archive)
	f.close()
	var m := F.manifest(fs, k, seq, archive)
	if not rotation.is_empty():
		m["rotation"] = rotation
	if notes != "":
		m.notes = notes
	var bytes := F.canonical(m)
	return [bytes, F.sign_bytes(bytes, k), path, m]


func _stage(io: UpdaterIO, r: Array) -> UpdaterResult:
	return UpdateTransactions.stage_release(io, ROOT, r[0], r[1], r[2])


func _trust() -> TrustState:
	var t := TrustState.from_bytes(FileAccess.get_file_as_bytes(ROOT.path_join(UpdateTransactions.TRUST)))
	return t.value if t.ok else null


func _version_dirs() -> PackedStringArray:
	return DirAccess.get_directories_at(ROOT.path_join("versions"))


func _staging_left() -> PackedStringArray:
	return DirAccess.get_directories_at(ROOT.path_join("state/staging"))


func _journal_left() -> PackedStringArray:
	return DirAccess.get_files_at(ROOT.path_join("state/journal"))


## Exactly one of the two consistent states.
func _consistent(seq: int, why: String) -> String:
	var t := _trust()
	if t == null:
		fail("%s: trust file unreadable" % why)
		return "broken"
	check_eq(_staging_left(), PackedStringArray(), "%s: no staging folder left" % why)
	check_eq(_journal_left(), PackedStringArray(), "%s: no journal left" % why)
	if t.record(seq).is_empty():
		check_eq(_version_dirs().size(), 0, "%s: not staged, so no version folder" % why)
		return "old"
	check_eq(t.record(seq).state, "staged", "%s: staged record" % why)
	check_eq(_version_dirs().size(), 1, "%s: staged, so exactly one version folder" % why)
	return "new"


func test_a_release_is_staged_verified_and_read_only() -> void:
	var r := _release(5, F.key(0))
	var res := _stage(UpdaterIO.new(), r)
	check(res.ok, "staged: %s" % res.error)
	check_eq(_consistent(5, "clean run"), "new", "staged")
	var folder := ROOT.path_join("versions").path_join(_version_dirs()[0])
	check_eq(FileAccess.get_unix_permissions(folder), 320, "the version folder is read-only (0500)")
	check(UstarReader.verify_staged(folder, r[3]).ok, "and verifies exactly against the manifest")
	check_eq(_trust().highest_accepted_sequence, 5, "floor 5")


func test_a_kill_at_every_operation_leaves_old_or_staged_and_a_retry_completes() -> void:
	var r := _release(5, F.key(0))
	var clean := UpdaterIO.new()
	_stage(clean, r)
	var total := clean.ops
	var seen := {}
	for k in range(1, total + 1):
		_reset_root()
		var io := UpdaterIO.new()
		io.kill_op = k
		_stage(io, r)
		var rec := UpdateTransactions.recover(UpdaterIO.new(), ROOT)
		check(rec.ok, "kill at op %d: recovery (%s)" % [k, rec.error])
		var state := _consistent(5, "kill at op %d" % k)
		seen[state] = true
		if state == "old":
			check_eq(_trust().highest_accepted_sequence, 0, "kill at op %d: the uncommitted floor was rolled back" % k)
		var again := _stage(UpdaterIO.new(), r)
		check(again.ok, "kill at op %d: the same signed release then stages (%s)" % [k, again.error])
		check_eq(_consistent(5, "retry after kill %d" % k), "new", "retry after kill %d" % k)
	check(seen.has("old") and seen.has("new"), "both outcomes occur across %d kill points" % total)


func test_an_injected_failure_at_every_operation_rolls_back_cleanly() -> void:
	var r := _release(5, F.key(0))
	var clean := UpdaterIO.new()
	_stage(clean, r)
	for k in range(1, clean.ops + 1):
		_reset_root()
		var io := UpdaterIO.new()
		io.fail_op = k
		var res := _stage(io, r)
		check(UpdateTransactions.recover(UpdaterIO.new(), ROOT).ok, "failure at op %d: recovery clean" % k)
		var state := _consistent(5, "failure at op %d" % k)
		if not res.ok:
			check(res.error != "", "failure at op %d: a plain reason" % k)
			check_eq(state, "old" if not res.info.get("committed", false) else "new", "failure at op %d: matches the commit point" % k)


func test_a_rotation_release_is_applied_once_through_crashes_retries_and_cancellation() -> void:
	var rot := F.rotation(F.key(0), F.key(1), 6, F.key(1))
	var r := _release(5, F.key(0), rot)
	var clean := UpdaterIO.new()
	_stage(clean, r)
	for k in range(1, clean.ops + 1, 3):
		_reset_root()
		var io := UpdaterIO.new()
		io.kill_op = k
		_stage(io, r)
		UpdateTransactions.recover(UpdaterIO.new(), ROOT)
		var state := _consistent(5, "rotation kill %d" % k)
		var t := _trust()
		if state == "old":
			check_eq(t.key_status(F.key_id(F.key(1))), "", "rotation kill %d: rolled back, so the new key is unknown" % k)
			check_eq(t.key_status(F.key_id(F.key(0))), "active", "rotation kill %d: and the old key still active" % k)
		check(_stage(UpdaterIO.new(), r).ok, "rotation kill %d: retry stages" % k)
		var after := _trust()
		check_eq(after.key_status(F.key_id(F.key(0))), "retired", "rotation kill %d: old key retired once" % k)
		check_eq(after.key_status(F.key_id(F.key(1))), "active", "rotation kill %d: new key active" % k)
		var rotations := after.history.filter(func(h: Dictionary) -> bool: return h.event == "rotation")
		check_eq(rotations.size(), 1, "rotation kill %d: exactly one rotation recorded" % k)
	var bytes_before := _trust().to_bytes()
	var again := _stage(UpdaterIO.new(), r)
	check(again.ok and again.info.get("already_staged", false), "a retry of the staged rotation release is a no-op: %s" % again.error)
	check(_trust().to_bytes() == bytes_before, "and never reapplies the rotation")
	var m: Dictionary = r[3]
	var msha := F.sha256(r[0])
	check(UpdateTransactions.cancel_release(UpdaterIO.new(), ROOT, 5, msha, m.archive.sha256).ok, "cancelled")
	check_eq(_version_dirs().size(), 0, "the cancelled version folder is removed")
	check_eq(_trust().record(5).state, "cancelled", "recorded as cancelled")
	check_eq(_trust().key_status(F.key_id(F.key(1))), "active", "the rotation stays (it took effect at staging, like the floor)")
	var restage := _stage(UpdaterIO.new(), r)
	check(restage.ok and restage.info.get("reactivation", false), "the exact cancelled release restages: %s" % restage.error)
	var rotations := _trust().history.filter(func(h: Dictionary) -> bool: return h.event == "rotation")
	check_eq(rotations.size(), 1, "still exactly one rotation")
	var before := _trust().to_bytes()
	var other := _release(5, F.key(0), F.rotation(F.key(0), F.key(1), 6, F.key(1)), "a different build")
	var o := _stage(UpdaterIO.new(), other)
	check(not o.ok and o.code == "bad_rotation", "a different sequence-5 rotation manifest is refused (its signer is retired now): %s" % o.code)
	var o2 := _stage(UpdaterIO.new(), _release(5, F.key(0), {}, "a different build"))
	check(not o2.ok and o2.code == "replay", "a different sequence-5 manifest without rotation is a replay: %s" % o2.code)
	var lower := _stage(UpdaterIO.new(), _release(4, F.key(0)))
	check(not lower.ok and lower.code == "replay", "a lower sequence from the old key (still valid below 6) is a replay: %s" % lower.code)
	var lower_new := _stage(UpdaterIO.new(), _release(4, F.key(1)))
	check(not lower_new.ok and lower_new.code == "key_not_valid", "a lower sequence from the new key is outside its validity: %s" % lower_new.code)
	check(_trust().to_bytes() == before, "refusals change nothing")
	check(_stage(UpdaterIO.new(), _release(6, F.key(1))).ok, "the new key signs sequence 6")


func test_in_band_rotation_may_only_retire_the_old_key() -> void:
	var r := _release(5, F.key(0), F.rotation(F.key(0), F.key(1), 6, F.key(1), "revoked"))
	var res := _stage(UpdaterIO.new(), r)
	check(not res.ok and res.code == "bad_manifest", "a rotation that revokes its own signer is refused: %s" % res.error)
	check_eq(_consistent(5, "revoking rotation"), "old", "nothing staged")


func test_a_revoked_signer_needs_a_fresh_signature_and_tampered_staged_files_fail_closed() -> void:
	var r := _release(5, F.key(0))
	check(_stage(UpdaterIO.new(), r).ok, "staged")
	var folder := ROOT.path_join("versions").path_join(_version_dirs()[0])
	var target := folder.path_join("CHANGELOG.md")
	var f := FileAccess.open(target, FileAccess.WRITE)
	check(f != null, "a read-only (0500) folder does NOT stop the owner rewriting a 0644 file in it")
	if f != null:
		f.store_string("tampered")
		f.close()
	var res := _stage(UpdaterIO.new(), r)
	check(not res.ok and res.code == "staged_files_changed", "retrying finds the change and fails closed: %s" % res.error)
	check(not UstarReader.verify_staged(folder, r[3]).ok, "verify_staged reports it")
	var trust_path := ROOT.path_join(UpdateTransactions.TRUST)
	var t := _trust()
	check(t.reset(F.pem(F.key(2)), F.key_id(F.key(2))).ok, "trust reset (the old key is revoked)")
	var w := FileAccess.open(trust_path, FileAccess.WRITE)
	w.store_buffer(t.to_bytes())
	w.close()
	var again := _stage(UpdaterIO.new(), r)
	check(not again.ok and again.code == "bad_signature", "a release signed by the revoked key needs a fresh signature: %s" % again.code)


func test_staging_hardening_failures_are_refused_and_cleaned_up() -> void:
	var r := _release(5, F.key(0))
	for op: String in ["chmod", "sync", "write"]:
		_reset_root()
		var io := UpdaterIO.new()
		io.fail_op_name = op
		var res := _stage(io, r)
		check(not res.ok, "an injected %s failure is refused (%s)" % [op, res.error])
		UpdateTransactions.recover(UpdaterIO.new(), ROOT)
		check_eq(_consistent(5, "%s failure" % op), "old", "%s failure: nothing staged" % op)


# --- SU2a hardening (James 8077064547 point 1) ------------------------------------------------

func _cancel(io: UpdaterIO, r: Array) -> UpdaterResult:
	return UpdateTransactions.cancel_release(io, ROOT, 5, F.sha256(r[0]), (r[3] as Dictionary).archive.sha256)


## After recovery: "staged" (sealed, verified folder) or "cancelled" (no folder anywhere).
func _cancel_state(r: Array, why: String) -> String:
	var t := _trust()
	check_eq(_staging_left(), PackedStringArray(), "%s: no orphan folder in staging" % why)
	check_eq(_journal_left(), PackedStringArray(), "%s: no journal left" % why)
	var st: String = t.record(5).state
	if st == "staged":
		check_eq(_version_dirs().size(), 1, "%s: staged keeps its folder" % why)
		var folder := ROOT.path_join("versions").path_join(_version_dirs()[0]) if _version_dirs().size() == 1 else ""
		check(UstarReader.verify_staged(folder, r[3]).ok, "%s: and it verifies sealed (0500) after rollback" % why)
		return "staged"
	check_eq(st, "cancelled", "%s: otherwise cancelled" % why)
	check_eq(_version_dirs().size(), 0, "%s: cancelled leaves no version folder" % why)
	return "cancelled"


func test_a_kill_or_failure_at_every_cancel_operation_recovers_and_the_exact_release_restages() -> void:
	var r := _release(5, F.key(0))
	check(_stage(UpdaterIO.new(), r).ok, "staged")
	var clean := UpdaterIO.new()
	check(_cancel(clean, r).ok, "a clean cancel works")
	var seen := {}
	for mode: String in ["kill", "fail"]:
		for k in range(1, clean.ops + 1):
			_reset_root()
			check(_stage(UpdaterIO.new(), r).ok, "%s %d: staged" % [mode, k])
			var io := UpdaterIO.new()
			if mode == "kill":
				io.kill_op = k
			else:
				io.fail_op = k
			_cancel(io, r)
			var why := "cancel %s at op %d" % [mode, k]
			check(UpdateTransactions.recover(UpdaterIO.new(), ROOT).ok, "%s: recovery" % why)
			check(UpdateTransactions.recover(UpdaterIO.new(), ROOT).ok, "%s: a second recovery is a no-op" % why)
			var state := _cancel_state(r, why)
			seen[state] = true
			var again := _stage(UpdaterIO.new(), r)
			check(again.ok, "%s: the exact release then stages again (%s)" % [why, again.error])
			check_eq(_cancel_state(r, why + " then restage"), "staged", "%s: restaged" % why)
	check(seen.has("staged") and seen.has("cancelled"), "both outcomes occur across %d cancel operations" % clean.ops)


func test_verify_staged_distinguishes_sealed_from_transitional_and_checks_owners() -> void:
	var r := _release(5, F.key(0))
	check(_stage(UpdaterIO.new(), r).ok, "staged")
	var m: Dictionary = r[3]
	var folder := ROOT.path_join("versions").path_join(_version_dirs()[0])
	check(UstarReader.verify_staged(folder, m).ok, "sealed 0500 folder verifies")
	FileAccess.set_unix_permissions(folder, 448)
	check(not UstarReader.verify_staged(folder, m).ok, "a 0700 folder is not accepted as sealed")
	check(UstarReader.verify_staged(folder, m, false).ok, "but is accepted as transitional (mid-move)")
	FileAccess.set_unix_permissions(folder, 493)
	check(not UstarReader.verify_staged(folder, m, false).ok, "0755 is neither")
	FileAccess.set_unix_permissions(folder, 320)
	var stranger := UpdaterIO.new()
	stranger._uid = 4242
	check(not UstarReader.verify_staged(folder, m, true, stranger).ok, "a folder and files owned by another user are refused")
	var f := folder.path_join("CHANGELOG.md")
	FileAccess.set_unix_permissions(folder, 448)
	FileAccess.set_unix_permissions(f, 384)
	FileAccess.set_unix_permissions(folder, 320)
	check(not UstarReader.verify_staged(folder, m).ok, "a changed file mode is refused")
	FileAccess.set_unix_permissions(folder, 448)
	FileAccess.set_unix_permissions(f, 420)
	var w := FileAccess.open(f, FileAccess.READ_WRITE)
	w.store_8(0x5a)
	w.close()
	FileAccess.set_unix_permissions(folder, 320)
	check(not UstarReader.verify_staged(folder, m).ok, "a changed file is refused")
	check(not UstarReader.verify_staged(folder + "-missing", m).ok, "a missing folder is refused")
	check(not UstarReader.verify_staged(folder, m, false).ok, "a changed file is refused when transitional too")

