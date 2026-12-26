## Executes a save plan (SavePlan) as one journaled transaction (SAFE-UPDATES-DESIGN §6.5, §8;
## SU2b-3, T9/T10).
##
## Order:
## 1. Recover any earlier journal and remove partial snapshots.
## 2. Check, before anything changes:
##    - the set-aside folder is a real folder on the data's filesystem (moves are renames, never
##      copies);
##    - every file to set aside is a regular file;
##    - every source to restore verifies against the snapshot's description;
##    - there is room for the copies.
## 3. Take a fresh pre-operation snapshot (SaveSnapshot). Any failure up to here changes nothing.
## 4. One journal transaction:
##    - make the set-aside folder `<UTC>-<seq>-from-<version>-<short digest>` (and its `saves/`);
##    - set every file aside (no-replace renames, keeping bytes, mode and times);
##    - restore every file from its source: a verified copy with the recorded original mode and
##      nanosecond time, renamed into a free destination (never over a file);
##    - commit.
## 5. Verify every restored file at its final path.
##
## A kill or a failure at any point leaves, after recovery, either the state before or the
## complete new state. Recovery runs at the next start (`recover`); the pre-operation snapshot
## holds the state before in any case. Nothing is deleted: set-aside folders and snapshots are
## never removed automatically (D5).
##
## Concurrent writers are kept out by the session lock (SU3). If one slips through, the steps
## still refuse to overwrite: a file changed since it was checked is not moved, and an occupied
## destination is not replaced.
## Created By Shane BlackbuRn
class_name SaveRestore
extends RefCounted

const SPACE_MARGIN := 1024 * 1024


## The plan request for SavePlan.build: classifies the slot files of the data root, the snapshot
## and the set-aside source with `classify` (path -> classification, as SaveClassifier gives).
static func plan_request(data_root: String, snapshot_dir: String, aside_source: String, classify: Callable,
		direction: String, snapshot_label: String, target: String) -> UpdaterResult:
	var cur := SaveSnapshot.protected_set(data_root)
	if not cur.ok:
		return cur
	var current := {}
	for rel: String in cur.value.files:
		current[rel] = classify.call(data_root.path_join(rel)) if cur.value.categories[rel] == "slot" else {}
	var snap := {}
	if snapshot_dir != "":
		var v := SaveSnapshot.verify(snapshot_dir)
		if not v.ok:
			return v
		for e: Dictionary in _description(snapshot_dir).files:
			snap[e.path] = classify.call(snapshot_dir.path_join("files").path_join(e.path)) if e.category == "slot" else {}
	var aside := {}
	if aside_source != "":
		var a := SaveSnapshot.protected_set(aside_source)
		if not a.ok:
			return a
		for rel: String in a.value.files:
			aside[rel] = classify.call(aside_source.path_join(rel)) if a.value.categories[rel] == "slot" else {}
	return UpdaterResult.success({"aside": aside, "current": current, "direction": direction, "snapshot": snap,
			"snapshot_label": snapshot_label, "target": target})


static func _description(snapshot_dir: String) -> Dictionary:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(snapshot_dir.path_join(SaveSnapshot.DESCRIPTION)))
	return d if typeof(d) == TYPE_DICTIONARY else {"files": []}


static func _roots(p: Dictionary) -> PackedStringArray:
	return PackedStringArray([p.data, p.backups, p.aside_parent])


## Recovers an interrupted restore and removes partial snapshots. Run before anything else.
static func recover(io: UpdaterIO, p: Dictionary) -> UpdaterResult:
	var r := Journal.recover(io, p.journal, _roots(p))
	if not r.ok:
		return r
	var c := SaveSnapshot.clean_partial(io, p.backups)
	return r if c.ok else c


