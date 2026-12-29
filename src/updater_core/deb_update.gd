## PKG3c (SAFE-UPDATES-DESIGN §23.7f): Install from file, as the game runs it. The game itself never
## runs as root; it hands a verified package to the reviewed root helper through polkit (D10).
##
##   load_trust(install_dir)  the release keys shipped read-only in the package (none: not set up)
##   check(deb, trust, installed)
##       the signed description beside the package (`<deb>.manifest.json` and `.sig`) verifies,
##       and the package is the one it describes and newer than the installed one (DebFileCheck);
##   install(plan, unsaved, data_root), in this order, each step stopping all later ones:
##       1. save gate: unsaved changes -> "Save first";
##       2. the description and package are checked again (nothing changed since `check`);
##       3. a verified snapshot of the beta data folder (SaveSnapshot), kept afterwards;
##       4. the new build, unpacked as the player into a private folder inside the data folder and
##          never installed, must read every slot with its own reader (SaveClassifier); the
##          unpacked copy is removed afterwards;
##       5. `pkexec <helper> <deb> <description> <signature>`: the helper checks everything again,
##          as root, on its own copies, and runs apt-get;
##       6. the package system must report the signed version.
## External commands go through `runner` (cmd, args) -> {"code", "output"}, so tests need neither
## root nor a desktop. Cancelled, refused or failed: the installed game and the saves are unchanged.
## Created By Shane BlackbuRn
class_name DebUpdate
extends RefCounted

const TRUST_FILE := "trust/trust.json"
const HELPER := "/usr/libexec/rbsb-tower-beta/install-update"
const LAUNCHER := "/usr/games/rbsb-tower-beta"
const READER := "opt/rbsb-tower-beta/RBSB-Tower.x86_64"
const MAX_SIGNATURE_READ := 4096
const READER_TIMEOUT_S := 60
## The reader decides what it can open; this only skips reading headers no build could declare.
const ANY_FORMAT := 1000000

var io: UpdaterIO
var runner: Callable


func _init(p_io: UpdaterIO = null, p_runner: Callable = Callable()) -> void:
	io = p_io if p_io != null else UpdaterIO.new()
	runner = p_runner if p_runner.is_valid() else DebUpdate.run_command


static func run_command(cmd: String, args: PackedStringArray) -> Dictionary:
	var out: Array = []
	var code := SafeExec.execute(cmd, args, out, true)
	return {"code": code, "output": (out[0] as String) if not out.is_empty() else ""}


## The trusted release keys of the installed package. Without them Install from file is not set up.
static func load_trust(install_dir: String) -> UpdaterResult:
	var path := install_dir.path_join(TRUST_FILE)
	if not FileAccess.file_exists(path):
		return UpdaterResult.failure("not_set_up",
				"Not set up yet: this build has no release key, so it cannot check an update file.")
	if FileAccess.get_size(path) > TrustState.MAX_FILE_BYTES:
		return UpdaterResult.failure("bad_trust", "This build's release key file is too large to be genuine.")
	var t := TrustState.from_bytes(FileAccess.get_file_as_bytes(path))
	if not t.ok or (t.value as TrustState).usable_keys().is_empty():
		return UpdaterResult.failure("bad_trust", "This build's release key file is damaged: %s" % (t.error if not t.ok else "no usable key"))
	return t


## Checks a chosen package against the signed description beside it. Changes nothing.
func check(deb: String, trust: TrustState, installed: String) -> UpdaterResult:
	var manifest_path := deb + ".manifest.json"
	var sig_path := manifest_path + ".sig"
	if not FileAccess.file_exists(manifest_path):
		return UpdaterResult.failure("no_description",
				"The update's description (%s) is not beside the package. Keep the three files together." % manifest_path.get_file())
	if not FileAccess.file_exists(sig_path):
		return UpdaterResult.failure("no_signature",
				"The update's signature (%s) is not beside the package. Keep the three files together." % sig_path.get_file())
	if io.kind_of(manifest_path) != "file" or io.kind_of(sig_path) != "file":
		return UpdaterResult.failure("not_regular", "The description and signature must be ordinary files, not links.")
	if FileAccess.get_size(manifest_path) > ManifestVerifier.MAX_MANIFEST_BYTES:
		return UpdaterResult.failure("manifest_too_large", "The update description is larger than 64 KiB.")
	var bytes := FileAccess.get_file_as_bytes(manifest_path)
	var sig := _read_capped(sig_path, MAX_SIGNATURE_READ)
	var v := ManifestVerifier.verify_deb(bytes, sig, trust)
	if not v.ok:
		return v
	var f := DebFileCheck.check(deb, v.value, installed)
	if not f.ok:
		return f
	return UpdaterResult.success({"manifest": v.value, "deb_path": deb, "manifest_path": manifest_path,
		"signature_path": sig_path, "manifest_sha256": v.info.manifest_sha256, "installed": installed, "trust": trust})


