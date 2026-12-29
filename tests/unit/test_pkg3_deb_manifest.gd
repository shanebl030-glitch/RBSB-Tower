## PKG3a (SAFE-UPDATES-DESIGN §23.7f): the signed description of a beta `.deb` (manifest kind
## "deb", version 2) and the checks made, as the player, on the file it describes, before anything
## is handed to the package system. TEST keys only (generated per run, in memory). Every refusal
## must name the problem.
## Created By Shane BlackbuRn
extends TestCase

const F := preload("res://tests/su1_fixtures.gd")

var trust: TrustState
var _tmp := ""


func before_each() -> void:
	var r := TrustState.bootstrap(F.pem(F.key(0)))
	trust = r.value if r.ok else null
	_tmp = OS.get_user_data_dir().path_join("pkg3_test_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(_tmp)


func after_each() -> void:
	OS.execute("rm", ["-rf", "--", _tmp])


## A valid deb manifest for beta `n`, describing `deb_bytes`.
func _manifest(n: int = 2, deb_bytes := PackedByteArray([1, 2, 3]), k: CryptoKey = null) -> Dictionary:
	var version := "0.2.0~beta%d" % n
	return {
		"manifest_version": 2, "kind": "deb", "product": "RBSB-Tower", "channel": "beta",
		"platform": "linux-x86_64", "package": "rbsb-tower-beta", "architecture": "amd64",
		"version": version, "sequence": n, "build_commit": "0123456789abcdef0123456789abcdef01234567",
		"key_id": F.key_id(k if k != null else F.key(0)),
		"deb": {"name": "rbsb-tower-beta_%s_amd64.deb" % version, "size": deb_bytes.size(), "sha256": F.sha256(deb_bytes)},
		"notes": "Test beta %d.\nSecond line." % n,
	}


func _verify(m: Dictionary, k: CryptoKey = null) -> UpdaterResult:
	var bytes := F.canonical(m)
	return ManifestVerifier.verify_deb(bytes, F.sign_bytes(bytes, k if k != null else F.key(0)), trust)


func _refused(m: Dictionary, code: String, why: String) -> void:
	var r := DebManifest.validate(m)
	check(not r.ok, "refused: %s" % why)
	check_eq(r.code, code, "%s (%s)" % [why, r.error])
	check(r.error != "", "%s has a plain reason" % why)


# --- the description ---------------------------------------------------------------------------

func test_a_valid_deb_description_verifies_and_reports_what_it_signs() -> void:
	var m := _manifest(2)
	var r := _verify(m)
	check(r.ok, "verifies: %s" % r.error)
	if not r.ok:
		return
	check_eq(r.value.version, "0.2.0~beta2", "the signed version")
	check_eq(r.value.deb.sha256, m.deb.sha256, "the signed package digest")
	check_eq(r.info.get("key_id"), F.key_id(F.key(0)), "the key that signed it")
	check_eq(r.info.get("manifest_sha256"), F.sha256(F.canonical(m)), "the description's own digest")


func test_the_schema_refuses_every_wrong_or_missing_field() -> void:
	var cases: Array = [
		["kind", "archive", "kind must be deb"],
		["product", "Other", "another product"],
		["channel", "stable", "another channel"],
		["platform", "windows", "another platform"],
		["package", "rbsb-tower", "another package"],
		["architecture", "i386", "another architecture"],
		["version", "0.2.0", "not a beta version"],
		["version", "0.2.0~beta0", "beta 0"],
		["version", "0.2.0~beta2; rm -rf /", "shell characters in the version"],
		["sequence", 3, "a sequence that is not the beta number"],
		["sequence", "2", "a sequence that is not an integer"],
		["build_commit", "abc", "a short commit"],
		["key_id", "XYZ", "a bad key id"],
		["notes", "bell\u0007", "control characters in the notes"],
	]
	for c: Array in cases:
		var m := _manifest(2)
		m[c[0]] = c[1]
		_refused(m, "bad_manifest", c[2])
	var extra := _manifest(2)
	extra["rotation"] = {}
	_refused(extra, "bad_manifest", "an unknown key (key changes ride inside the signed package)")
	var missing := _manifest(2)
	missing.erase("deb")
	_refused(missing, "bad_manifest", "a missing key")
	for deb_case: Array in [["name", "other.deb", "a file name that is not the package's"],
			["name", "../rbsb-tower-beta_0.2.0~beta2_amd64.deb", "a path in the file name"],
			["size", 0, "an empty package"], ["size", DebManifest.MAX_DEB_BYTES + 1, "an oversized package"],
			["sha256", "00", "a bad digest"]]:
		var m := _manifest(2)
		m.deb[deb_case[0]] = deb_case[1]
		_refused(m, "bad_manifest", deb_case[2])
	var private_name := _manifest(2)
	private_name.deb.name = "rbsb-tower-beta_0.2.0~beta2_amd64.PRIVATE.deb"
	check(DebManifest.validate(private_name).ok, "the private build's file name is accepted")


func test_signature_key_and_format_refusals() -> void:
	var m := _manifest(2)
	var other := _verify(m, F.key(1))
	check(not other.ok and other.code == "bad_signature", "signed by an untrusted key: %s" % other.error)
	var bytes := F.canonical(m)
	var sig := F.sign_bytes(bytes, F.key(0))
	bytes[bytes.size() - 2] ^= 1
	var tampered := ManifestVerifier.verify_deb(bytes, sig, trust)
	check(not tampered.ok and tampered.code == "bad_signature", "tampered after signing: %s" % tampered.error)
	var short := ManifestVerifier.verify_deb(F.canonical(m), PackedByteArray([1, 2]), trust)
	check(not short.ok and short.code == "bad_signature_size", "a truncated signature: %s" % short.error)
	var named := _manifest(2)
	named.key_id = F.key_id(F.key(1))
	var mismatch := _verify(named)
	check(not mismatch.ok and mismatch.code == "key_id_mismatch", "names another key: %s" % mismatch.error)
	var archive := F.manifest(F.files(), F.key(0))
	var v1 := _verify(archive)
	check(not v1.ok and v1.code == "not_a_deb_update", "an archive description is not a package update: %s" % v1.error)
	var v2 := ManifestVerifier.verify(F.canonical(m), F.sign_bytes(F.canonical(m), F.key(0)), trust)
	check(not v2.ok and v2.code == "newer_updater_needed", "and the archive updater still refuses version 2: %s" % v2.error)
	var big := PackedByteArray()
	big.resize(ManifestVerifier.MAX_MANIFEST_BYTES + 1)
	var huge := ManifestVerifier.verify_deb(big, F.sign_bytes(big, F.key(0)), trust)
	check(not huge.ok and huge.code == "manifest_too_large", "an oversized description: %s" % huge.error)


func test_a_revoked_key_no_longer_verifies() -> void:
	var bytes := F.canonical(_manifest(2))
	var sig := F.sign_bytes(bytes, F.key(0))
	check(ManifestVerifier.verify_deb(bytes, sig, trust).ok, "verifies while the key is trusted")
	check(trust.revoke(F.key_id(F.key(0))).ok, "the key is revoked")
	var v := ManifestVerifier.verify_deb(bytes, sig, trust)
	check(not v.ok and v.code == "bad_signature", "a revoked key verifies nothing: %s" % v.error)


func test_a_retired_key_cannot_sign_a_later_beta() -> void:
	# Key 0 hands over to key 1 from sequence 6 (an archive release carrying the rotation).
	var rot := F.manifest(F.files(), F.key(0), 5)
	rot["rotation"] = F.rotation(F.key(0), F.key(1), 6, F.key(1))
	var rb := F.canonical(rot)
	var v := ManifestVerifier.verify(rb, F.sign_bytes(rb, F.key(0)), trust)
	check(v.ok and trust.accept_for_staging(v).ok, "the rotation is accepted: %s" % v.error)
	var old := _verify(_manifest(5), F.key(0))
	check(old.ok, "beta 5 by the retired key is still within its validity: %s" % old.error)
	var late := _verify(_manifest(6), F.key(0))
	check(not late.ok and late.code == "key_not_valid", "beta 6 by the retired key is refused: %s" % late.error)
	var fresh := _verify(_manifest(6, PackedByteArray([1, 2, 3]), F.key(1)), F.key(1))
	check(fresh.ok, "beta 6 by the new key verifies: %s" % fresh.error)


# --- the file, checked as the player -----------------------------------------------------------

## Builds a real minimal .deb with dpkg-deb (control fields as given) and returns its path.
func _deb(package := "rbsb-tower-beta", version := "0.2.0~beta2", arch := "amd64", name := "") -> String:
	var root := _tmp.path_join("build_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(root.path_join("DEBIAN"))
	DirAccess.make_dir_recursive_absolute(root.path_join("opt/rbsb-tower-beta"))
	var c := FileAccess.open(root.path_join("DEBIAN/control"), FileAccess.WRITE)
	c.store_string("Package: %s\nVersion: %s\nArchitecture: %s\nMaintainer: Test <test@example.invalid>\nDescription: PKG3 test package\n" % [package, version, arch])
	c.close()
	var f := FileAccess.open(root.path_join("opt/rbsb-tower-beta/marker.txt"), FileAccess.WRITE)
	f.store_string("test")
	f.close()
	var out := _tmp.path_join(name if name != "" else "rbsb-tower-beta_%s_%s.deb" % [version, arch])
	var log: Array = []
	var code := OS.execute("dpkg-deb", ["--root-owner-group", "--build", root, out], log, true)
	check_eq(code, 0, "test package built: %s" % [log])
	return out


func _signed_for(path: String, n: int = 2) -> Dictionary:
	var m := _manifest(n, FileAccess.get_file_as_bytes(path))
	m.deb.name = path.get_file()
	return m


func test_a_matching_newer_package_passes_the_players_checks() -> void:
	var path := _deb()
	var r := DebFileCheck.check(path, _signed_for(path), "0.2.0~beta1")
	check(r.ok, "passes: %s" % r.error)
	var fresh := DebFileCheck.check(path, _signed_for(path), "")
	check(fresh.ok, "and with nothing installed (a first install from file): %s" % fresh.error)


func test_the_players_checks_refuse_every_mismatch() -> void:
	var path := _deb()
	var m := _signed_for(path)
	var cases: Array = []
	var sized := m.duplicate(true)
	sized.deb.size += 1
	cases.append([path, sized, "0.2.0~beta1", "size_mismatch", "a different size"])
	var hashed := m.duplicate(true)
	hashed.deb.sha256 = F.sha256(PackedByteArray([9]))
	cases.append([path, hashed, "0.2.0~beta1", "hash_mismatch", "a different digest"])
	var renamed := m.duplicate(true)
	renamed.deb.name = "rbsb-tower-beta_0.2.0~beta2_amd64.PRIVATE.deb"
	cases.append([path, renamed, "0.2.0~beta1", "name_mismatch", "a file that is not the one described"])
	cases.append([path, m, "0.2.0~beta2", "not_newer", "the version already installed"])
	cases.append([path, m, "0.2.0~beta3", "not_newer", "an older version (downgrades only by hand)"])
	cases.append([_tmp.path_join("missing.deb"), m, "0.2.0~beta1", "unreadable", "a missing file"])
	var link := _tmp.path_join("link").path_join(path.get_file())
	DirAccess.make_dir_recursive_absolute(link.get_base_dir())
	OS.execute("ln", ["-s", path, link])
	cases.append([link, m, "0.2.0~beta1", "not_regular", "a symbolic link"])
	for c: Array in cases:
		var r := DebFileCheck.check(c[0], c[1], c[2])
		check(not r.ok, "refused: %s" % c[4])
		check_eq(r.code, c[3], "%s (%s)" % [c[4], r.error])
		check(r.error != "", "%s has a plain reason" % c[4])


func test_the_package_must_say_what_its_description_says() -> void:
	for c: Array in [["rbsb-tower", "0.2.0~beta2", "amd64", "wrong_package", "another package inside"],
			["rbsb-tower-beta", "0.2.0~beta2", "arm64", "wrong_architecture", "another architecture inside"],
			["rbsb-tower-beta", "0.2.0~beta9", "amd64", "wrong_version", "another version inside"]]:
		# The file keeps the described name, so only its contents differ from the description.
		var path := _deb(c[0], c[1], c[2], "rbsb-tower-beta_0.2.0~beta2_amd64.deb")
		var r := DebFileCheck.check(path, _signed_for(path), "0.2.0~beta1")
		check(not r.ok, "refused: %s" % c[4])
		check_eq(r.code, c[3], "%s (%s)" % [c[4], r.error])
		OS.execute("rm", ["-f", "--", path])
	var junk := _tmp.path_join("rbsb-tower-beta_0.2.0~beta2_amd64.deb")
	var f := FileAccess.open(junk, FileAccess.WRITE)
	f.store_string("not a debian package")
	f.close()
	var r2 := DebFileCheck.check(junk, _signed_for(junk), "0.2.0~beta1")
	check(not r2.ok and r2.code == "not_a_package", "a file that is not a package: %s" % r2.error)


func test_version_order_is_the_package_systems() -> void:
	check(DebFileCheck.newer("0.2.0~beta10", "0.2.0~beta9"), "beta10 is newer than beta9")
	check(DebFileCheck.newer("0.2.0", "0.2.0~beta9"), "the release is newer than its betas")
	check(not DebFileCheck.newer("0.2.0~beta1", "0.2.0~beta1"), "the same version is not newer")
	check(DebFileCheck.newer("0.2.0~beta1", ""), "anything is newer than nothing installed")
