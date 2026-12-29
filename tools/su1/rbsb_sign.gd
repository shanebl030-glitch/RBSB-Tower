## rbsb-sign: signing and checking update manifests (SAFE-UPDATES-DESIGN §5.5, §5.7, §14.3 (a)).
##
## SU1 status: for TEST KEYS ONLY. It is not yet the reviewed tool for Shano's real key:
## - its private key file is not passphrase-encrypted (Godot has no encrypted-PEM writer; open
##   finding, §14.3 (a));
## - the owner bootstrap needs James's independent reproducible rebuild first.
## Neither CI nor Claude ever signs a real release.
##
## Usage (godot --headless --path . --script res://tools/su1/rbsb_sign.gd -- MODE ...):
##   --test-key DIR                        make a TEST key pair in DIR (refuses existing files)
##   --key-id PUBLIC.pem                   print a public key's fingerprint
##   --sign MANIFEST --key PRIVATE.pem [--yes]
##                                         check and sign; writes MANIFEST.sig (never overwrites)
##   --verify MANIFEST SIG --trust-key PUBLIC.pem
## Exit codes: 0 done, 1 refused, 2 usage error.
## Created By Shane BlackbuRn
extends SceneTree


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var code := 2
	if a.size() == 2 and a[0] == "--test-key":
		code = _test_key(a[1])
	elif a.size() == 2 and a[0] == "--key-id":
		code = _key_id(a[1])
	elif a.size() >= 4 and a[0] == "--sign" and a[2] == "--key" and (a.size() == 4 or (a.size() == 5 and a[4] == "--yes")):
		code = _sign(a[1], a[3], a.size() == 5)
	elif a.size() == 5 and a[0] == "--verify" and a[3] == "--trust-key":
		code = _verify(a[1], a[2], a[4])
	else:
		printerr("usage: --test-key DIR | --key-id PUBLIC.pem | --sign MANIFEST --key PRIVATE.pem [--yes] | --verify MANIFEST SIG --trust-key PUBLIC.pem")
	quit(code)


func _test_key(dir: String) -> int:
	var priv := dir.path_join("test-signing-key.pem")
	var pub := dir.path_join("test-signing-key.pub.pem")
	if FileAccess.file_exists(priv) or FileAccess.file_exists(pub):
		printerr("refused: a test key already exists in %s" % dir)
		return 1
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		printerr("refused: cannot create %s" % dir)
		return 1
	var k := Crypto.new().generate_rsa(3072)
	if k.save(priv, false) != OK or FileAccess.set_unix_permissions(priv, 384) != OK or k.save(pub, true) != OK:
		printerr("refused: could not write the key files")
		return 1
	var rk := RsaKey.from_pem(FileAccess.get_file_as_string(pub))
	print("TEST KEY ONLY (sandbox and CI; never for a real release). Fingerprint: %s" % (rk.value as RsaKey).key_id)
	return 0


func _key_id(pub: String) -> int:
	var rk := RsaKey.from_pem(FileAccess.get_file_as_string(pub))
	if not rk.ok:
		printerr("refused: %s" % rk.error)
		return 1
	print((rk.value as RsaKey).key_id)
	return 0


func _sign(manifest_path: String, key_path: String, yes: bool) -> int:
	var sig_path := manifest_path + ".sig"
	if FileAccess.file_exists(sig_path):
		printerr("refused: %s already exists" % sig_path)
		return 1
	var bytes := FileAccess.get_file_as_bytes(manifest_path)
	var parsed := CanonicalJson.parse_strict(bytes, ManifestVerifier.MAX_MANIFEST_BYTES)
	if not parsed.ok:
		printerr("refused: %s" % parsed.error)
		return 1
	# PKG3: a package description (manifest version 2, kind "deb") or an archive one (version 1).
	var is_deb: bool = typeof(parsed.value) == TYPE_DICTIONARY and (parsed.value as Dictionary).get("manifest_version") == DebManifest.VERSION
	var valid := DebManifest.validate(parsed.value) if is_deb else UpdateManifest.validate(parsed.value)
	if not valid.ok:
		printerr("refused: %s" % valid.error)
		return 1
	var priv := CryptoKey.new()
	if priv.load(key_path, false) != OK:
		printerr("refused: cannot read the private key")
		return 1
	var rk := RsaKey.from_pem(priv.save_to_string(true))
	if not rk.ok:
		printerr("refused: %s" % rk.error)
		return 1
	var key: RsaKey = rk.value
	var m: Dictionary = valid.value
	if m.key_id != key.key_id:
		printerr("refused: the manifest names key %s, this key is %s" % [m.key_id, key.key_id])
		return 1
	print("About to sign RBSB-Tower %s, sequence %d" % [m.version, m.sequence])
	if is_deb:
		print("  package %s (%d bytes), SHA-256 %s" % [m.deb.name, m.deb.size, m.deb.sha256])
	else:
		print("  archive %s (%d bytes), SHA-256 %s" % [m.archive.name, m.archive.bytes, m.archive.sha256])
	print("  key %s" % key.key_id)
	if not yes:
		print("Type yes to sign: ")
		if OS.read_string_from_stdin(16).strip_edges() != "yes":
			printerr("not signed")
			return 1
	var sig := Crypto.new().sign(HashingContext.HASH_SHA256, RsaKey.sha256_raw(bytes), priv)
	var trust: TrustState = TrustState.bootstrap(RsaKey.pem_of(key.der)).value
	var check := ManifestVerifier.verify_deb(bytes, sig, trust) if is_deb else ManifestVerifier.verify(bytes, sig, trust)
	if not check.ok:
		printerr("refused: the signature did not verify (%s)" % check.error)
		return 1
	var f := FileAccess.open(sig_path, FileAccess.WRITE)
	if f == null:
		printerr("refused: cannot write %s" % sig_path)
		return 1
	f.store_buffer(sig)
	f.close()
	print("Signed: %s" % sig_path)
	return 0


func _verify(manifest_path: String, sig_path: String, pub: String) -> int:
	var t := TrustState.bootstrap(FileAccess.get_file_as_string(pub))
	if not t.ok:
		printerr("refused: %s" % t.error)
		return 1
	var mbytes := FileAccess.get_file_as_bytes(manifest_path)
	var sbytes := FileAccess.get_file_as_bytes(sig_path)
	var r := ManifestVerifier.verify(mbytes, sbytes, t.value)
	if not r.ok and r.code == "newer_updater_needed":
		r = ManifestVerifier.verify_deb(mbytes, sbytes, t.value) # PKG3: a package description
	if not r.ok:
		print("REFUSED (%s): %s" % [r.code, r.error])
		return 1
	print("VERIFIED: RBSB-Tower %s, sequence %d, key %s" % [r.value.version, r.value.sequence, r.info.key_id])
	return 0
