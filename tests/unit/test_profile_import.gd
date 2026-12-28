## PKG2 (D12/D14, James 8162255336 and 8164558269): the beta imports towers from a standalone beta's
## profile, explicitly and safely. The rules tested here:
## - the source profile is only read: every file in it keeps its bytes, mode and time;
## - a verified snapshot of the beta data folder is taken before anything is copied;
## - an occupied slot (its save, backup or a half-written temp file) is never written: no
##   overwrite, ever; the player picks a free slot or skips;
## - each imported save is read back with the game's own loader, with the same bytes, people and
##   names as the source;
## - anything this build can't read (damaged, newer format) is shown and skipped;
## - settings are imported only when the beta has none;
## - a failure at any step leaves the beta folder as it was (apart from the snapshot).
## Synthetic towers in throwaway folders only; never a real save or profile.
## Created By Shane BlackbuRn
extends TestCase

var DIR := ProjectSettings.globalize_path(TestCase.scratch("pkg2_import"))
var SRC := DIR.path_join("RBSB-Tower")
var DST := DIR.path_join("RBSB-Tower-Beta")
var rules := GameRules.load_default()


func before_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)
	DirAccess.make_dir_recursive_absolute(SRC.path_join("saves"))
	DirAccess.make_dir_recursive_absolute(DST)


func after_each() -> void:
	OS.execute("chmod", ["-R", "u+w", DIR])
	TestCase.remove_tree(DIR)


## A small occupied tower with `names` given to its workers, saved to `slot` of `root`.
func _named_save(root: String, slot: int, names: Array) -> void:
	var state := TowerState.new(rules)
	for p: Array in [["lobby", 0, 0], ["lobby", 6, 0], ["lobby", 12, 0], ["office", 0, 1], ["office", 8, 1]]:
		check(state.build(p[0], p[1], p[2]).is_ok(), "fixture: build %s" % p[0])
	check(state.build("lift", 9, 0, 2).is_ok(), "fixture: lift")
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var ids: Array = sim.people.keys()
	ids.sort()
	var k := 0
	for pid: int in ids:
		if k < names.size() and sim.can_rename(sim.people[pid]):
			check_eq(sim.set_person_name(pid, names[k]), "", "fixture: name %s" % names[k])
			k += 1
	check_eq(k, names.size(), "fixture: everyone named")
	DirAccess.make_dir_recursive_absolute(root.path_join("saves"))
	check(SaveStore.new(rules, root.path_join("saves")).save_slot(slot, state, sim).ok, "fixture: saved")