## `ops`: SavePlan's operations. `p`: {data, snapshot, aside_source, backups, aside_parent, journal,
## version (being left), digest (its manifest digest), seq}.
## Success value: {aside_dir ("" if nothing was set aside), pre_snapshot, restored: [...], set_aside: [...]}.
static func execute(io: UpdaterIO, ops: Array, p: Dictionary) -> UpdaterResult:
	for k: String in ["data", "backups", "aside_parent", "journal"]:
		if typeof(p.get(k)) != TYPE_STRING or not Journal._clean_abs(p[k]):
			return UpdaterResult.failure("bad_request", "Invalid folder '%s'; nothing was changed." % k)
	if not RegEx.create_from_string("^[a-z0-9.+-]{1,40}$").search(str(p.get("version", ""))) \
			or not RegEx.create_from_string("^[0-9a-f]{8,64}$").search(str(p.get("digest", ""))) or typeof(p.get("seq")) != TYPE_INT:
		return UpdaterResult.failure("bad_request", "Invalid version, digest or sequence; nothing was changed.")
	var rec := recover(io, p)
	if not rec.ok:
		return rec
	if io.kind_of(p.aside_parent) != "dir" or io.kind_of(p.data) != "dir":
		return UpdaterResult.failure("bad_destination", "The data or set-aside folder is missing or not a real folder; nothing was changed.")
	if io.device_of(p.data) == "" or io.device_of(p.data) != io.device_of(p.aside_parent):
		return UpdaterResult.failure("different_filesystem",
				"The set-aside folder is on a different filesystem from the saves; nothing was changed.")
	# Resolve every operation before anything changes.
	var snap_meta := {}
	if str(p.get("snapshot", "")) != "":
		var v := SaveSnapshot.verify(p.snapshot)
		if not v.ok:
			return v
		for e: Dictionary in _description(p.snapshot).files:
			snap_meta[e.path] = e
	var asides: Array = []
	var restores: Array = []
	var restore_bytes := 0
	for op: Dictionary in ops:
		var rel: String = op.get("file", "")
		if not (rel == "settings.cfg" or RegEx.create_from_string("^saves/[^/]{1,200}$").search(rel) != null) or rel.contains(".."):
			return UpdaterResult.failure("bad_plan", "The plan names an unexpected file; nothing was changed.")
		match op.get("op"):
			"aside":
				var from: String = (p.data as String).path_join(rel)
				if io.kind_of(from) != "file":
					return UpdaterResult.failure("data_changed", "%s is no longer a regular file; the plan is out of date and nothing was changed." % rel)
				asides.append(rel)
			"restore":
				var src_rel: String = op.get("source_file", "")
				var source := ""
				var mode := -1
				var mtime := ""
				var sha := ""
				if op.get("from") == "snapshot" and snap_meta.has(src_rel):
					source = (p.snapshot as String).path_join("files").path_join(src_rel)
					var e: Dictionary = snap_meta[src_rel]
					mode = int(e.mode)
					mtime = e.mtime_ns
					sha = e.sha256
				elif op.get("from") == "aside" and str(p.get("aside_source", "")) != "" \
						and (p.aside_source as String).begins_with((p.aside_parent as String) + "/"):
					source = (p.aside_source as String).path_join(src_rel)
					var st := SaveSnapshot._stat(io, source)
					if st.is_empty():
						return UpdaterResult.failure("bad_plan", "The set-aside copy %s is missing; nothing was changed." % src_rel)
					mode = st.mode
					mtime = st.mtime_ns
					sha = UpdaterIO.sha256_file(source)
				if source == "" or io.kind_of(source) != "file" or UpdaterIO.sha256_file(source) != sha:
					return UpdaterResult.failure("backup_changed", "The backup copy of %s is missing or does not verify; nothing was changed." % src_rel)
				restore_bytes += FileAccess.get_size(source)
				restores.append({"dest": rel, "mode": mode, "mtime_ns": mtime, "sha": sha, "source": source})
			_:
				return UpdaterResult.failure("bad_plan", "The plan has an unknown operation; nothing was changed.")
	if io.free_bytes(p.data) < restore_bytes + SPACE_MARGIN:
		return UpdaterResult.failure("low_space", "There is not enough free space to restore the saves (%d bytes needed); nothing was changed." % (restore_bytes + SPACE_MARGIN))
	var snap := SaveSnapshot.take(io, p.data, p.backups, "pre-restore", p.seq, p.version, "restore")
	if not snap.ok:
		return snap
	var out := {"aside_dir": "", "pre_snapshot": snap.value, "restored": [], "set_aside": asides}
	if ops.is_empty():
		return UpdaterResult.success(out)
	# `<UTC>-<seq>-from-<version>-<digest8>`, or the first free `-2`, `-3`, ... after it: a folder
	# kept from an earlier attempt in the same second is never reused or nested into.
	var aside_base := (p.aside_parent as String).path_join("%s-%d-from-%s-%s" % [_utc(), p.seq, p.version, (p.digest as String).left(8)])
	var aside_dir := ""
	for k in range(1, 100):
		var candidate := aside_base if k == 1 else "%s-%d" % [aside_base, k]
		if not UpdaterIO.exists_any(candidate):
			aside_dir = candidate
			break
	if aside_dir == "":
		return UpdaterResult.failure("set_aside_exists", "Too many set-aside folders with that name exist; nothing was changed.")
	var roots := _roots(p)
	var j := Journal.new(io, p.journal, roots)
	var e := j.begin("restore")
	if e == OK and not asides.is_empty():
		e = j.run("make-dir", {"path": aside_dir})
		out.aside_dir = aside_dir
		var needs_saves := asides.any(func(r: String) -> bool: return r.begins_with("saves/"))
		if e == OK and needs_saves:
			e = j.run("make-dir", {"path": aside_dir.path_join("saves")})
	for rel: String in asides:
		if e != OK:
			break
		var from: String = (p.data as String).path_join(rel)
		e = j.run("aside-file", {"from": from, "sha": UpdaterIO.sha256_file(from), "to": aside_dir.path_join(rel)})
	for r: Dictionary in restores:
		if e != OK:
			break
		var dest: String = (p.data as String).path_join(r.dest)
		if UpdaterIO.exists_any(dest):
			JournalSteps._fail("destination_occupied", "%s is in the way of the restore; it was left as it is." % r.dest)
			e = ERR_ALREADY_EXISTS
			break
		var tag := Crypto.new().generate_random_bytes(8).hex_encode()
		e = j.run("restore-file", {"dest": dest, "marker": (p.journal as String).path_join("restore-%s.id" % tag), "mode": r.mode,
				"mtime_ns": r.mtime_ns, "sha": r.sha, "source": r.source, "staging": dest.get_base_dir().path_join(".rbsb-restore-" + tag)})
		if e == OK:
			out.restored.append(r.dest)
	if e == OK:
		e = j.commit()
	if e == OK:
		e = j.finish()
	if e != OK:
		return UpdateTransactions._failed_dir(io, p.journal, roots, j, e, "The saves could not be restored")
	for r: Dictionary in restores:
		if UpdaterIO.sha256_file((p.data as String).path_join(r.dest)) != r.sha:
			return UpdaterResult.failure("unexpected_state", "%s did not verify after the restore." % r.dest)
	return UpdaterResult.success(out)


static func _utc() -> String:
	var t := Time.get_datetime_dict_from_system(true)
	return "%04d%02d%02dT%02d%02d%02dZ" % [t.year, t.month, t.day, t.hour, t.minute, t.second]
