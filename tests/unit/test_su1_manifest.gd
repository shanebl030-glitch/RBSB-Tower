## SU1 / T2: canonical JSON and the strict manifest schema (SAFE-UPDATES-DESIGN §5.2, §14.3 (c)).
## Every refusal must name the problem; nothing is accepted by being lenient.
## Created By Shane BlackbuRn
extends TestCase

const F := preload("res://tests/su1_fixtures.gd")
const LIMIT := 65536


func _base() -> Dictionary:
	return F.manifest(F.files(), F.key(0))


func _refused(m: Variant, code: String, why: String) -> void:
	var r := UpdateManifest.validate(m)
	check(not r.ok, "refused: %s" % why)
	check_eq(r.code, code, "%s (%s)" % [why, r.error])
	check(r.error != "", "%s has a plain reason" % why)


## Recomputes the archive counts after files were edited, so only the intended fault remains.
func _recount(m: Dictionary) -> Dictionary:
	var sizes := []
	var payload := 0
	for f: Dictionary in m.files:
		sizes.append(f.bytes)
		payload += f.bytes
	m.archive.entries = m.files.size() + 1
	m.archive.payload_bytes = payload
	m.archive.tar_bytes = UpdateManifest.ustar_bytes(sizes)
	return m


func _parse_refused(s: String, code: String, why: String) -> void:
	var r := CanonicalJson.parse_strict(s.to_utf8_buffer(), LIMIT)
	check(not r.ok, "refused: %s" % why)
	check_eq(r.code, code, "%s (%s)" % [why, r.error])


# --- canonical JSON -----------------------------------------------------------------------

func test_the_encoder_sorts_keys_writes_integers_and_no_whitespace() -> void:
	var r := CanonicalJson.encode({"b": [2.0, true, false], "a": {"z": "x\"y\\z\nq", "c": 1}})
	check(r.ok, "encodes: %s" % r.error)
	check_eq(r.value, "{\"a\":{\"c\":1,\"z\":\"x\\\"y\\\\z\\nq\"},\"b\":[2,true,false]}", "canonical form")


func test_the_encoder_refuses_what_has_no_canonical_form() -> void:
	for bad: Variant in [{"a": 1.5}, {"a": null}, {"a": "\u00e9"}, {"a": "tab\there"}, {"a": 9007199254740992},
			{1: "x"}, {"a": Vector2.ZERO}]:
		check(not CanonicalJson.encode(bad).ok, "refuses %s" % str(bad))


func test_canonical_bytes_round_trip_and_everything_else_is_refused() -> void:
	var good := F.canonical(_base())
	var r := CanonicalJson.parse_strict(good, LIMIT)
	check(r.ok, "the canonical form parses: %s" % r.error)
	check_eq(CanonicalJson.encode(r.value).value, good.get_string_from_utf8(), "and re-encodes to the same bytes")
	_parse_refused('{"a":1,"a":2}', "not_canonical", "a duplicate key")
	_parse_refused('{"b":1,"a":2}', "not_canonical", "keys out of order")
	_parse_refused('{"a": 1}', "not_canonical", "whitespace")
	_parse_refused('{"a":1}\n', "not_ascii", "a trailing newline (a raw control character)")
	_parse_refused('{"a":1.0}', "not_canonical", "a float spelling")
	_parse_refused('{"a":1.5}', "not_canonical", "a fraction")
	_parse_refused('{"a":1e2}', "not_canonical", "an exponent")
	_parse_refused('{"a":-0}', "not_canonical", "negative zero")
	_parse_refused('{"a":9007199254740993}', "not_canonical", "an integer past 2^53")
	_parse_refused('{"a":"\\u0041"}', "not_canonical", "a needless escape")
	_parse_refused('{"a":"\\/"}', "not_canonical", "an escaped slash")
	_parse_refused('{"a":1,}', "not_canonical", "a trailing comma")
	_parse_refused('{"a":NaN}', "not_json", "NaN")
	_parse_refused('{"a":1} x', "not_json", "trailing text")
	_parse_refused('{"a":"\u00e9"}', "not_ascii", "a non-ASCII character")
	_parse_refused('{"a":"x\ty"}', "not_ascii", "a raw tab")
	var big := PackedByteArray()
	big.resize(LIMIT + 1)
	big.fill(0x20)
	var r2 := CanonicalJson.parse_strict(big, LIMIT)
	check_eq(r2.code, "too_large", "over the size limit, before parsing")


