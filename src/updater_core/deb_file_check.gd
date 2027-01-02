## PKG3 (SAFE-UPDATES-DESIGN §23.7f): checks a beta `.deb`, as the player, against its verified
## description (DebManifest) before anything is handed to the package system. In order:
## 1. the signed version is newer than the installed one (the package system's order; downgrades
##    are only possible by hand);
## 2. the path is a regular file, not a link;
## 3. its name, size and SHA-256 are the signed ones;
## 4. the package says, inside, what its description says: name, architecture and version.
## External tools are called with argument lists, never through a shell. Nothing is changed.
## The root helper repeats these checks on its own copy (§23.7f step 4).
## Created By Shane BlackbuRn
class_name DebFileCheck
extends RefCounted

const CHUNK := 1024 * 1024


## `manifest` is a verified description (ManifestVerifier.verify_deb's value). `installed` is the
## installed package version ("" when none is installed).
static func check(path: String, manifest: Dictionary, installed: String) -> UpdaterResult:
	var version: String = manifest.version
	if not newer(version, installed):
		return UpdaterResult.failure("not_newer",
				"Version %s is not newer than the installed %s. Older versions can only be installed by hand." % [version, installed])
	var kind := _file_kind(path)
	if kind == "":
		return UpdaterResult.failure("unreadable", "The package file could not be found or read.")
	if not kind.begins_with("regular"):
		return UpdaterResult.failure("not_regular", "The package must be an ordinary file, not a %s." % kind)
	if path.get_file() != manifest.deb.name:
		return UpdaterResult.failure("name_mismatch",
				"This is not the file the description names (%s)." % manifest.deb.name)
	var size := _size(path)
	if size != manifest.deb.size:
		return UpdaterResult.failure("size_mismatch",
				"The package is %d bytes; its description says %d. It may be damaged or incomplete." % [size, manifest.deb.size])
	var digest := sha256_file(path)
	if digest != manifest.deb.sha256:
		return UpdaterResult.failure("hash_mismatch", "The package's SHA-256 is not the signed one. It may be damaged or altered.")
	var fields := control_fields(path)
	if fields.is_empty():
		return UpdaterResult.failure("not_a_package", "The file is not a Debian package that can be read.")
	for f: Array in [["Package", DebManifest.PACKAGE, "wrong_package"], ["Architecture", DebManifest.ARCHITECTURE, "wrong_architecture"],
			["Version", version, "wrong_version"]]:
		if fields.get(f[0], "") != f[1]:
			return UpdaterResult.failure(f[2], "The package says %s is '%s'; its description says '%s'." % [f[0], fields.get(f[0], ""), f[1]])
	return UpdaterResult.success({"path": path, "version": version, "sha256": digest})


## Whether package version `a` is newer than `b` by dpkg's own order ("" = nothing installed).
## Refuses (false) if dpkg cannot answer.
static func newer(a: String, b: String) -> bool:
	if DebManifest.beta_number(a) < 1 and not _plain_version(a):
		return false
	if b == "":
		return true
	if DebManifest.beta_number(b) < 1 and not _plain_version(b):
		return false
	return SafeExec.execute("dpkg", ["--compare-versions", a, "gt", b]) == 0


## Package, Architecture and Version as `dpkg-deb -f` reads them, or {} if it can't.
static func control_fields(path: String) -> Dictionary:
	var out: Array = []
	if SafeExec.execute("dpkg-deb", ["-f", "--", path, "Package", "Architecture", "Version"], out, true) != 0 or out.is_empty():
		return {}
	var fields := {}
	for line: String in (out[0] as String).split("\n", false):
		var at := line.find(": ")
		if at > 0:
			fields[line.substr(0, at)] = line.substr(at + 2).strip_edges()
	return fields


static func sha256_file(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	while not f.eof_reached():
		var chunk := f.get_buffer(CHUNK)
		if chunk.is_empty():
			break
		ctx.update(chunk)
	return ctx.finish().hex_encode()


## "regular file", "regular empty file", "symbolic link", "directory", ... ("" if missing).
static func _file_kind(path: String) -> String:
	var out: Array = []
	if SafeExec.execute("stat", ["-c", "%F", "--", path], out, true) != 0 or out.is_empty():
		return ""
	return (out[0] as String).strip_edges()


static func _size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f != null else -1


static func _plain_version(v: String) -> bool:
	return v.length() <= 32 and RegEx.create_from_string("^[0-9]+\\.[0-9]+\\.[0-9]+$").search(v) != null
