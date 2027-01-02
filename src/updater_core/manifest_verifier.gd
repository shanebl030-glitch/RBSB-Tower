## Verifies a signed update manifest (SAFE-UPDATES-DESIGN §5.2–5.4).
##
## Order:
## 1. Sizes are checked.
## 2. The signature is checked over the raw bytes against every key that is not revoked. Nothing
##    is parsed before a signature checks out.
## 3. The canonical form is required.
## 4. The schema is validated.
## 5. The key_id must name the key that verified, and that key must be valid for the sequence.
## 6. A rotation must start at the next sequence and carry the new key's own proof.
##
## Anti-replay is TrustState.accept_for_staging's job.
## Created By Shane BlackbuRn
class_name ManifestVerifier
extends RefCounted

const MAX_MANIFEST_BYTES := 65536


static func verify(manifest_bytes: PackedByteArray, signature: PackedByteArray, trust: TrustState) -> UpdaterResult:
	if manifest_bytes.size() > MAX_MANIFEST_BYTES:
		return UpdaterResult.failure("manifest_too_large", "The update description is larger than 64 KiB.")
	if signature.size() != RsaKey.SIGNATURE_BYTES:
		return UpdaterResult.failure("bad_signature_size", "The signature file is not one RSA-3072 signature (384 bytes).")
	var signer: RsaKey = null
	for k: RsaKey in trust.usable_keys():
		if k.verifies(manifest_bytes, signature):
			signer = k
			break
	if signer == null:
		return UpdaterResult.failure("bad_signature", "The update is not signed by a trusted key.")
	var parsed := CanonicalJson.parse_strict(manifest_bytes, MAX_MANIFEST_BYTES)
	if not parsed.ok:
		return parsed
	var valid := UpdateManifest.validate(parsed.value)
	if not valid.ok:
		return valid
	var m: Dictionary = valid.value
	if m.key_id != signer.key_id:
		return UpdaterResult.failure("key_id_mismatch", "The update names a different key than the one that signed it.")
	if not trust.key_valid_for(signer.key_id, m.sequence):
		return UpdaterResult.failure("key_not_valid", "The key that signed this update is not valid for its sequence (it was retired).")
	var msha := RsaKey.sha256_hex(manifest_bytes)
	if m.has("rotation"):
		# A rotation is checked, and later applied, only for a release not yet in the trust record.
		# The exact recorded release (same sequence, both digests and signer) carries the
		# byte-identical rotation that was already applied when it was first accepted. Its retry,
		# recovery or reactivation must not re-check against the post-rotation key states, and must
		# never apply the rotation again (James 8076232906 point 1). The signature above is still
		# verified every time, against non-revoked keys only.
		var rec := trust.record(m.sequence)
		var recorded: bool = not rec.is_empty() and rec.manifest_sha256 == msha and rec.archive_sha256 == m.archive.sha256 \
				and rec.key_id == signer.key_id and trust.key_known(m.rotation.new_key_id)
		if not recorded:
			var rot := _check_rotation(m, signer, trust)
			if not rot.ok:
				return rot
	return UpdaterResult.success(m, {"key_id": signer.key_id, "manifest_sha256": msha,
			"archive_sha256": m.archive.sha256, "sequence": m.sequence})


## PKG3 (§23.7f): verifies the signed description of a beta `.deb` (DebManifest, version 2) in
## the same order: sizes, then the signature against every key that is not revoked (nothing is
## parsed first), canonical form, schema, key_id names the signer, and the key is valid for the
## sequence (the beta number). Anti-replay is the package version order (DebFileCheck.newer).
static func verify_deb(manifest_bytes: PackedByteArray, signature: PackedByteArray, trust: TrustState) -> UpdaterResult:
	if manifest_bytes.size() > MAX_MANIFEST_BYTES:
		return UpdaterResult.failure("manifest_too_large", "The update description is larger than 64 KiB.")
	if signature.size() != RsaKey.SIGNATURE_BYTES:
		return UpdaterResult.failure("bad_signature_size", "The signature file is not one RSA-3072 signature (384 bytes).")
	var signer: RsaKey = null
	for k: RsaKey in trust.usable_keys():
		if k.verifies(manifest_bytes, signature):
			signer = k
			break
	if signer == null:
		return UpdaterResult.failure("bad_signature", "The update is not signed by a trusted key.")
	var parsed := CanonicalJson.parse_strict(manifest_bytes, MAX_MANIFEST_BYTES)
	if not parsed.ok:
		return parsed
	if typeof(parsed.value) == TYPE_DICTIONARY and (parsed.value as Dictionary).get("manifest_version") == UpdateManifest.VERSION:
		return UpdaterResult.failure("not_a_deb_update", "This is a description of an archive build, not of an installable package.")
	var valid := DebManifest.validate(parsed.value)
	if not valid.ok:
		return valid
	var m: Dictionary = valid.value
	if m.key_id != signer.key_id:
		return UpdaterResult.failure("key_id_mismatch", "The update names a different key than the one that signed it.")
	if not trust.key_valid_for(signer.key_id, m.sequence):
		return UpdaterResult.failure("key_not_valid", "The key that signed this update is not valid for its sequence (it was retired).")
	return UpdaterResult.success(m, {"key_id": signer.key_id, "manifest_sha256": RsaKey.sha256_hex(manifest_bytes),
			"deb_sha256": m.deb.sha256, "sequence": m.sequence})


static func _check_rotation(m: Dictionary, signer: RsaKey, trust: TrustState) -> UpdaterResult:
	var rot: Dictionary = m.rotation
	if trust.key_status(signer.key_id) != "active":
		return _bad("only the active key can rotate")
	if rot.valid_from_sequence != m.sequence + 1:
		return _bad("the new key must start at the next sequence (%d)" % (m.sequence + 1))
	var nk := RsaKey.from_der(Marshalls.base64_to_raw(rot.new_key))
	if not nk.ok:
		return _bad(nk.error)
	var new_key: RsaKey = nk.value
	if new_key.key_id != rot.new_key_id:
		return _bad("new_key_id is not the new key's fingerprint")
	if trust.key_known(new_key.key_id):
		return _bad("the new key is already known")
	var statement := CanonicalJson.encode({"new_key_id": new_key.key_id, "old_key_id": signer.key_id,
			"product": UpdateManifest.PRODUCT, "valid_from_sequence": rot.valid_from_sequence})
	if not new_key.verifies((statement.value as String).to_ascii_buffer(), Marshalls.base64_to_raw(rot.proof)):
		return _bad("the new key's proof does not verify")
	return UpdaterResult.success()


static func _bad(why: String) -> UpdaterResult:
	return UpdaterResult.failure("bad_rotation", "The key rotation is not valid: %s." % why)
