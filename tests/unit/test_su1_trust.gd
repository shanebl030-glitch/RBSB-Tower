## SU1 / T1 and T6: signatures, keys, rotation, revocation, trust reset and anti-replay
## (SAFE-UPDATES-DESIGN §5.2–5.6, §14.3 (b)). Test keys are generated per run, in memory only.
## Every refusal leaves the trust state byte-for-byte unchanged.
## Created By Shane BlackbuRn
extends TestCase

const F := preload("res://tests/su1_fixtures.gd")

var trust: TrustState


func before_each() -> void:
	var r := TrustState.bootstrap(F.pem(F.key(0)))
	trust = r.value if r.ok else null


func _signed(m: Dictionary, k: CryptoKey) -> Array:
	var bytes := F.canonical(m)
	return [bytes, F.sign_bytes(bytes, k)]


func _verify(m: Dictionary, k: CryptoKey) -> UpdaterResult:
	var s := _signed(m, k)
	return ManifestVerifier.verify(s[0], s[1], trust)


func _accept(m: Dictionary, k: CryptoKey) -> UpdaterResult:
	var v := _verify(m, k)
	if not v.ok:
		return v
	return trust.accept_for_staging(v)


func _digests(m: Dictionary) -> Array:
	return [m.sequence, F.sha256(F.canonical(m)), m.archive.sha256]


func _refused(r: UpdaterResult, code: String, before: PackedByteArray, why: String) -> void:
	check(not r.ok, "refused: %s" % why)
	check_eq(r.code, code, "%s (%s)" % [why, r.error])
	check(trust.to_bytes() == before, "%s: trust state unchanged" % why)


# --- T1: signature and trust --------------------------------------------------------------

func test_bootstrap_needs_an_rsa_3072_key() -> void:
	check(trust != null, "bootstrap with a 3072-bit key")
	check_eq(trust.highest_accepted_sequence, 0, "the floor starts at 0")
	check_eq(trust.key_status(F.key_id(F.key(0))), "active", "the key is active")
	var weak := TrustState.bootstrap(F.pem(F.weak_key()))
	check(not weak.ok and weak.code == "weak_key", "a 2048-bit key is refused: %s" % weak.error)
	check(not TrustState.bootstrap("not a key").ok, "garbage is refused")


func test_a_correctly_signed_manifest_verifies() -> void:
	var m := F.manifest(F.files(), F.key(0))
	var r := _verify(m, F.key(0))
	check(r.ok, "verifies: %s" % r.error)
	check_eq(r.info.get("key_id"), F.key_id(F.key(0)), "names the signing key")
	check_eq(r.info.get("manifest_sha256"), F.sha256(F.canonical(m)), "and the manifest digest")
	check_eq((r.value as Dictionary).get("sequence"), 5, "returns the parsed manifest")


func test_bit_flips_wrong_keys_and_sizes_are_refused() -> void:
	var m := F.manifest(F.files(), F.key(0))
	var s := _signed(m, F.key(0))
	var before := trust.to_bytes()
	var flipped: PackedByteArray = (s[0] as PackedByteArray).duplicate()
	flipped[40] ^= 0x01
	_refused(ManifestVerifier.verify(flipped, s[1], trust), "bad_signature", before, "a bit flip in the manifest")
	var sig: PackedByteArray = (s[1] as PackedByteArray).duplicate()
	sig[100] ^= 0x80
	_refused(ManifestVerifier.verify(s[0], sig, trust), "bad_signature", before, "a bit flip in the signature")
	_refused(ManifestVerifier.verify(s[0], (s[1] as PackedByteArray).slice(0, 383), trust), "bad_signature_size", before, "a short signature")
	_refused(_verify(m, F.key(2)), "bad_signature", before, "signed by an unknown key")
	var w := _signed(m, F.weak_key())
	_refused(ManifestVerifier.verify(w[0], w[1], trust), "bad_signature_size", before, "a 2048-bit signature")
	var big := PackedByteArray()
	big.resize(65537)
	big.fill(0x20)
	_refused(ManifestVerifier.verify(big, F.sign_bytes(big, F.key(0)), trust), "manifest_too_large", before, "a manifest over 64 KiB")


