## Writes the (unsigned) update manifest for a packaged folder and its ustar archive
## (SAFE-UPDATES-DESIGN §5.2). Called by tools/package.sh when RBSB_UPDATE_SEQUENCE and
## RBSB_UPDATE_KEY_ID are set. The result is canonical JSON and is checked against the schema
## before it is written.
## Usage: ... --script res://tools/su1/make_manifest.gd -- --dir PKG --archive A.tar.gz
##        --sequence N --key-id HEX --commit HEX40 --version V --out rbsb-update.json
## Created By Shane BlackbuRn
extends SceneTree


func _init() -> void:
	var opts := {}
	var a := OS.get_cmdline_user_args()
	for i in range(0, a.size() - 1, 2):
		opts[a[i].trim_prefix("--")] = a[i + 1]
	for k: String in ["dir", "archive", "sequence", "key-id", "commit", "version", "out"]:
		if not opts.has(k):
			printerr("missing --%s" % k)
			quit(2)
			return
	quit(_make(opts))


func _make(o: Dictionary) -> int:
	var dir: String = o.dir
	var names := DirAccess.get_files_at(dir)
	if not DirAccess.get_directories_at(dir).is_empty():
		printerr("refused: %s contains folders; update packages are flat" % dir)
		return 1
	var sorted: Array = Array(names)
	sorted.sort()
	var files := []
	for n: String in sorted:
		var p := dir.path_join(n)
		var bytes := FileAccess.get_file_as_bytes(p)
		var exec := (FileAccess.get_unix_permissions(p) & 64) != 0
		files.append({"bytes": bytes.size(), "mode": "0755" if exec else "0644", "path": n, "sha256": RsaKey.sha256_hex(bytes)})
	var archive := FileAccess.get_file_as_bytes(o.archive)
	var payload := 0
	var sizes := []
	for f: Dictionary in files:
		payload += f.bytes
		sizes.append(f.bytes)
	var reads := {}
	for v: int in SaveCodec.migrations.keys():
		reads[str(v)] = []
	reads[str(SaveCodec.SCHEMA_VERSION)] = []
	var m := {
		"archive": {"bytes": archive.size(), "entries": files.size() + 1, "name": (o.archive as String).get_file(),
				"payload_bytes": payload, "sha256": RsaKey.sha256_hex(archive), "tar_bytes": UpdateManifest.ustar_bytes(sizes)},
		"build_commit": o.commit, "channel": UpdateManifest.CHANNEL, "engine": UpdateManifest.ENGINE, "files": files,
		"key_id": o["key-id"], "manifest_version": UpdateManifest.VERSION,
		"notes": "RBSB-Tower %s beta (commit %s).\nCreated By Shane BlackbuRn" % [o.version, (o.commit as String).substr(0, 12)],
		"platform": UpdateManifest.PLATFORM, "product": UpdateManifest.PRODUCT,
		"saves": {"check_save_mode": false, "reads": reads, "writes": [SaveCodec.SCHEMA_VERSION]},
		"sequence": int(o.sequence), "top_dir": dir.get_file(), "version": o.version,
	}
	var valid := UpdateManifest.validate(m)
	if not valid.ok:
		printerr("refused: %s" % valid.error)
		return 1
	var text: String = CanonicalJson.encode(m).value
	var f := FileAccess.open(o.out, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	print("Manifest: %s (sequence %s, %d files, archive %s)" % [o.out, o.sequence, files.size(), RsaKey.sha256_hex(archive)])
	return 0
