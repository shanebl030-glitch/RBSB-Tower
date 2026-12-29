## Signed description of a beta `.deb` (manifest version 2, kind "deb"; SAFE-UPDATES-DESIGN
## §23.7f). It names exactly one package file by name, size and SHA-256, and the package's
## identity, so the game and the root helper can both check the file against what was signed.
##
## Anti-replay is the package system's version order: the signed version must be newer than the
## installed one, and the sequence must equal the beta number. Trusted keys travel inside the
## signed package (read-only under /opt), so there is no rotation field here.
##
## validate() takes the parsed manifest and returns a normalised copy (integers as int). It
## refuses unknown and missing keys, wrong types, values out of range and bad names.
## Created By Shane BlackbuRn
class_name DebManifest
extends RefCounted

const VERSION := 2
const KIND := "deb"
const PACKAGE := "rbsb-tower-beta"
const ARCHITECTURE := "amd64"
const MAX_DEB_BYTES := 512 * 1024 * 1024
const MAX_NOTES := 4000
const REQUIRED: Array[String] = ["architecture", "build_commit", "channel", "deb", "key_id", "kind", "manifest_version",
		"notes", "package", "platform", "product", "sequence", "version"]
const DEB_KEYS: Array[String] = ["name", "sha256", "size"]
## "0.2.0~beta12": the game version, then the beta number (1-9999, no leading zero).
const VERSION_PATTERN := "^([0-9]+\\.[0-9]+\\.[0-9]+)~beta([1-9][0-9]{0,3})$"


static func validate(value: Variant) -> UpdaterResult:
	if typeof(value) != TYPE_DICTIONARY:
		return _bad("the manifest is not a JSON object")
	var m: Dictionary = CanonicalJson.normalize(value)
	if m.get("manifest_version") != VERSION or m.get("kind") != KIND:
		if typeof(m.get("manifest_version")) == TYPE_INT and m.manifest_version > VERSION:
			return UpdaterResult.failure("newer_updater_needed",
					"This update needs a newer version of the game to install it (manifest version %d)." % m.manifest_version)
		return _bad("it is not a package update (manifest_version must be %d and kind '%s')" % [VERSION, KIND])
	var keys := _exact_keys(m, REQUIRED, "manifest")
	if keys != "":
		return _bad(keys)
	for check: Array in [["product", UpdateManifest.PRODUCT], ["platform", UpdateManifest.PLATFORM],
			["channel", UpdateManifest.CHANNEL], ["package", PACKAGE], ["architecture", ARCHITECTURE]]:
		if typeof(m[check[0]]) != TYPE_STRING or m[check[0]] != check[1]:
			return _bad("%s must be exactly '%s'" % check)
	var beta := beta_number(m.version)
	if beta < 1:
		return _bad("version must look like 0.2.0~beta2 (a beta number from 1 to 9999)")
	if typeof(m.sequence) != TYPE_INT or m.sequence != beta:
		return _bad("sequence must be the beta number (%d)" % beta)
	if not _matches(m.build_commit, "^[0-9a-f]{40}$", 40):
		return _bad("build_commit must be 40 lowercase hexadecimal characters")
	if not _matches(m.key_id, "^[0-9a-f]{64}$", 64):
		return _bad("key_id must be 64 lowercase hexadecimal characters")
	if typeof(m.notes) != TYPE_STRING or (m.notes as String).length() > MAX_NOTES or not _plain_text(m.notes):
		return _bad("notes must be plain text of at most %d characters (newlines allowed, no other control characters)" % MAX_NOTES)
	var deb := _deb(m.deb, m.version)
	if deb != "":
		return _bad(deb)
	return UpdaterResult.success(m)


## The beta number in a version such as "0.2.0~beta12", or 0 if it is not a beta version.
static func beta_number(version: Variant) -> int:
	if typeof(version) != TYPE_STRING or (version as String).length() > 32:
		return 0
	var found := RegEx.create_from_string(VERSION_PATTERN).search(version)
	return int(found.get_string(2)) if found != null else 0


## The two file names a package of this version may have (the private build adds ".PRIVATE").
static func file_names(version: String) -> Array[String]:
	var base := "%s_%s_%s" % [PACKAGE, version, ARCHITECTURE]
	return [base + ".deb", base + ".PRIVATE.deb"]


static func _deb(v: Variant, version: String) -> String:
	if typeof(v) != TYPE_DICTIONARY:
		return "deb must be an object"
	var d: Dictionary = v
	var keys := _exact_keys(d, DEB_KEYS, "deb")
	if keys != "":
		return keys
	if typeof(d.name) != TYPE_STRING or not (d.name in file_names(version)):
		return "deb.name must be %s" % " or ".join(file_names(version))
	if typeof(d.size) != TYPE_INT or d.size < 1 or d.size > MAX_DEB_BYTES:
		return "deb.size must be from 1 byte to %d MiB" % (MAX_DEB_BYTES / (1024 * 1024))
	if not _matches(d.sha256, "^[0-9a-f]{64}$", 64):
		return "deb.sha256 must be 64 lowercase hexadecimal characters"
	return ""


static func _bad(why: String) -> UpdaterResult:
	return UpdaterResult.failure("bad_manifest", "The update description is not valid: %s." % why)


static func _exact_keys(d: Dictionary, required: Array[String], where: String) -> String:
	for k: Variant in d:
		if not (k in required):
			return "%s has an unknown key '%s'" % [where, str(k).c_escape()]
	for k: String in required:
		if not d.has(k):
			return "%s is missing '%s'" % [where, k]
	return ""


static func _matches(v: Variant, pattern: String, max_len: int) -> bool:
	if typeof(v) != TYPE_STRING or (v as String).length() == 0 or (v as String).length() > max_len:
		return false
	return RegEx.create_from_string(pattern).search(v) != null


static func _plain_text(s: String) -> bool:
	for i in s.length():
		var c := s.unicode_at(i)
		if c != 0x0a and (c < 0x20 or c > 0x7e):
			return false
	return true