func test_nothing_is_parsed_before_the_signature_checks_out() -> void:
	var before := trust.to_bytes()
	var loose := ('{ "product" : "RBSB-Tower" }').to_utf8_buffer()
	_refused(ManifestVerifier.verify(loose, F.sign_bytes(loose, F.key(2)), trust), "bad_signature", before, "unsigned junk is a signature failure")
	_refused(ManifestVerifier.verify(loose, F.sign_bytes(loose, F.key(0)), trust), "not_canonical", before, "signed but not canonical")
	var m := F.manifest(F.files(), F.key(0))
	m["surprise"] = true
	_refused(_verify(m, F.key(0)), "bad_manifest", before, "signed but outside the schema")


func test_the_key_id_must_name_the_key_that_verified() -> void:
	var m := F.manifest(F.files(), F.key(2))
	_refused(_verify(m, F.key(0)), "key_id_mismatch", trust.to_bytes(), "key_id names another key")


func test_rotation_needs_both_the_current_key_and_proof_from_the_new_key() -> void:
	var before := trust.to_bytes()
	var m := F.manifest(F.files(), F.key(1), 5)
	m["rotation"] = F.rotation(F.key(0), F.key(1), 6, F.key(1))
	m.key_id = F.key_id(F.key(1))
	_refused(_verify(m, F.key(1)), "bad_signature", before, "a rotation signed by the new key only")
	m = F.manifest(F.files(), F.key(0), 5)
	m["rotation"] = F.rotation(F.key(0), F.key(1), 6, F.key(2))
	_refused(_verify(m, F.key(0)), "bad_rotation", before, "a rotation without the new key's proof")
	m["rotation"] = F.rotation(F.key(0), F.key(1), 7, F.key(1))
	_refused(_verify(m, F.key(0)), "bad_rotation", before, "a rotation not starting at the next sequence")
	m["rotation"] = F.rotation(F.key(0), F.weak_key(), 6, F.weak_key())
	_refused(_verify(m, F.key(0)), "bad_rotation", before, "a rotation to a 2048-bit key")
	m["rotation"] = F.rotation(F.key(0), F.key(0), 6, F.key(0))
	_refused(_verify(m, F.key(0)), "bad_rotation", before, "a rotation to a key already trusted")
	var wrong_id := F.rotation(F.key(0), F.key(1), 6, F.key(1))
	wrong_id.new_key_id = F.key_id(F.key(2))
	m["rotation"] = wrong_id
	_refused(_verify(m, F.key(0)), "bad_rotation", before, "a new_key_id that is not the new key's digest")
	m["rotation"] = F.rotation(F.key(0), F.key(1), 6, F.key(1))
	var r := _accept(m, F.key(0))
	check(r.ok, "signed by both: accepted (%s)" % r.error)
	check_eq(trust.key_status(F.key_id(F.key(0))), "retired", "the old key is retired")
	check_eq(trust.key_status(F.key_id(F.key(1))), "active", "the new key is active")


func test_after_rotation_the_old_key_cannot_sign_newer_releases() -> void:
	var m := F.manifest(F.files(), F.key(0), 5)
	m["rotation"] = F.rotation(F.key(0), F.key(1), 6, F.key(1))
	check(_accept(m, F.key(0)).ok, "rotation release accepted")
	var before := trust.to_bytes()
	_refused(_verify(F.manifest(F.files(), F.key(0), 6), F.key(0)), "key_not_valid", before, "sequence 6 signed by the retired key")
	_refused(_verify(F.manifest(F.files(), F.key(0), 9), F.key(0)), "key_not_valid", before, "sequence 9 signed by the retired key")
	check(_accept(F.manifest(F.files(), F.key(1), 6), F.key(1)).ok, "sequence 6 signed by the new key is accepted")


