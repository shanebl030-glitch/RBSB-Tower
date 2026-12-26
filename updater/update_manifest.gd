## Update manifest schema, version 1 (SAFE-UPDATES-DESIGN §5.2, §14.3 (c)).
##
## validate() takes the parsed manifest and returns a normalised copy (integers as int). It
## refuses unknown and missing keys, wrong types, values out of range, bad names, and byte counts
## that are not exactly consistent. The cryptographic parts (signature, key validity, rotation
## proof) are checked by ManifestVerifier.
## Created By Shane BlackbuRn
class_name UpdateManifest
extends RefCounted

const VERSION := 1
const PRODUCT := "RBSB-Tower"
const PLATFORM := "linux-x86_64"
const CHANNEL := "beta"
const ENGINE := "4.7.2-stable"
const EXECUTABLE := "RBSB-Tower.x86_64"
const PACK := "RBSB-Tower.pck"
const MAX_ARCHIVE_BYTES := 512 * 1024 * 1024
const MAX_TAR_BYTES := 1024 * 1024 * 1024
const MAX_ENTRIES := 64
const MAX_NOTES := 4000
const RECORD_BYTES := 10240
## A ustar name field holds 99 characters; the prefix field is never used.
const MAX_TAR_NAME := 99
const MODES: Array[String] = ["0644", "0755"]
const REQUIRED: Array[String] = ["archive", "build_commit", "channel", "engine", "files", "key_id", "manifest_version",
		"notes", "platform", "product", "saves", "sequence", "top_dir", "version"]
const OPTIONAL: Array[String] = ["legacy_builds", "rotation"]


static func validate(value: Variant) -> UpdaterResult:
	if typeof(value) != TYPE_DICTIONARY:
		return _bad("the manifest is not a JSON object")
	var m: Dictionary = CanonicalJson.normalize(value)
	if m.has("manifest_version"):
		if typeof(m.manifest_version) != TYPE_INT or m.manifest_version < 1:
			return _bad("manifest_version must be a positive integer")
		if m.manifest_version != VERSION:
			return UpdaterResult.failure("newer_updater_needed",
					"This update needs a newer updater (manifest version %d; this updater reads version %d)." % [m.manifest_version, VERSION])
	var keys := _exact_keys(m, REQUIRED, OPTIONAL, "manifest")
	if keys != "":
		return _bad(keys)
	for check: Array in [["product", PRODUCT], ["platform", PLATFORM], ["channel", CHANNEL], ["engine", ENGINE]]:
		if typeof(m[check[0]]) != TYPE_STRING or m[check[0]] != check[1]:
			return _bad("%s must be exactly '%s'" % check)
	if not _matches(m.version, "^[0-9]+\\.[0-9]+\\.[0-9]+(-[a-z0-9.]+)?$", 48):
		return _bad("version is not a valid version of at most 48 characters")
	if not _matches(m.build_commit, "^[0-9a-f]{40}$", 40):
		return _bad("build_commit must be 40 lowercase hexadecimal characters")
	if not _matches(m.key_id, "^[0-9a-f]{64}$", 64):
		return _bad("key_id must be 64 lowercase hexadecimal characters")
	if not _int_in(m.sequence, 1, CanonicalJson.MAX_SAFE_INT):
		return _bad("sequence must be an integer of at least 1")
	if not is_name(m.top_dir, 128):
		return _bad("top_dir is not a valid folder name")
	if typeof(m.notes) != TYPE_STRING or (m.notes as String).length() > MAX_NOTES or not _plain_text(m.notes):
		return _bad("notes must be plain text of at most %d characters (newlines allowed, no other control characters)" % MAX_NOTES)
	var files := _files(m.files, m.top_dir)
	if files != "":
		return _bad(files)
	var archive := _archive(m.archive, m.files)
	if archive != "":
		return _bad(archive)
	var saves := _saves(m.saves)
	if saves != "":
		return _bad(saves)
	if m.has("legacy_builds"):
		var lb := _legacy(m.legacy_builds)
		if lb != "":
			return _bad(lb)
	if m.has("rotation"):
		var rot := _rotation(m.rotation, m.sequence)
		if rot != "":
			return _bad(rot)
	return UpdaterResult.success(m)


## The exact size of the ustar stream for files of these sizes: the folder header, a header and
## padded data per file, two end blocks, padded to whole 10,240-byte records (tar -b 20).
static func ustar_bytes(file_sizes: Array) -> int:
	var n := 512
	for s: int in file_sizes:
		n += 512 + ((s + 511) / 512) * 512
	n += 1024
	return ((n + RECORD_BYTES - 1) / RECORD_BYTES) * RECORD_BYTES


