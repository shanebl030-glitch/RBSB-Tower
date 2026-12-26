## Journaled update transactions on a sandbox install root (SAFE-UPDATES-DESIGN §4.2, §8; SU2a).
##
## Layout under the root: trust/trust.json, state/journal/, state/staging/, versions/.
## Every transaction recovers any earlier one first. Refusals change nothing. A failure before
## commit is undone, exactly as a crash would be. `info.committed` says which side a failure fell
## on.
## Created By Shane BlackbuRn
class_name UpdateTransactions
extends RefCounted

const TRUST := "trust/trust.json"
const JOURNAL := "state/journal"
const STAGING := "state/staging"
const VERSIONS := "versions"


## A sandbox root for the tests and tools (the real bootstrap is SU4).
static func create_root(root: String, trust_bytes: PackedByteArray) -> UpdaterResult:
	var io := UpdaterIO.new()
	for d: String in ["", "trust", "state", JOURNAL, STAGING, VERSIONS]:
		var p := root.path_join(d)
		if not DirAccess.dir_exists_absolute(p) and (io.mkdir_private(p) if d != "" else DirAccess.make_dir_recursive_absolute(p)) != OK:
			return UpdaterResult.failure("create_failed", "Could not create %s." % p)
	if io.write_new(root.path_join(TRUST), trust_bytes) != OK or io.sync([root.path_join(TRUST), root.path_join("trust")]) != OK:
		return UpdaterResult.failure("create_failed", "Could not write the trust file.")
	return UpdaterResult.success(root)


static func recover(io: UpdaterIO, root: String) -> UpdaterResult:
	return Journal.recover(io, root.path_join(JOURNAL), PackedStringArray([root]))


static func version_dir(root: String, sequence: int, manifest_sha256: String) -> String:
	return root.path_join(VERSIONS).path_join("%d-%s" % [sequence, manifest_sha256.substr(0, 16)])


static func _trust(root: String) -> UpdaterResult:
	return TrustState.from_bytes(FileAccess.get_file_as_bytes(root.path_join(TRUST)))


## Verifies a signed release, accepts it for staging (raising the floor), extracts it with the
## strict reader and places it as a read-only version folder: one transaction.
## - A retry of the staged release only re-verifies its folder.
## - A removed or cancelled exact release is staged again (reactivation).
## - A rotation is applied only when its release is first accepted.
static func stage_release(io: UpdaterIO, root: String, manifest_bytes: PackedByteArray, signature: PackedByteArray,
		archive_path: String) -> UpdaterResult:
	var rec := recover(io, root)
	if not rec.ok:
		return rec
	var t := _trust(root)
	if not t.ok:
		return t
	var trust: TrustState = t.value
	var v := ManifestVerifier.verify(manifest_bytes, signature, trust)
	if not v.ok:
		return v
	var next: TrustState = TrustState.from_bytes(trust.to_bytes()).value
	var acc := next.accept_for_staging(v)
	if not acc.ok:
		return acc
	var m: Dictionary = v.value
	var vdir := version_dir(root, m.sequence, v.info.manifest_sha256)
	if acc.info.get("already_staged", false):
		if UstarReader.verify_staged(vdir, m).ok:
			return UpdaterResult.success(vdir, acc.info)
		return UpdaterResult.failure("staged_files_changed",
				"The staged copy of this release no longer matches its signed description. Cancel it and stage it again.")
	var j := Journal.new(io, root.path_join(JOURNAL), PackedStringArray([root]))
	var name := "staging-" + Crypto.new().generate_random_bytes(8).hex_encode()
	var e := j.begin("stage")
	var mp := j.payload(manifest_bytes) if e == OK else ""
	if e == OK and mp == "":
		e = ERR_FILE_CANT_WRITE
	if e == OK:
		e = j.trust_write(root.path_join(TRUST), next.to_bytes())
	if e == OK:
		e = j.run("stage-verified", {"archive": ProjectSettings.globalize_path(archive_path), "manifest": mp,
				"name": name, "parent": root.path_join(STAGING)})
	if e == OK:
		e = j.run("place-version", {"from": root.path_join(STAGING).path_join(name), "manifest": mp, "to": vdir})
	if e == OK:
		e = j.commit()
	if e == OK:
		e = j.finish()
	if e != OK:
		return _failed(io, root, j, e, "The release could not be staged")
	return UpdaterResult.success(vdir, acc.info)


