## PKG3: writes the description of a built beta package, ready for signing (SAFE-UPDATES-DESIGN
## §23.7f). Never signs and never overwrites.
##   godot --headless --path . --script res://tools/package/deb_manifest.gd -- \
##     --deb dist/deb/rbsb-tower-beta_0.2.0~beta2_amd64.deb --key PUBLIC.pem --commit <40 hex> [--notes FILE]
## Writes <deb>.manifest.json (canonical JSON). Sign it with tools/su1/rbsb_sign.gd --sign.
## Exit codes: 0 written, 1 refused, 2 usage error.
## Created By Shane BlackbuRn
extends SceneTree


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var opts := {}
	var i := 0
	while i + 1 < a.size():
		opts[a[i]] = a[i + 1]
		i += 2
	if not (opts.has("--deb") and opts.has("--key") and opts.has("--commit")) or i != a.size():
		printerr("usage: -- --deb DEB --key PUBLIC.pem --commit SHA40 [--notes FILE]")
		quit(2)
		return
	quit(_write(opts))


func _write(opts: Dictionary) -> int:
	var deb: String = opts["--deb"]
	var out := deb + ".manifest.json"
	if FileAccess.file_exists(out):
		printerr("refused: %s already exists" % out)
		return 1
	var fields := DebFileCheck.control_fields(deb)
	if fields.is_empty():
		printerr("refused: %s is not a readable package" % deb)
		return 1
	var key := RsaKey.from_pem(FileAccess.get_file_as_string(opts["--key"]))
	if not key.ok:
		printerr("refused: %s" % key.error)
		return 1
	var version: String = fields.get("Version", "")
	var notes := FileAccess.get_file_as_string(opts["--notes"]).strip_edges() if opts.has("--notes") else "RBSB-Tower private beta %s." % version
	var f := FileAccess.open(deb, FileAccess.READ)
	var m := {"manifest_version": DebManifest.VERSION, "kind": DebManifest.KIND, "product": UpdateManifest.PRODUCT,
		"channel": UpdateManifest.CHANNEL, "platform": UpdateManifest.PLATFORM, "package": fields.get("Package", ""),
		"architecture": fields.get("Architecture", ""), "version": version, "sequence": DebManifest.beta_number(version),
		"build_commit": opts["--commit"], "key_id": (key.value as RsaKey).key_id, "notes": notes,
		"deb": {"name": deb.get_file(), "size": f.get_length(), "sha256": DebFileCheck.sha256_file(deb)}}
	f.close()
	var valid := DebManifest.validate(m)
	if not valid.ok:
		printerr("refused: %s" % valid.error)
		return 1
	var enc := CanonicalJson.encode(valid.value)
	if not enc.ok:
		printerr("refused: %s" % enc.error)
		return 1
	var w := FileAccess.open(out, FileAccess.WRITE)
	w.store_string(enc.value)
	w.close()
	print("Wrote %s (version %s, sequence %d, key %s)" % [out, version, m.sequence, m.key_id])
	return 0
