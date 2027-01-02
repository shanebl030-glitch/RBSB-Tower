## The updater's trust state (SAFE-UPDATES-DESIGN §5.3, §5.4, §5.6, §14.3 (b)).
##
## It holds the trusted keys, the anti-replay floor (highest_accepted_sequence), one record per
## release ever verified, and the history of trust changes.
##
## Every operation checks everything first and changes nothing unless it succeeds. to_bytes() is
## canonical JSON. Writing the file crash-safely is the journal's job (SU2); this class is the
## model and its rules.
##
## Release records:
## - `staged`: accepted, waiting to be activated;
## - `active`: the version that runs;
## - `installed`: verified and on disk, can be switched to;
## - `removed`: its folder was deleted, exact reinstall only;
## - `cancelled`: staged, then abandoned, exact restaging only.
## Created By Shane BlackbuRn
class_name TrustState
extends RefCounted

const FILE_VERSION := 1
const MAX_FILE_BYTES := 1024 * 1024
const MAX_RECORDS := 4096
const KEY_STATUSES: Array[String] = ["active", "retired", "revoked"]
const RELEASE_STATES: Array[String] = ["staged", "active", "installed", "removed", "cancelled"]
const EVENTS: Array[String] = ["bootstrap", "rotation", "revoke", "reset"]

var highest_accepted_sequence := 0
## {key, key_id, role, status, valid_from, valid_before (0 = no end)}
var keys: Array[Dictionary] = []
## {archive_sha256, key_id, manifest_sha256, sequence, state, version}
var releases: Array[Dictionary] = []
## {event, key_id, sequence}
var history: Array[Dictionary] = []


static func bootstrap(public_pem: String) -> UpdaterResult:
	var k := RsaKey.from_pem(public_pem)
	if not k.ok:
		return k
	var t := TrustState.new()
	var rk: RsaKey = k.value
	t.keys.append(_key_entry(rk, 1))
	t.history.append({"event": "bootstrap", "key_id": rk.key_id, "sequence": 0})
	return UpdaterResult.success(t)


static func from_bytes(bytes: PackedByteArray) -> UpdaterResult:
	var parsed := CanonicalJson.parse_strict(bytes, MAX_FILE_BYTES)
	if not parsed.ok:
		return _bad("it is not canonical JSON (%s)" % parsed.error)
	var d: Variant = parsed.value
	if typeof(d) != TYPE_DICTIONARY:
		return _bad("it is not an object")
	var expected := ["highest_accepted_sequence", "history", "keys", "releases", "trust_version"]
	if (d as Dictionary).size() != expected.size():
		return _bad("it has unknown or missing fields")
	for k: String in expected:
		if not d.has(k):
			return _bad("'%s' is missing" % k)
	if d.trust_version != FILE_VERSION:
		return _bad("unknown trust_version")
	var t := TrustState.new()
	if not _int(d.highest_accepted_sequence, 0):
		return _bad("the floor is invalid")
	t.highest_accepted_sequence = d.highest_accepted_sequence
	if typeof(d["keys"]) != TYPE_ARRAY or (d["keys"] as Array).is_empty() or (d["keys"] as Array).size() > 64:
		return _bad("keys must list 1 to 64 keys")
	var active := 0
	for e: Variant in d["keys"]:
		if not _shape(e, ["key", "key_id", "role", "status", "valid_before", "valid_from"]):
			return _bad("a key entry is malformed")
		var rk := RsaKey.from_der(Marshalls.base64_to_raw(e.key)) if typeof(e.key) == TYPE_STRING else UpdaterResult.failure("bad_key", "")
		if not rk.ok or (rk.value as RsaKey).key_id != e.key_id or Marshalls.raw_to_base64((rk.value as RsaKey).der) != e.key:
			return _bad("a key does not match its fingerprint")
		if e.role != "release" or not (e.status in KEY_STATUSES) or not _int(e.valid_from, 1) or not _int(e.valid_before, 0):
			return _bad("a key has an invalid role, status or validity")
		if t._key(e.key_id) != {}:
			return _bad("a key is listed twice")
		active += 1 if e.status == "active" else 0
		t.keys.append(e)
	if active > 1:
		return _bad("more than one key is active")
	if typeof(d.releases) != TYPE_ARRAY or (d.releases as Array).size() > MAX_RECORDS:
		return _bad("releases is invalid")
	var running := 0
	for e: Variant in d.releases:
		if not _shape(e, ["archive_sha256", "key_id", "manifest_sha256", "sequence", "state", "version"]):
			return _bad("a release record is malformed")
		if not _int(e.sequence, 1) or e.sequence > t.highest_accepted_sequence:
			return _bad("a release is above the replay floor")
		if t.record(e.sequence) != {} or not (e.state in RELEASE_STATES) or t._key(e.key_id) == {}:
			return _bad("a release record is repeated, has an unknown state or an unknown key")
		if not _hex64(e.archive_sha256) or not _hex64(e.manifest_sha256) or typeof(e.version) != TYPE_STRING:
			return _bad("a release record has invalid digests")
		running += 1 if e.state == "active" else 0
		t.releases.append(e)
	if running > 1:
		return _bad("more than one release is active")
	if typeof(d.history) != TYPE_ARRAY or (d.history as Array).size() > MAX_RECORDS:
		return _bad("history is invalid")
	for e: Variant in d.history:
		if not _shape(e, ["event", "key_id", "sequence"]) or not (e.event in EVENTS) or not _hex64(e.key_id) or not _int(e.sequence, 0):
			return _bad("a history entry is malformed")
		t.history.append(e)
	if t.to_bytes() != bytes:
		return _bad("it does not re-encode to the same bytes")
	return UpdaterResult.success(t)