func test_a_revoked_key_is_refused_even_for_a_release_already_staged() -> void:
	var m := F.manifest(F.files(), F.key(0), 5)
	check(_accept(m, F.key(0)).ok, "staged")
	check(trust.revoke(F.key_id(F.key(0))).ok, "revoked")
	check_eq(trust.key_status(F.key_id(F.key(0))), "revoked", "status")
	var before := trust.to_bytes()
	var d := _digests(m)
	_refused(trust.activate(d[0], d[1], d[2]), "key_revoked", before, "activating a release signed by a revoked key")
	_refused(_verify(F.manifest(F.files(), F.key(0), 6), F.key(0)), "bad_signature", before, "new releases signed by the revoked key")


func test_trust_reset_needs_the_matching_fingerprint() -> void:
	check(_accept(F.manifest(F.files(), F.key(0), 5), F.key(0)).ok, "a release before the reset")
	var before := trust.to_bytes()
	_refused(trust.reset(F.pem(F.key(2)), F.key_id(F.key(1))), "fingerprint_mismatch", before, "a typed fingerprint for another key")
	_refused(trust.reset(F.pem(F.weak_key()), F.key_id(F.weak_key())), "weak_key", before, "a 2048-bit replacement")
	var r := trust.reset(F.pem(F.key(2)), F.key_id(F.key(2)).to_upper())
	check(r.ok, "the matching fingerprint (case ignored) resets trust: %s" % r.error)
	check_eq(trust.key_status(F.key_id(F.key(0))), "revoked", "the old key is revoked")
	check_eq(trust.key_status(F.key_id(F.key(2))), "active", "the new key is active")
	check_eq(trust.highest_accepted_sequence, 5, "the floor is kept")
	check(_accept(F.manifest(F.files(), F.key(2), 6), F.key(2)).ok, "the new key signs the next release")


func test_the_trust_file_round_trips_and_refuses_tampering() -> void:
	check(_accept(F.manifest(F.files(), F.key(0), 5), F.key(0)).ok, "a staged release")
	var bytes := trust.to_bytes()
	var back := TrustState.from_bytes(bytes)
	check(back.ok, "reads back: %s" % back.error)
	if back.ok:
		check((back.value as TrustState).to_bytes() == bytes, "byte for byte")
	var text := bytes.get_string_from_utf8()
	var lowered := text.replace("\"highest_accepted_sequence\":5", "\"highest_accepted_sequence\":3")
	check(lowered != text, "fixture: floor edited")
	var r := TrustState.from_bytes(lowered.to_utf8_buffer())
	check(not r.ok and r.code == "bad_trust", "a floor below a recorded release is refused: %s" % r.error)
	check(not TrustState.from_bytes((text + " ").to_utf8_buffer()).ok, "non-canonical trust file refused")
	check(not TrustState.from_bytes(text.replace("\"active\"", "\"trusted\"").to_utf8_buffer()).ok, "an unknown key status refused")


# --- T6: anti-replay ----------------------------------------------------------------------

func test_staging_raises_the_floor_and_lower_or_equal_sequences_are_replays() -> void:
	var m5 := F.manifest(F.files(), F.key(0), 5)
	var r := _accept(m5, F.key(0))
	check(r.ok, "sequence 5 accepted: %s" % r.error)
	check_eq(trust.highest_accepted_sequence, 5, "the floor rises at staging")
	check_eq(trust.record(5).get("state"), "staged", "recorded as staged")
	var again := _accept(m5, F.key(0))
	check(again.ok and again.info.get("already_staged", false), "the same release again is a harmless retry")
	var before := trust.to_bytes()
	var other5 := F.manifest(F.files(), F.key(0), 5)
	other5.notes = "a different build with the same sequence"
	_refused(_accept(other5, F.key(0)), "replay", before, "a different manifest at sequence 5")
	_refused(_accept(F.manifest(F.files(), F.key(0), 4), F.key(0)), "replay", before, "a lower sequence")


