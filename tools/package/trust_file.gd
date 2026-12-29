## PKG3: writes the trusted-release-keys file shipped read-only in the package
## (/opt/rbsb-tower-beta/trust/trust.json), from one public key, in the updater's own format.
##   godot --headless --path . --script res://tools/package/trust_file.gd -- PUBLIC.pem OUT.json
## Only public keys ever go in; never a private key. Exit codes: 0 written, 1 refused, 2 usage.
## Created By Shane BlackbuRn
extends SceneTree


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() != 2:
		printerr("usage: -- PUBLIC.pem OUT.json")
		quit(2)
		return
	var pem := FileAccess.get_file_as_string(a[0])
	if pem.contains("PRIVATE KEY"):
		printerr("refused: that is a private key; only public keys go into the package")
		quit(1)
		return
	var t := TrustState.bootstrap(pem)
	if not t.ok:
		printerr("refused: %s" % t.error)
		quit(1)
		return
	var w := FileAccess.open(a[1], FileAccess.WRITE)
	if w == null:
		printerr("refused: cannot write %s" % a[1])
		quit(1)
		return
	w.store_buffer((t.value as TrustState).to_bytes())
	w.close()
	print("Wrote %s (key %s)" % [a[1], (t.value as TrustState).usable_keys()[0].key_id])
	quit(0)