## A flat file or folder name: letters, digits, '.', '_' and '-', not '.' or '..'.
static func is_name(v: Variant, max_len: int) -> bool:
	return _matches(v, "^[A-Za-z0-9._-]+$", max_len) and v != "." and v != ".."


static func _bad(why: String) -> UpdaterResult:
	return UpdaterResult.failure("bad_manifest", "The update description is not valid: %s." % why)


static func _exact_keys(d: Dictionary, required: Array[String], optional: Array[String], where: String) -> String:
	for k: Variant in d:
		if not (k in required) and not (k in optional):
			return "%s has an unknown key '%s'" % [where, str(k).c_escape()]
	for k: String in required:
		if not d.has(k):
			return "%s is missing '%s'" % [where, k]
	return ""


static func _matches(v: Variant, pattern: String, max_len: int) -> bool:
	if typeof(v) != TYPE_STRING or (v as String).length() == 0 or (v as String).length() > max_len:
		return false
	var re := RegEx.create_from_string(pattern)
	return re.search(v) != null


static func _int_in(v: Variant, lo: int, hi: int) -> bool:
	return typeof(v) == TYPE_INT and v >= lo and v <= hi


static func _sha(v: Variant) -> bool:
	return _matches(v, "^[0-9a-f]{64}$", 64)


static func _plain_text(s: String) -> bool:
	for i in s.length():
		var c := s.unicode_at(i)
		if c != 0x0a and (c < 0x20 or c > 0x7e):
			return false
	return true


static func _files(v: Variant, top_dir: String) -> String:
	if typeof(v) != TYPE_ARRAY or (v as Array).size() < 2 or (v as Array).size() > MAX_ENTRIES - 1:
		return "files must list 2 to %d files" % (MAX_ENTRIES - 1)
	var seen := {}
	var previous := ""
	var has_pack := false
	var has_exe := false
	for f: Variant in v:
		if typeof(f) != TYPE_DICTIONARY:
			return "a file entry is not an object"
		var keys := _exact_keys(f, ["bytes", "mode", "path", "sha256"], [], "a file entry")
		if keys != "":
			return keys
		if not is_name(f.path, 96):
			return "file path '%s' is not a flat name of at most 96 characters" % str(f.path).c_escape()
		if top_dir.length() + 1 + (f.path as String).length() > MAX_TAR_NAME:
			return "'%s/%s' is longer than a 99-character ustar name" % [top_dir, f.path]
		var lower: String = (f.path as String).to_lower()
		if seen.has(lower):
			return "two files are named '%s' when case is ignored" % f.path
		seen[lower] = true
		if previous != "" and not (f.path > previous):
			return "files are not in sorted order at '%s'" % f.path
		previous = f.path
		if not _int_in(f.bytes, 0, MAX_TAR_BYTES):
			return "file '%s' has an invalid size" % f.path
		if not _sha(f.sha256):
			return "file '%s' has an invalid sha256" % f.path
		if typeof(f.mode) != TYPE_STRING or not (f.mode in MODES):
			return "file '%s' must have mode 0644 or 0755" % f.path
		if f.path == EXECUTABLE:
			has_exe = true
			if f.mode != "0755":
				return "%s must be executable (0755)" % EXECUTABLE
		elif f.path == PACK:
			has_pack = true
			if f.mode != "0644":
				return "%s must be 0644" % PACK
		elif f.mode == "0755" and not (f.path as String).ends_with(".sh"):
			return "only %s and .sh helper scripts may be executable, not '%s'" % [EXECUTABLE, f.path]
	if not has_exe or not has_pack:
		return "the game files %s and %s must both be present" % [EXECUTABLE, PACK]
	return ""