func test_activation_takes_exactly_the_staged_release() -> void:
	var m5 := F.manifest(F.files(), F.key(0), 5)
	check(_accept(m5, F.key(0)).ok, "staged")
	var d := _digests(m5)
	var before := trust.to_bytes()
	_refused(trust.activate(5, "0".repeat(64), d[2]), "not_staged", before, "another manifest digest")
	_refused(trust.activate(5, d[1], "0".repeat(64)), "not_staged", before, "another archive digest")
	_refused(trust.activate(6, d[1], d[2]), "not_staged", before, "another sequence")
	check(trust.activate(d[0], d[1], d[2]).ok, "the exact staged release activates")
	check_eq(trust.record(5).get("state"), "active", "active")
	_refused(trust.activate(d[0], d[1], d[2]), "not_staged", trust.to_bytes(), "activating twice")


func test_rollback_keeps_the_floor_and_a_different_newer_release_stays_refused() -> void:
	var m5 := F.manifest(F.files(), F.key(0), 5)
	var m6 := F.manifest(F.files(), F.key(0), 6)
	for m: Dictionary in [m5, m6]:
		check(_accept(m, F.key(0)).ok, "accepted %d" % m.sequence)
		var d := _digests(m)
		check(trust.activate(d[0], d[1], d[2]).ok, "activated %d" % m.sequence)
	check_eq(trust.record(5).get("state"), "installed", "5 is installed, not active")
	var d5 := _digests(m5)
	check(trust.switch_to(d5[0], d5[1], d5[2]).ok, "roll back to 5")
	check_eq(trust.record(5).get("state"), "active", "5 active")
	check_eq(trust.record(6).get("state"), "installed", "6 kept installed")
	check_eq(trust.highest_accepted_sequence, 6, "the floor did not drop")
	var before := trust.to_bytes()
	var other6 := F.manifest(F.files(), F.key(0), 6)
	other6.notes = "not the build that was verified"
	_refused(_accept(other6, F.key(0)), "replay", before, "a different sequence-6 release after rollback")
	_refused(_accept(m6, F.key(0)), "already_installed", before, "the same sequence-6 release: switch instead")
	var back := TrustState.from_bytes(trust.to_bytes())
	check(back.ok and (back.value as TrustState).highest_accepted_sequence == 6, "the floor survives a save and reload")


func test_a_removed_or_cancelled_release_comes_back_only_with_the_same_digests() -> void:
	var m5 := F.manifest(F.files(), F.key(0), 5)
	var m6 := F.manifest(F.files(), F.key(0), 6)
	for m: Dictionary in [m5, m6]:
		check(_accept(m, F.key(0)).ok, "accepted %d" % m.sequence)
		var d := _digests(m)
		check(trust.activate(d[0], d[1], d[2]).ok, "activated %d" % m.sequence)
	var d5 := _digests(m5)
	var before := trust.to_bytes()
	var d6 := _digests(m6)
	_refused(trust.mark_removed(d6[0], d6[1], d6[2]), "is_active", before, "removing the active release")
	check(trust.mark_removed(d5[0], d5[1], d5[2]).ok, "5 removed to save space")
	var r := _accept(m5, F.key(0))
	check(r.ok and r.info.get("reactivation", false), "exact reinstall of 5 is a reactivation: %s" % r.error)
	check_eq(trust.highest_accepted_sequence, 6, "the floor is unchanged")
	var m7 := F.manifest(F.files(), F.key(0), 7)
	check(_accept(m7, F.key(0)).ok, "7 staged")
	var d7 := _digests(m7)
	check(trust.cancel(d7[0], d7[1], d7[2]).ok, "7 cancelled before activation")
	before = trust.to_bytes()
	_refused(trust.activate(d7[0], d7[1], d7[2]), "not_staged", before, "a cancelled release cannot activate")
	var other7 := F.manifest(F.files(), F.key(0), 7)
	other7.notes = "different"
	_refused(_accept(other7, F.key(0)), "replay", before, "a different sequence-7 release after cancelling")
	check(_accept(m7, F.key(0)).ok, "the exact cancelled release can be staged again")
	check(trust.activate(d7[0], d7[1], d7[2]).ok, "and activated")