## Cancels a staged release: the record becomes `cancelled` (the floor and any rotation stay) and
## its version folder is removed after commit.
static func cancel_release(io: UpdaterIO, root: String, sequence: int, manifest_sha256: String, archive_sha256: String) -> UpdaterResult:
	var rec := recover(io, root)
	if not rec.ok:
		return rec
	var t := _trust(root)
	if not t.ok:
		return t
	var next: TrustState = t.value
	var c := next.cancel(sequence, manifest_sha256, archive_sha256)
	if not c.ok:
		return c
	var vdir := version_dir(root, sequence, manifest_sha256)
	var gone := root.path_join(STAGING).path_join("cancelled-" + Crypto.new().generate_random_bytes(8).hex_encode())
	var j := Journal.new(io, root.path_join(JOURNAL), PackedStringArray([root]))
	var e := j.begin("cancel")
	if e == OK:
		e = j.trust_write(root.path_join(TRUST), next.to_bytes())
	if e == OK and UpdaterIO.exists_any(vdir):
		e = j.run("move-dir", {"from": vdir, "mode": FileAccess.get_unix_permissions(vdir), "to": gone})
	# The clean-up is part of the commit record, so recovery removes the folder even after a crash
	# right after the commit (James 8077064547 point 1).
	if e == OK:
		e = j.commit(PackedStringArray([gone]))
	if e == OK:
		e = j.finish()
	if e != OK:
		return _failed(io, root, j, e, "The release could not be cancelled")
	return UpdaterResult.success()


## §8.6: replaces the folder `dest` with `files` (name -> bytes).
## 1. Stage a private copy beside it.
## 2. Set the old folder aside under a unique name (no-replace).
## 3. Place the copy (no-replace) and verify it.
## Journaled in `journal_dir`.
static func replace_folder(io: UpdaterIO, journal_dir: String, dest: String, files: Dictionary, aside_parent: String,
		aside_name: String = "") -> UpdaterResult:
	var roots := PackedStringArray([dest.get_base_dir(), aside_parent])
	var rec := Journal.recover(io, journal_dir, roots)
	if not rec.ok:
		return rec
	if UpdaterIO.is_link(dest) or FileAccess.file_exists(dest):
		return UpdaterResult.failure("bad_destination", "The destination is a file or a link, not a folder; nothing was changed.")
	if UpdaterIO.is_link(aside_parent) or not DirAccess.dir_exists_absolute(aside_parent):
		return UpdaterResult.failure("bad_destination", "The set-aside folder is missing or a link.")
	# Set-aside and placing are renames, so the destination's folder and the set-aside folder must
	# be on one filesystem: never a copy-and-delete (James 8077064547 point 3).
	if io.device_of(dest.get_base_dir()) == "" or io.device_of(dest.get_base_dir()) != io.device_of(aside_parent):
		return UpdaterResult.failure("different_filesystem",
				"The set-aside folder is on a different filesystem from the destination; nothing was changed.")
	var shas := {}
	for n: String in files:
		if not UpdateManifest.is_name(n, 96):
			return UpdaterResult.failure("bad_destination", "Invalid file name '%s'." % n)
		shas[n] = RsaKey.sha256_hex(files[n])
	var name := aside_name if aside_name != "" else _aside_name(aside_parent)
	var aside := aside_parent.path_join(name)
	if UpdaterIO.exists_any(aside):
		return UpdaterResult.failure("set_aside_exists", "The set-aside name is already taken; nothing was changed.")
	var staging := dest.get_base_dir().path_join("rbsb-staging-" + Crypto.new().generate_random_bytes(8).hex_encode())
	var j := Journal.new(io, journal_dir, roots)
	var e := j.begin("replace")
	var payload := j.payload_files(files) if e == OK else ""
	if e == OK and payload == "":
		e = ERR_FILE_CANT_WRITE
	if e == OK:
		e = j.run("stage-copy", {"files": shas, "payload": payload, "staging": staging})
	if e == OK and UpdaterIO.exists_any(dest):
		e = j.run("set-aside", {"aside": aside, "dest": dest, "mode": FileAccess.get_unix_permissions(dest)})
	if e == OK:
		e = j.run("place", {"dest": dest, "files": shas, "staging": staging})
	if e == OK:
		e = j.commit()
	if e == OK:
		e = j.finish()
	if e != OK:
		var r := _failed_dir(io, journal_dir, roots, j, e, "The folder could not be replaced")
		return r
	return UpdaterResult.success(aside if UpdaterIO.exists_any(aside) else "")