static func _archive(v: Variant, files: Array) -> String:
	if typeof(v) != TYPE_DICTIONARY:
		return "archive is not an object"
	var keys := _exact_keys(v, ["bytes", "entries", "name", "payload_bytes", "sha256", "tar_bytes"], [], "archive")
	if keys != "":
		return keys
	if not _matches(v.name, "^[A-Za-z0-9._-]{1,128}\\.tar\\.gz$", 135) or (v.name as String).begins_with("."):
		return "archive name must be a flat name ending in .tar.gz"
	if not _int_in(v.bytes, 1, MAX_ARCHIVE_BYTES):
		return "the archive must be 1 byte to 512 MiB"
	if not _sha(v.sha256):
		return "archive sha256 is invalid"
	var sizes := []
	var payload := 0
	for f: Dictionary in files:
		sizes.append(f.bytes)
		payload += f.bytes
	if not _int_in(v.entries, 1, MAX_ENTRIES) or v.entries != files.size() + 1:
		return "archive entries must be the files plus the top folder (at most %d)" % MAX_ENTRIES
	if not _int_in(v.payload_bytes, 0, MAX_TAR_BYTES) or v.payload_bytes != payload:
		return "payload_bytes must be exactly the sum of the file sizes (%d)" % payload
	var tar := ustar_bytes(sizes)
	if tar > MAX_TAR_BYTES:
		return "the unpacked stream would exceed 1 GiB"
	if not _int_in(v.tar_bytes, 1, MAX_TAR_BYTES) or v.tar_bytes != tar:
		return "tar_bytes must be exactly the ustar stream size (%d)" % tar
	return ""


static func _saves(v: Variant) -> String:
	if typeof(v) != TYPE_DICTIONARY:
		return "saves is not an object"
	var keys := _exact_keys(v, ["check_save_mode", "reads", "writes"], [], "saves")
	if keys != "":
		return keys
	if typeof(v.check_save_mode) != TYPE_BOOL:
		return "saves.check_save_mode must be true or false"
	if typeof(v.reads) != TYPE_DICTIONARY or (v.reads as Dictionary).is_empty() or (v.reads as Dictionary).size() > 99:
		return "saves.reads must list the save formats this version opens"
	for k: Variant in v.reads:
		if not _matches(k, "^[1-9][0-9]?$", 2):
			return "saves.reads has an invalid format '%s'" % str(k).c_escape()
		var feats: Variant = v.reads[k]
		if typeof(feats) != TYPE_ARRAY or (feats as Array).size() > 16:
			return "saves.reads['%s'] must be a list of at most 16 features" % k
		var seen := {}
		for feat: Variant in feats:
			if not _matches(feat, "^[a-z0-9_]{1,32}$", 32) or seen.has(feat):
				return "saves.reads['%s'] has an invalid or repeated feature" % k
			seen[feat] = true
	if typeof(v.writes) != TYPE_ARRAY or (v.writes as Array).is_empty() or (v.writes as Array).size() > 99:
		return "saves.writes must list the formats this version writes"
	var written := {}
	for w: Variant in v.writes:
		if not _int_in(w, 1, 99) or written.has(w) or not (v.reads as Dictionary).has(str(w)):
			return "saves.writes may only list formats it also reads, once each"
		written[w] = true
	return ""


static func _legacy(v: Variant) -> String:
	if typeof(v) != TYPE_ARRAY or (v as Array).is_empty() or (v as Array).size() > MAX_ENTRIES:
		return "legacy_builds must list 1 to %d files" % MAX_ENTRIES
	var seen := {}
	for f: Variant in v:
		if typeof(f) != TYPE_DICTIONARY:
			return "a legacy_builds entry is not an object"
		var keys := _exact_keys(f, ["bytes", "path", "sha256"], [], "a legacy_builds entry")
		if keys != "":
			return keys
		if not is_name(f.path, 96) or seen.has(f.path):
			return "legacy_builds path '%s' is invalid or repeated" % str(f.path).c_escape()
		seen[f.path] = true
		if not _int_in(f.bytes, 0, MAX_TAR_BYTES) or not _sha(f.sha256):
			return "legacy_builds entry '%s' has an invalid size or sha256" % f.path
	return ""


static func _rotation(v: Variant, sequence: int) -> String:
	if typeof(v) != TYPE_DICTIONARY:
		return "rotation is not an object"
	var keys := _exact_keys(v, ["new_key", "new_key_id", "old_key_status", "proof", "valid_from_sequence"], [], "rotation")
	if keys != "":
		return keys
	if not _matches(v.new_key, "^[A-Za-z0-9+/=]+$", 1024) or not _matches(v.proof, "^[A-Za-z0-9+/=]+$", 1024):
		return "rotation key and proof must be base64"
	if not _sha(v.new_key_id):
		return "rotation new_key_id is invalid"
	# A release may only retire its signer. Revocation is a trust reset or --revoke-key (§5.6), never
	# in-band: a release that revoked its own signer could be staged but never activated (SU2).
	if typeof(v.old_key_status) != TYPE_STRING or v.old_key_status != "retired":
		return "rotation old_key_status must be 'retired' (revocation is a trust reset, never part of a release)"
	if not _int_in(v.valid_from_sequence, 2, CanonicalJson.MAX_SAFE_INT):
		return "rotation valid_from_sequence is invalid"
	return ""