func install(plan: Dictionary, unsaved: bool, data_root: String) -> UpdaterResult:
	if unsaved:
		return UpdaterResult.failure("save_first",
				"Save first: the open tower has unsaved changes. Save it (or go back to the main menu), then install the update.")
	var again := check(plan.deb_path, plan.trust, plan.installed)
	if not again.ok:
		return again
	if again.value.manifest_sha256 != plan.manifest_sha256:
		return UpdaterResult.failure("description_changed", "The update's description changed after it was checked. Choose the file again.")
	var m: Dictionary = plan.manifest
	var backups := data_root.path_join("backups")
	if not DirAccess.dir_exists_absolute(backups) and DirAccess.make_dir_recursive_absolute(backups) != OK:
		return UpdaterResult.failure("snapshot_failed", "The backups folder could not be made; nothing was installed.")
	var current := str(ProjectSettings.get_setting("application/config/version", "unknown"))
	var snap := SaveSnapshot.take(io, data_root, backups, "pre-update", int(m.sequence), current, "install-update")
	if not snap.ok:
		return UpdaterResult.failure("snapshot_failed", "No backup of the saves could be made, so nothing was installed: %s" % snap.error)
	var kept := {"snapshot": snap.value}
	var read := _reader_check(plan.deb_path, data_root)
	if not read.ok:
		read.info = kept
		return read
	var hand := _hand_off(plan)
	if not hand.ok:
		hand.info = kept
		return hand
	var confirm := _confirm(m.version)
	if not confirm.ok:
		confirm.info = kept
		return confirm
	return UpdaterResult.success({"version": m.version, "snapshot": snap.value}, kept)


## Unpacks the new build as the player and has its own reader classify every slot.
func _reader_check(deb: String, data_root: String) -> UpdaterResult:
	var work := data_root.path_join("update-check")
	if UpdaterIO.exists_any(work) and io.remove_tree(work) != OK:
		return UpdaterResult.failure("io_failed", "An old check folder (%s) could not be removed." % work)
	if io.mkdir_private(work) != OK:
		return UpdaterResult.failure("io_failed", "A private folder for checking the new build could not be made.")
	var result := _read_slots(deb, work, data_root)
	if io.remove_tree(work) != OK and result.ok:
		return UpdaterResult.failure("io_failed", "The unpacked new build (%s) could not be removed; nothing was installed." % work)
	return result


func _read_slots(deb: String, work: String, data_root: String) -> UpdaterResult:
	var root := work.path_join("build")
	var x := runner_free_execute("dpkg-deb", ["-x", "--", deb, root])
	if x != 0:
		return UpdaterResult.failure("unpack_failed", "The new build could not be unpacked to check it (dpkg-deb exit %d)." % x)
	var exe := root.path_join(READER)
	if io.kind_of(exe) != "file":
		return UpdaterResult.failure("no_reader", "The package does not contain the game, so its save reader cannot be checked.")
	var problems: PackedStringArray = []
	for slot: int in SaveSnapshot.SLOTS:
		var file := data_root.path_join("saves/slot_%d%s" % [slot, SaveStore.EXTENSION])
		var c := SaveClassifier.classify(io, PackedStringArray([exe]), "check-save", file, ANY_FORMAT, work, READER_TIMEOUT_S)
		if not c.ok:
			problems.append("slot %d: %s" % [slot, c.error])
		elif not (c.value.status in ["missing", "empty", "openable"]):
			problems.append("slot %d: %s" % [slot, c.value.get("reason", c.value.status)])
	if not problems.is_empty():
		return UpdaterResult.failure("save_unreadable",
				"The new version could not read every save, so nothing was installed:\n%s" % "\n".join(problems))
	return UpdaterResult.success()


## dpkg-deb runs as the player, directly (never through the injected runner, which stands for the
## commands that reach outside the player's own files).
static func runner_free_execute(cmd: String, args: PackedStringArray) -> int:
	return SafeExec.execute(cmd, args, [], true)


func _hand_off(plan: Dictionary) -> UpdaterResult:
	var r: Dictionary = runner.call("pkexec", PackedStringArray([HELPER, plan.deb_path, plan.manifest_path, plan.signature_path]))
	var said := str(r.get("output", "")).strip_edges()
	match int(r.get("code", -1)):
		0:
			return UpdaterResult.success()
		126, 127:
			return UpdaterResult.failure("cancelled",
					"The administrator password was not given, so nothing was installed. The installed game and saves are unchanged.")
		3:
			return UpdaterResult.failure("helper_refused",
					"The installer refused the update; the installed game and saves are unchanged.\n%s" % said)
		4:
			return UpdaterResult.failure("apt_failed",
					"The package system could not install the update; the installed game and saves are unchanged.\n%s" % said)
	return UpdaterResult.failure("install_failed", "The installer stopped unexpectedly (exit %d).\n%s" % [int(r.get("code", -1)), said])


## The package version the package system reports as installed ("" if none).
func installed_version() -> String:
	var r: Dictionary = runner.call("dpkg-query", PackedStringArray(["-W", "-f", "${Status}|${Version}", DebManifest.PACKAGE]))
	var out := str(r.get("output", "")).strip_edges()
	if int(r.get("code", -1)) != 0 or not out.begins_with("install ok installed|"):
		return ""
	return out.get_slice("|", 1)


func _confirm(version: String) -> UpdaterResult:
	var installed := installed_version()
	if installed != version:
		return UpdaterResult.failure("not_confirmed",
				"The package system reports version '%s', not %s. Check with your package manager before restarting." % [installed, version])
	return UpdaterResult.success()


static func _read_capped(path: String, limit: int) -> PackedByteArray:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return PackedByteArray()
	return f.get_buffer(mini(limit, f.get_length()))