# --- schema -------------------------------------------------------------------------------

func test_a_valid_manifest_passes_with_integers_normalised() -> void:
	var parsed := CanonicalJson.parse_strict(F.canonical(_base()), LIMIT)
	var r := UpdateManifest.validate(parsed.value)
	check(r.ok, "valid: %s" % r.error)
	if r.ok:
		var m: Dictionary = r.value
		check_eq(typeof(m.sequence), TYPE_INT, "numbers come back as integers")
		check_eq(typeof(m.archive.tar_bytes), TYPE_INT, "nested too")
		check_eq(m.files.size(), 4, "four files")


func test_unknown_missing_and_mistyped_keys_are_refused() -> void:
	var m := _base()
	m["extra"] = 1
	_refused(m, "bad_manifest", "an unknown top-level key")
	for k: String in _base().keys():
		var missing := _base()
		missing.erase(k)
		_refused(missing, "bad_manifest", "missing '%s'" % k)
	m = _base()
	m.archive["extra"] = 1
	_refused(m, "bad_manifest", "an unknown archive key")
	m = _base()
	m.files[0]["owner"] = "root"
	_refused(m, "bad_manifest", "an unknown file key")
	m = _base()
	m.sequence = "5"
	_refused(m, "bad_manifest", "a string sequence")
	m = _base()
	m.sequence = 0
	_refused(m, "bad_manifest", "sequence 0")
	m = _base()
	m.sequence = 5.5
	_refused(m, "bad_manifest", "a fractional sequence")
	m = _base()
	m.saves.check_save_mode = 1
	_refused(m, "bad_manifest", "a number where a boolean belongs")
	_refused([], "bad_manifest", "an array instead of an object")


func test_fixed_values_and_formats_are_enforced() -> void:
	var cases := {
		"product": "RBSB-Tower2", "platform": "windows", "channel": "stable", "engine": "4.7.1-stable",
		"build_commit": "0123456789ABCDEF0123456789abcdef01234567", "key_id": "abc",
	}
	for k: String in cases:
		var m := _base()
		m[k] = cases[k]
		_refused(m, "bad_manifest", "%s = %s" % [k, cases[k]])
	var m2 := _base()
	m2.version = "0.2.0-" + "a".repeat(43)
	_refused(m2, "bad_manifest", "a version over 48 characters")
	m2 = _base()
	m2.version = "0.2"
	_refused(m2, "bad_manifest", "a malformed version")
	m2 = _base()
	m2.manifest_version = 2
	_refused(m2, "newer_updater_needed", "a newer manifest version")


func test_paths_and_names_dot_dotdot_slash_control_case_order() -> void:
	for bad: String in ["a/b", "..", ".", "", "a\u0001b", "-".repeat(97), "/abs", "sp ace"]:
		var m := _base()
		m.files[0].path = bad
		_refused(m, "bad_manifest", "file path '%s'" % bad.c_escape())
	for bad: String in ["..", ".", "a/b", "", "x".repeat(129)]:
		var m := _base()
		m.top_dir = bad
		_refused(m, "bad_manifest", "top_dir '%s'" % bad.c_escape())
	var m := _base()
	m.files.append({"bytes": 1, "mode": "0644", "path": "changelog.md", "sha256": "0".repeat(64)})
	_refused(_recount(m), "bad_manifest", "two paths equal when case is ignored")
	m = _base()
	var first: Dictionary = m.files[0]
	m.files[0] = m.files[1]
	m.files[1] = first
	_refused(m, "bad_manifest", "files not in sorted order")
	m = _base()
	m.top_dir = "T".repeat(60)
	m.files.append({"bytes": 1, "mode": "0644", "path": "z" + "y".repeat(37), "sha256": "0".repeat(64)})
	check(UpdateManifest.validate(_recount(m)).ok, "top_dir/path of exactly 99 characters fits a ustar name")
	m.files[-1].path = "z" + "y".repeat(38)
	_refused(_recount(m), "bad_manifest", "top_dir/path longer than a 99-character ustar name")
	m = _base()
	m.archive.name = "../x.tar.gz"
	_refused(m, "bad_manifest", "an archive name with a slash")
	m = _base()
	m.archive.name = "x.zip"
	_refused(m, "bad_manifest", "an archive that is not .tar.gz")


