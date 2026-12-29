## PKG3 test helpers: real `.deb` files built with dpkg-deb, signed descriptions beside them (TEST
## keys from su1_fixtures, never a real key) and an installed-package folder with its trust file.
## Created By Shane BlackbuRn
extends RefCounted

const F := preload("res://tests/su1_fixtures.gd")
const READER_OK := "echo 'RBSB-CHECK-SAVE ok format=15 day=1 time=08:00'"


## A package of `version` in `dir`, holding a stand-in reader (a shell script) at the game's path.
static func deb(dir: String, version := "0.2.0~beta2", reader_body := READER_OK) -> String:
	var root := dir.path_join("build_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(root.path_join("DEBIAN"))
	DirAccess.make_dir_recursive_absolute(root.path_join("opt/rbsb-tower-beta"))
	var c := FileAccess.open(root.path_join("DEBIAN/control"), FileAccess.WRITE)
	c.store_string("Package: rbsb-tower-beta\nVersion: %s\nArchitecture: amd64\nMaintainer: Test <test@example.invalid>\nDescription: PKG3 test package\n" % version)
	c.close()
	var exe := root.path_join(DebUpdate.READER)
	var f := FileAccess.open(exe, FileAccess.WRITE)
	f.store_string("#!/bin/sh\n%s\n" % reader_body)
	f.close()
	SafeExec.execute("chmod", ["0755", exe])
	var out := dir.path_join("rbsb-tower-beta_%s_amd64.deb" % version)
	SafeExec.execute("dpkg-deb", ["--root-owner-group", "--build", root, out], [], true)
	SafeExec.execute("rm", ["-rf", "--", root])
	return out


## Writes `<deb>.manifest.json` and `.sig` beside the package, signed by test key `k`.
static func describe(path: String, n := 2, k := 0, notes := "") -> Dictionary:
	var version := "0.2.0~beta%d" % n
	var bytes := FileAccess.get_file_as_bytes(path)
	var m := {"manifest_version": 2, "kind": "deb", "product": "RBSB-Tower", "channel": "beta",
		"platform": "linux-x86_64", "package": "rbsb-tower-beta", "architecture": "amd64",
		"version": version, "sequence": n, "build_commit": "0123456789abcdef0123456789abcdef01234567",
		"key_id": F.key_id(F.key(k)), "notes": notes if notes != "" else "Test beta %d." % n,
		"deb": {"name": path.get_file(), "size": bytes.size(), "sha256": F.sha256(bytes)}}
	var canonical := F.canonical(m)
	var w := FileAccess.open(path + ".manifest.json", FileAccess.WRITE)
	w.store_buffer(canonical)
	w.close()
	w = FileAccess.open(path + ".manifest.json.sig", FileAccess.WRITE)
	w.store_buffer(F.sign_bytes(canonical, F.key(k)))
	w.close()
	return m


## An installed-package folder trusting test key 0 (or carrying no key).
static func install_dir(dir: String, with_trust := true) -> String:
	var d := dir.path_join("opt")
	DirAccess.make_dir_recursive_absolute(d.path_join("trust"))
	DirAccess.remove_absolute(d.path_join(DebUpdate.TRUST_FILE))
	if with_trust:
		var w := FileAccess.open(d.path_join(DebUpdate.TRUST_FILE), FileAccess.WRITE)
		w.store_buffer((TrustState.bootstrap(F.pem(F.key(0))).value as TrustState).to_bytes())
		w.close()
	return d