func to_bytes() -> PackedByteArray:
	var r := CanonicalJson.encode({"highest_accepted_sequence": highest_accepted_sequence, "history": history,
			"keys": keys, "releases": releases, "trust_version": FILE_VERSION})
	return (r.value as String).to_ascii_buffer() if r.ok else PackedByteArray()


func key_status(key_id: String) -> String:
	return _key(key_id).get("status", "")


func record(sequence: int) -> Dictionary:
	for r: Dictionary in releases:
		if r.sequence == sequence:
			return r
	return {}


## The keys a signature may be checked against (everything not revoked).
func usable_keys() -> Array[RsaKey]:
	var out: Array[RsaKey] = []
	for e: Dictionary in keys:
		if e.status != "revoked":
			var r := RsaKey.from_der(Marshalls.base64_to_raw(e.key))
			if r.ok:
				out.append(r.value)
	return out


## Whether `key_id` may sign a release with this sequence (§5.3: a key is valid from its
## valid_from; a retired key only below its valid_before; a revoked key never).
func key_valid_for(key_id: String, sequence: int) -> bool:
	var e := _key(key_id)
	if e.is_empty() or e.status == "revoked" or sequence < e.valid_from:
		return false
	return e.status == "active" or sequence < e.valid_before


func key_known(key_id: String) -> bool:
	return not _key(key_id).is_empty()


## Accepts a verified manifest (ManifestVerifier.verify's result) for staging. A new release must
## have a sequence above the floor; the floor rises now. A lower or equal sequence is accepted only
## as the exact release recorded before (same sequence and both digests) when it was removed or
## cancelled (reactivation), or as a harmless retry of the one already staged.
func accept_for_staging(verified: UpdaterResult) -> UpdaterResult:
	if verified == null or not verified.ok or typeof(verified.value) != TYPE_DICTIONARY:
		return UpdaterResult.failure("not_verified", "Only a verified update can be accepted.")
	var m: Dictionary = verified.value
	var seq: int = m.sequence
	var msha: String = verified.info.get("manifest_sha256", "")
	var asha: String = m.archive.sha256
	var signer: String = verified.info.get("key_id", "")
	if key_status(signer) == "" or key_status(signer) == "revoked":
		return UpdaterResult.failure("key_revoked", "The key that signed this update is no longer trusted.")
	if seq > highest_accepted_sequence:
		if m.has("rotation") and key_known(m.rotation.new_key_id):
			return UpdaterResult.failure("bad_rotation", "The rotation names a key that is already known.")
		releases.append({"archive_sha256": asha, "key_id": signer, "manifest_sha256": msha, "sequence": seq,
				"state": "staged", "version": m.version})
		highest_accepted_sequence = seq
		if m.has("rotation"):
			_apply_rotation(m.rotation, signer)
		return UpdaterResult.success(null, {"reactivation": false})
	var rec := record(seq)
	if rec.is_empty() or rec.manifest_sha256 != msha or rec.archive_sha256 != asha:
		return UpdaterResult.failure("replay",
				"Refused: this update (sequence %d) is not newer than the last accepted one (%d) and is not a release verified before." % [seq, highest_accepted_sequence])
	match rec.state:
		"staged":
			return UpdaterResult.success(null, {"already_staged": true})
		"removed", "cancelled":
			rec.state = "staged"
			return UpdaterResult.success(null, {"reactivation": true})
	return UpdaterResult.failure("already_installed", "Version %s is already installed; switch to it instead." % rec.version)


## Activation takes exactly the staged record: same sequence, same manifest and archive digests,
## signed by a key that is not revoked.
func activate(sequence: int, manifest_sha256: String, archive_sha256: String) -> UpdaterResult:
	var rec := _matching(sequence, manifest_sha256, archive_sha256)
	if rec.is_empty() or rec.state != "staged":
		return UpdaterResult.failure("not_staged", "That exact update is not staged, so it cannot be activated.")
	if key_status(rec.key_id) == "revoked":
		return UpdaterResult.failure("key_revoked", "The key that signed this update has been revoked; it cannot be activated.")
	_demote_active()
	rec.state = "active"
	return UpdaterResult.success()