func _put(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _tree(root: String) -> Dictionary:
	var out := {}
	var stack: Array[String] = [root]
	while not stack.is_empty():
		var d: String = stack.pop_back()
		for n: String in DirAccess.get_files_at(d):
			var p := d.path_join(n)
			var st: Array = []
			OS.execute("stat", ["-c", "%a %.9Y %s", p], st)
			out[p.trim_prefix(root)] = (st[0] as String).strip_edges() + " " + UpdaterIO.sha256_file(p)
		for n: String in DirAccess.get_directories_at(d):
			stack.append(d.path_join(n))
	return out


func _snapshots() -> PackedStringArray:
	var b := DST.path_join("backups")
	return DirAccess.get_directories_at(b) if DirAccess.dir_exists_absolute(b) else PackedStringArray()


func test_the_scan_lists_each_slot_with_what_makes_it_recognisable() -> void:
	_named_save(SRC, 1, ["Ross", "Sam"])
	_named_save(SRC, 3, [])
	var c := ProfileImport.new(rules).scan(SRC)
	check_eq(c.size(), 3, "three slots")
	check_eq(c[0].status, ProfileImport.READY, "slot 1 ready")
	check_eq(c[0].named, 2, "slot 1 has two names")
	check(c[0].people > 0, "slot 1 has people")
	check_eq(c[0].format, 10, "slot 1 format: the lowest that keeps names (the game writes the oldest format a tower needs)")
	check(c[0].summary.contains("2 named"), "summary shows the names: %s" % c[0].summary)
	check(c[0].summary.contains("Day "), "summary shows the game day: %s" % c[0].summary)
	check_eq(c[1].status, ProfileImport.EMPTY, "slot 2 empty")
	check_eq(c[2].status, ProfileImport.READY, "slot 3 ready")
	check_eq(c[2].named, 0, "slot 3 has no names")


func test_saves_this_build_cannot_read_are_shown_and_skipped() -> void:
	_put(SRC.path_join("saves/slot_1.rbsbsave"), "{\"format\":\"rbsb-tower-sa")
	_put(SRC.path_join("saves/slot_2.rbsbsave"),
			"{\"format\":\"rbsb-tower-save\",\"schema_version\":%d,\"state\":{}}" % (SaveCodec.SCHEMA_VERSION + 1))
	var imp := ProfileImport.new(rules)
	var c := imp.scan(SRC)
	check_eq(c[0].status, ProfileImport.UNREADABLE, "damaged save")
	check(c[0].summary != "", "says why")
	check_eq(c[1].status, ProfileImport.NEWER, "newer format")
	check(c[1].summary.contains("newer"), "says it is newer: %s" % c[1].summary)
	var before := _tree(DST)
	var r := imp.run(SRC, DST, {1: 1}, false)
	check(not r.ok, "an unreadable save is never imported")
	r = imp.run(SRC, DST, {2: 2}, false)
	check(not r.ok, "a newer save is never imported")
	check_eq(_tree(DST), before, "nothing changed in the beta folder")
	check_eq(_snapshots().size(), 0, "refused before the snapshot")


func test_a_damaged_save_with_a_good_backup_offers_the_backup() -> void:
	_named_save(SRC, 2, ["Michele"])
	var store := SaveStore.new(rules, SRC.path_join("saves"))
	DirAccess.copy_absolute(store.slot_path(2), store.backup_path(2))
	_put(store.slot_path(2), "garbage")
	var imp := ProfileImport.new(rules)
	var c := imp.scan(SRC)
	check_eq(c[1].status, ProfileImport.BACKUP, "backup offered")
	check(c[1].summary.contains("backup"), "says it is the backup: %s" % c[1].summary)
	var r := imp.run(SRC, DST, {2: 1}, false)
	check(r.ok, "imported from the backup: %s" % r.error)
	var got := SaveStore.new(rules, DST.path_join("saves")).load_slot(1)
	check(got.ok, "loads")
	check_eq(got.sim.find_people("Michele").size(), 1, "Michele is there")


func test_an_import_copies_the_exact_save_and_its_names_after_a_snapshot() -> void:
	_named_save(SRC, 1, ["Ross", "Sam"])
	_named_save(SRC, 3, ["Michele"])
	_put(SRC.path_join("settings.cfg"), "[display]\nfullscreen=true\n")
	var src_before := _tree(SRC)
	var r := ProfileImport.new(rules).run(SRC, DST, {1: 2, 3: 1}, true)
	check(r.ok, "import ok: %s" % r.error)
	check_eq(_snapshots().size(), 1, "one snapshot taken")
	check(r.snapshot != "" and SaveSnapshot.verify(r.snapshot).ok, "the snapshot verifies")
	var dst := SaveStore.new(rules, DST.path_join("saves"))
	check_eq(UpdaterIO.sha256_file(dst.slot_path(2)), UpdaterIO.sha256_file(SRC.path_join("saves/slot_1.rbsbsave")), "slot 1 -> 2 same bytes")
	check_eq(UpdaterIO.sha256_file(dst.slot_path(1)), UpdaterIO.sha256_file(SRC.path_join("saves/slot_3.rbsbsave")), "slot 3 -> 1 same bytes")
	var two := dst.load_slot(2)
	check(two.ok, "slot 2 loads")
	for n: String in ["Ross", "Sam"]:
		check_eq(two.sim.find_people(n).size(), 1, "%s found once" % n)
	check_eq(dst.load_slot(1).sim.find_people("Michele").size(), 1, "Michele found once")
	check(not FileAccess.file_exists(dst.slot_path(3)), "slot 3 untouched")
	check_eq(FileAccess.get_file_as_string(DST.path_join("settings.cfg")), "[display]\nfullscreen=true\n", "settings imported")
	check_eq(_tree(SRC), src_before, "the source profile is unchanged, byte for byte, mode and time")
	check_eq(r.imported.size(), 2, "two imported")
	for f: String in DirAccess.get_files_at(DST.path_join("saves")):
		check(not f.ends_with(".tmp"), "no temp file left: %s" % f)


func test_an_occupied_slot_is_never_written() -> void:
	_named_save(SRC, 1, ["Ross"])
	_named_save(DST, 1, ["Sam"])
	var store := SaveStore.new(rules, DST.path_join("saves"))
	_put(store.backup_path(2), "older save")
	_put(store.temp_path(3), "half a save")
	var imp := ProfileImport.new(rules)
	check_eq(imp.free_slots(DST), [] as Array[int], "no free slot: a save, a backup and a temp file each occupy one")
	var before := _tree(DST)
	for to: int in [1, 2, 3]:
		var r := imp.run(SRC, DST, {1: to}, false)
		check(not r.ok, "refused into occupied slot %d" % to)
		check(r.error.to_lower().contains("slot %d" % to), "names the slot: %s" % r.error)
	check_eq(_tree(DST), before, "nothing overwritten or added")
	check_eq(_snapshots().size(), 0, "refused before the snapshot")


func test_bad_choices_are_refused_before_anything_happens() -> void:
	_named_save(SRC, 1, ["Ross"])
	_named_save(SRC, 2, [])
	var imp := ProfileImport.new(rules)
	var before := _tree(DST)
	for choices: Dictionary in [{}, {1: 1, 2: 1}, {1: 4}, {1: 0}, {3: 1}, {4: 1}]:
		var r := imp.run(SRC, DST, choices, false)
		check(not r.ok, "refused: %s" % str(choices))
		check(r.error != "", "with a reason: %s" % str(choices))
	check(not imp.run(SRC, SRC, {1: 3}, false).ok, "the source folder is never the destination")
	check(not imp.run(DIR.path_join("missing"), DST, {1: 1}, false).ok, "a missing source folder")
	check_eq(_tree(DST), before, "nothing changed")


func test_settings_are_imported_only_when_the_beta_has_none() -> void:
	_named_save(SRC, 1, [])
	_put(SRC.path_join("settings.cfg"), "[a]\nb=1\n")
	_put(DST.path_join("settings.cfg"), "[a]\nb=2\n")
	var imp := ProfileImport.new(rules)
	check(not imp.settings_importable(SRC, DST), "the beta already has settings")
	var r := imp.run(SRC, DST, {1: 1}, true)
	check(not r.ok, "asking to import settings over existing ones is refused")
	check_eq(FileAccess.get_file_as_string(DST.path_join("settings.cfg")), "[a]\nb=2\n", "beta settings kept")
	r = imp.run(SRC, DST, {1: 1}, false)
	check(r.ok, "saves alone import: %s" % r.error)
	check_eq(FileAccess.get_file_as_string(DST.path_join("settings.cfg")), "[a]\nb=2\n", "beta settings still kept")


func test_a_failed_snapshot_copies_nothing() -> void:
	_named_save(SRC, 1, ["Ross"])
	var io := UpdaterIO.new()
	io.fake_free_bytes = 10
	var r := ProfileImport.new(rules).run(SRC, DST, {1: 1}, false, io)
	check(not r.ok, "low space refuses")
	check(r.error.contains("space"), "says why: %s" % r.error)
	check(not FileAccess.file_exists(DST.path_join("saves/slot_1.rbsbsave")), "nothing copied")


func test_a_failure_while_copying_leaves_no_partial_import() -> void:
	_named_save(SRC, 1, ["Ross"])
	_named_save(SRC, 2, ["Sam"])
	# Count the operations of a good run, then fail each one in turn after the snapshot.
	var probe := UpdaterIO.new()
	var probe_import := ProfileImport.new(rules)
	check(probe_import.run(SRC, DST, {1: 1, 2: 2}, false, probe).ok, "probe run")
	var total := probe.ops
	var snapshot_ops := probe_import.last_snapshot_ops
	check(total > snapshot_ops and snapshot_ops > 0, "the copy happens after the snapshot (%d of %d)" % [snapshot_ops, total])
	for n in range(snapshot_ops + 1, total + 1):
		OS.execute("chmod", ["-R", "u+w", DST])
		TestCase.remove_tree(DST)
		DirAccess.make_dir_recursive_absolute(DST)
		var io := UpdaterIO.new()
		io.fail_op = n
		var imp := ProfileImport.new(rules)
		var r := imp.run(SRC, DST, {1: 1, 2: 2}, false, io)
		var saves := DST.path_join("saves")
		var files := DirAccess.get_files_at(saves) if DirAccess.dir_exists_absolute(saves) else PackedStringArray()
		for f: String in files:
			check(not f.ends_with(".tmp"), "op %d: no temp file left (%s)" % [n, f])
			var got := SaveStore.new(rules, saves).load_slot(int(f.trim_prefix("slot_").to_int()))
			check(got.ok, "op %d: whatever is there is a complete save (%s)" % [n, f])
		if r.ok:
			check_eq(files.size(), 2, "op %d: success means both imported" % n)
		else:
			check(r.error != "", "op %d: says what failed" % n)
			check(r.imported.size() == files.size(), "op %d: reports exactly what was imported (%d)" % [n, files.size()])


func test_the_standalone_profile_is_found_beside_the_beta_folder() -> void:
	check_eq(ProfileImport.default_source("/home/s/.local/share/RBSB-Tower-Beta"), "/home/s/.local/share/RBSB-Tower",
			"the standalone betas' folder")
	check_eq(ProfileImport.default_source("/home/s/.local/share/RBSB-Tower"), "", "a standalone build has nothing to import")


## The game carries only the snapshot code from updater/ (SaveSnapshot and what it needs). Every
## other updater script stays out of the game's export, including any added later.
func test_only_the_snapshot_code_of_the_updater_is_exported_with_the_game() -> void:
	var cfg := FileAccess.get_file_as_string("res://export_presets.cfg")
	var line := ""
	for l: String in cfg.split("\n"):
		if l.begins_with("exclude_filter="):
			line = l
	var allowed := ["canonical_json.gd", "save_snapshot.gd", "updater_io.gd", "updater_result.gd"]
	for f: String in DirAccess.get_files_at("res://updater"):
		if not f.ends_with(".gd"):
			continue
		if allowed.has(f):
			check(not line.contains("updater/" + f), "%s is exported (the import's snapshot needs it)" % f)
		else:
			check(line.contains("updater/%s," % f) or line.contains("updater/%s\"" % f), "%s is excluded from the game" % f)
	check(not line.contains("updater/*"), "the exclusion lists files, so the four above are exported")
	# Nothing exported may use a class that is not: the game would fail to compile (found on the
	# installed package: SaveSnapshot used RsaKey for its digests).
	var excluded: PackedStringArray = []
	for f: String in DirAccess.get_files_at("res://updater"):
		if f.ends_with(".gd") and not allowed.has(f):
			var m := RegEx.create_from_string("(?m)^class_name\\s+(\\w+)").search(FileAccess.get_file_as_string("res://updater/" + f))
			if m != null:
				excluded.append(m.get_string(1))
	check(excluded.size() >= 10, "found the excluded classes: %s" % ", ".join(excluded))
	var exported: PackedStringArray = []
	for f: String in allowed:
		exported.append("res://updater/" + f)
	var stack: Array[String] = ["res://src"]
	while not stack.is_empty():
		var d: String = stack.pop_back()
		for f: String in DirAccess.get_files_at(d):
			if f.ends_with(".gd"):
				exported.append(d.path_join(f))
		for sub: String in DirAccess.get_directories_at(d):
			stack.append(d.path_join(sub))
	for path: String in exported:
		var text := FileAccess.get_file_as_string(path)
		for cls: String in excluded:
			check(RegEx.create_from_string("\\b%s\\b" % cls).search(text) == null, "%s does not use %s, which the game doesn't carry" % [path, cls])