func test_modes_and_required_game_files() -> void:
	var m := _base()
	m.files[0].mode = "0777"
	_refused(m, "bad_manifest", "mode 0777")
	m = _base()
	m.files[0].mode = "0755"
	_refused(m, "bad_manifest", "an executable mode on CHANGELOG.md")
	m = _base()
	m.files[2].mode = "0644"
	_refused(m, "bad_manifest", "the game executable not executable")
	m = _base()
	m.files.remove_at(1)
	_refused(m, "bad_manifest", "no RBSB-Tower.pck")
	m = _base()
	m.files[1].sha256 = "Z".repeat(64)
	_refused(m, "bad_manifest", "a malformed sha256")


func test_byte_counts_are_separate_and_exact() -> void:
	var m := _base()
	m.archive.payload_bytes += 1
	_refused(m, "bad_manifest", "payload_bytes not the sum of the files")
	m = _base()
	m.archive.tar_bytes += 512
	_refused(m, "bad_manifest", "tar_bytes not the exact ustar stream size")
	m = _base()
	m.archive.entries += 1
	_refused(m, "bad_manifest", "entries not files + 1")
	m = _base()
	m.archive.bytes = 512 * 1024 * 1024 + 1
	_refused(m, "bad_manifest", "an archive over 512 MiB")
	check_eq(UpdateManifest.ustar_bytes([0]), 10240, "one empty file: dir + header + end blocks, one record")
	check_eq(UpdateManifest.ustar_bytes([513, 1]), 10240, "512+1024+512+512+1024 fits one record")
	check_eq(UpdateManifest.ustar_bytes([9000]), 20480, "a larger file needs two records")


func test_caps_on_entries_tar_size_and_notes() -> void:
	var fs := F.files()
	for i in 60:
		fs.append({"path": "z%02d.txt" % i, "data": F.text("x"), "mode": "0644"})
	var m := F.manifest(fs, F.key(0))
	_refused(m, "bad_manifest", "64 files (65 entries)")
	m = _base()
	m.files[1].bytes = 1024 * 1024 * 1024
	m.archive.payload_bytes = 0
	for f: Dictionary in m.files:
		m.archive.payload_bytes += f.bytes
	var sizes := []
	for f: Dictionary in m.files:
		sizes.append(f.bytes)
	m.archive.tar_bytes = UpdateManifest.ustar_bytes(sizes)
	_refused(m, "bad_manifest", "an unpacked stream over 1 GiB")
	m = _base()
	m.notes = "x".repeat(4001)
	_refused(m, "bad_manifest", "notes over 4,000 characters")
	m = _base()
	m.notes = "tab\there"
	_refused(m, "bad_manifest", "a control character in the notes")
	m = _base()
	m.notes = "[url=http://example.com]click[/url] [b]bold[/b]"
	var r := UpdateManifest.validate(m)
	check(r.ok and r.value.notes == m.notes, "BBCode and URLs are kept as literal text (shown in a plain Label)")


func test_saves_and_legacy_builds() -> void:
	var m := _base()
	m.saves.writes = [10]
	_refused(m, "bad_manifest", "writing a format it cannot read")
	m = _base()
	m.saves.reads["abc"] = []
	_refused(m, "bad_manifest", "a non-numeric save format")
	m = _base()
	m.saves.reads["9"] = ["Shaft In Room"]
	_refused(m, "bad_manifest", "a malformed feature name")
	m = _base()
	m["legacy_builds"] = [{"bytes": 10, "path": "..", "sha256": "0".repeat(64)}]
	_refused(m, "bad_manifest", "a legacy build path '..'")
	m = _base()
	m["legacy_builds"] = [{"bytes": 10, "path": "RBSB-Tower.x86_64", "sha256": "a".repeat(64)}]
	check(UpdateManifest.validate(m).ok, "a well-formed legacy_builds list is allowed")