## One journaled replacement of a trust file (used by the tests to drive the failure reporting).
static func journaled_trust_write(io: UpdaterIO, jdir: String, roots: PackedStringArray, path: String, bytes: PackedByteArray) -> UpdaterResult:
	var rec := Journal.recover(io, jdir, roots)
	if not rec.ok:
		return rec
	var j := Journal.new(io, jdir, roots)
	var e := j.begin("trust")
	if e == OK:
		e = j.trust_write(path, bytes)
	if e == OK:
		e = j.commit()
	if e == OK:
		e = j.finish()
	if e != OK:
		return _failed_dir(io, jdir, roots, j, e, "The trust file could not be written")
	return UpdaterResult.success()


static func _aside_name(parent: String) -> String:
	var t := Time.get_datetime_dict_from_system(true)
	return "%04d%02d%02dT%02d%02d%02dZ-%d-%s" % [t.year, t.month, t.day, t.hour, t.minute, t.second,
			DirAccess.get_directories_at(parent).size() + 1, Crypto.new().generate_random_bytes(4).hex_encode()]


static func _failed(io: UpdaterIO, root: String, j: Journal, e: Error, what: String) -> UpdaterResult:
	return _failed_dir(io, root.path_join(JOURNAL), PackedStringArray([root]), j, e, what)


## Reports a failed transaction accurately (James 8077064547 point 2):
## - recovery succeeded before commit: nothing was changed;
## - recovery completed a committed change: say so;
## - recovery could not run or did not finish: the state is unknown until it does, recovery runs
##   again before anything else, and nothing is started (`info.recovery_pending`).
static func _failed_dir(io: UpdaterIO, journal_dir: String, roots: PackedStringArray, j: Journal, e: Error, what: String) -> UpdaterResult:
	var code := JournalSteps.last_code if JournalSteps.last_code != "" else "io_failed"
	var why := JournalSteps.last_error if JournalSteps.last_error != "" else "%s (%s)." % [what, error_string(e)]
	var pending := io.killed
	var rec_error := ""
	if not io.killed:
		var r := Journal.recover(io, journal_dir, roots)
		pending = not r.ok
		rec_error = r.error
	var committed := j.committed
	var preserved := Array(JournalSteps.preserved)
	if pending:
		why += " The update journal could not be recovered yet%s; recovery runs again before anything else, and nothing will be started until it completes." \
				% (" (" + rec_error + ")" if rec_error != "" else "")
	elif committed:
		why += " The change had been committed and recovery completed it."
	else:
		why += " Nothing was changed."
	if not preserved.is_empty():
		why += " Left in place because this transaction did not make them (even where the content is identical): %s." \
				% ", ".join(preserved.map(func(x: String) -> String: return x.get_file()))
	var out := UpdaterResult.failure(code, why)
	out.info = {"committed": committed, "preserved": preserved, "recovery_pending": pending}
	return out
