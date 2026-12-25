## Verifies a signed update and stages it into a throwaway folder, exactly as the updater will
## (signature and trust, then the strict archive reader). Test tooling for SU1.
## Usage: ... --script res://tools/su1/verify_update.gd -- MANIFEST SIG ARCHIVE TRUST_PUBLIC.pem STAGING_PARENT
## Prints "STAGED <folder>" or "REFUSED (<code>): <reason>". Exit 0 or 1.
## Created By Shane BlackbuRn
extends SceneTree


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() != 5:
		printerr("usage: MANIFEST SIG ARCHIVE TRUST_PUBLIC.pem STAGING_PARENT")
		quit(2)
		return
	var t := TrustState.bootstrap(FileAccess.get_file_as_string(a[3]))
	if not t.ok:
		print("REFUSED (%s): %s" % [t.code, t.error])
		quit(1)
		return
	var trust: TrustState = t.value
	var v := ManifestVerifier.verify(FileAccess.get_file_as_bytes(a[0]), FileAccess.get_file_as_bytes(a[1]), trust)
	if not v.ok:
		print("REFUSED (%s): %s" % [v.code, v.error])
		quit(1)
		return
	var accepted := trust.accept_for_staging(v)
	if not accepted.ok:
		print("REFUSED (%s): %s" % [accepted.code, accepted.error])
		quit(1)
		return
	var r := UstarReader.extract(a[2], v.value, a[4])
	if not r.ok:
		print("REFUSED (%s): %s" % [r.code, r.error])
		quit(1)
		return
	print("STAGED %s" % r.value)
	quit(0)