## Switching between installed, verified versions (rollback or forward). Not an update: the floor
## is unchanged, and it does not depend on the signing key (files are re-verified by hash).
func switch_to(sequence: int, manifest_sha256: String, archive_sha256: String) -> UpdaterResult:
	var rec := _matching(sequence, manifest_sha256, archive_sha256)
	if rec.is_empty() or rec.state != "installed":
		return UpdaterResult.failure("not_installed", "That exact version is not installed.")
	_demote_active()
	rec.state = "active"
	return UpdaterResult.success()


func cancel(sequence: int, manifest_sha256: String, archive_sha256: String) -> UpdaterResult:
	var rec := _matching(sequence, manifest_sha256, archive_sha256)
	if rec.is_empty() or rec.state != "staged":
		return UpdaterResult.failure("not_staged", "That exact update is not staged.")
	rec.state = "cancelled"
	return UpdaterResult.success()


func mark_removed(sequence: int, manifest_sha256: String, archive_sha256: String) -> UpdaterResult:
	var rec := _matching(sequence, manifest_sha256, archive_sha256)
	if not rec.is_empty() and rec.state == "active":
		return UpdaterResult.failure("is_active", "The version that runs cannot be removed.")
	if rec.is_empty() or rec.state != "installed":
		return UpdaterResult.failure("not_installed", "That exact version is not installed.")
	rec.state = "removed"
	return UpdaterResult.success()


func revoke(key_id: String) -> UpdaterResult:
	var e := _key(key_id.to_lower())
	if e.is_empty() or e.status == "revoked":
		return UpdaterResult.failure("unknown_key", "No trusted key has that fingerprint.")
	e.status = "revoked"
	history.append({"event": "revoke", "key_id": e.key_id, "sequence": highest_accepted_sequence})
	return UpdaterResult.success()


## Manual trust re-establishment (§5.6): the typed fingerprint must match the new key; every
## earlier key is revoked; the new key is valid from the next sequence; the floor is kept.
func reset(public_pem: String, typed_fingerprint: String) -> UpdaterResult:
	var k := RsaKey.from_pem(public_pem)
	if not k.ok:
		return k
	var rk: RsaKey = k.value
	if typed_fingerprint.strip_edges().to_lower() != rk.key_id:
		return UpdaterResult.failure("fingerprint_mismatch", "The fingerprint typed does not match the new key; nothing was changed.")
	if key_known(rk.key_id):
		return UpdaterResult.failure("bad_key", "That key is already known; a reset needs a new key.")
	for e: Dictionary in keys:
		if e.status != "revoked":
			e.status = "revoked"
	keys.append(_key_entry(rk, highest_accepted_sequence + 1))
	history.append({"event": "reset", "key_id": rk.key_id, "sequence": highest_accepted_sequence})
	return UpdaterResult.success()


func _apply_rotation(rot: Dictionary, signer: String) -> void:
	var old := _key(signer)
	old.status = rot.old_key_status
	if old.status == "retired":
		old.valid_before = rot.valid_from_sequence
	var rk: RsaKey = RsaKey.from_der(Marshalls.base64_to_raw(rot.new_key)).value
	keys.append(_key_entry(rk, rot.valid_from_sequence))
	history.append({"event": "rotation", "key_id": rk.key_id, "sequence": rot.valid_from_sequence})


func _demote_active() -> void:
	for r: Dictionary in releases:
		if r.state == "active":
			r.state = "installed"


func _matching(sequence: int, manifest_sha256: String, archive_sha256: String) -> Dictionary:
	var rec := record(sequence)
	if rec.is_empty() or rec.manifest_sha256 != manifest_sha256 or rec.archive_sha256 != archive_sha256:
		return {}
	return rec


func _key(key_id: String) -> Dictionary:
	for e: Dictionary in keys:
		if e.key_id == key_id:
			return e
	return {}


static func _key_entry(rk: RsaKey, valid_from: int) -> Dictionary:
	return {"key": Marshalls.raw_to_base64(rk.der), "key_id": rk.key_id, "role": "release", "status": "active",
			"valid_before": 0, "valid_from": valid_from}


static func _bad(why: String) -> UpdaterResult:
	return UpdaterResult.failure("bad_trust", "The trust file is not valid: %s." % why)


static func _int(v: Variant, lo: int) -> bool:
	return typeof(v) == TYPE_INT and v >= lo and v <= CanonicalJson.MAX_SAFE_INT


static func _hex64(v: Variant) -> bool:
	return typeof(v) == TYPE_STRING and RegEx.create_from_string("^[0-9a-f]{64}$").search(v) != null


static func _shape(e: Variant, fields: Array) -> bool:
	if typeof(e) != TYPE_DICTIONARY or (e as Dictionary).size() != fields.size():
		return false
	for f: String in fields:
		if not e.has(f):
			return false
	return true
