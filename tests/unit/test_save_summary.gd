## SaveSummary: the one-line, read-only description of a save file that the package's save
## scripts show before anything is copied (the game's own reader, so the day, time, balance and
## rooms match what Load shows). James 8061732211. Created By Shane BlackbuRn
extends TestCase

var DIR := TestCase.scratch("save_summary")


func before_each() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for f: String in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(f))


func _tower(rules: GameRules) -> Array:
	rules.starting_balance = 5_000_000
	var state := TowerState.new(rules)
	for b in [6, 12, 18]:
		check(state.build("lobby", b, 0).is_ok(), "lobby %d" % b)
	check(state.build("office", 8, 1).is_ok(), "office")
	check(state.build("lift", 18, 0, 2).is_ok(), "lift")
	var sim := TowerSim.new(state)
	sim.run(sim.day_start(2) + 9 * 3600 + 30 * 60 - state.clock.seconds)
	return [state, sim]


func _write(name: String, text: String) -> String:
	var path := DIR.path_join(name)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	return path


func test_a_valid_save_is_described_with_what_load_shows() -> void:
	var rules := shipped_rules()
	var t := _tower(rules)
	var state: TowerState = t[0]
	var sim: TowerSim = t[1]
	var path := _write("slot_1.rbsbsave", SaveCodec.encode(state, 1766600000, sim))
	var before := FileAccess.get_sha256(path)
	var line := SaveSummary.describe(path, rules)
	check(line.begins_with("slot_1.rbsbsave: OK"), "names the file and says it reads: %s" % line)
	check(line.contains(state.clock.label()), "game day and time: %s" % line)
	check(line.contains(Money.format(state.balance)), "balance: %s" % line)
	check(line.contains("%d rooms" % state.room_count()), "rooms: %s" % line)
	check(line.contains("%d people" % sim.people.size()), "people: %s" % line)
	check(line.contains("format %d" % SaveCodec.version_for(state, sim)), "file format: %s" % line)
	check(line.contains("saved "), "when it was saved: %s" % line)
	check_eq(FileAccess.get_sha256(path), before, "reading never changes the file")


func test_an_unreadable_or_damaged_save_says_so_and_is_left_alone() -> void:
	var rules := shipped_rules()
	var t := _tower(rules)
	var good := SaveCodec.encode(t[0], 1766600000, t[1])
	var bad := _write("slot_2.rbsbsave", good.replace("\"balance\"", "\"balanse\""))
	var before := FileAccess.get_sha256(bad)
	var line := SaveSummary.describe(bad, rules)
	check(line.begins_with("slot_2.rbsbsave: NOT READABLE"), "a damaged save is reported: %s" % line)
	check_eq(FileAccess.get_sha256(bad), before, "and not changed")
	var missing := SaveSummary.describe(DIR.path_join("slot_9.rbsbsave"), rules)
	check(missing.begins_with("slot_9.rbsbsave: NOT READABLE"), "a missing file is reported: %s" % missing)


func test_an_older_format_save_is_described_without_being_upgraded_on_disk() -> void:
	var rules := shipped_rules()
	var copy := _write("slot_3.rbsbsave", FileAccess.get_file_as_string("res://tests/fixtures/save_schema1_v0.1.0.json"))
	var before := FileAccess.get_sha256(copy)
	var line := SaveSummary.describe(copy, rules)
	check(line.begins_with("slot_3.rbsbsave: OK") and line.contains("format 1"), "a v0.1.0 save is read as format 1: %s" % line)
	check_eq(FileAccess.get_sha256(copy), before, "the file is never rewritten")


# --- SU2b-2: `--check-save=FILE`, the updater's machine-readable reader (SAFE-UPDATES-DESIGN §6.3)

func test_check_save_gives_one_machine_line_from_the_real_loader() -> void:
	var rules := shipped_rules()
	var t := _tower(rules)
	var state: TowerState = t[0]
	var path := _write("slot_1.rbsbsave", SaveCodec.encode(state, 1766600000, t[1]))
	var before := FileAccess.get_sha256(path)
	var line := SaveSummary.check_line(path, rules)
	check_eq(line, "RBSB-CHECK-SAVE ok format=%d day=%d time=%02d:%02d" % [SaveCodec.version_for(state, t[1]), state.clock.day(),
			state.clock.hour(), state.clock.minute()], "an openable save")
	check_eq(FileAccess.get_sha256(path), before, "never changes the file")
	var bad := _write("slot_2.rbsbsave", SaveCodec.encode(state, 1766600000, t[1]).replace("\"balance\"", "\"balanse\""))
	check(SaveSummary.check_line(bad, rules).begins_with("RBSB-CHECK-SAVE refused "), "a damaged save is refused with its reason")
	check(SaveSummary.check_line(DIR.path_join("none.rbsbsave"), rules).begins_with("RBSB-CHECK-SAVE refused "), "a missing file is refused")
	check(SaveSummary.check_line(_write("e.rbsbsave", ""), rules).begins_with("RBSB-CHECK-SAVE refused "), "an empty file is refused")
	var big := FileAccess.open(DIR.path_join("big.rbsbsave"), FileAccess.WRITE)
	big.store_buffer(PackedByteArray([123]))
	big.seek(SaveCodec.MAX_FILE_BYTES + 10)
	big.store_8(125)
	big.close()
	check(SaveSummary.check_line(DIR.path_join("big.rbsbsave"), rules).begins_with("RBSB-CHECK-SAVE refused "), "an oversized file is refused without being read")
	for l: String in [line, SaveSummary.check_line(bad, rules)]:
		check(not l.contains("\n") and l.to_ascii_buffer().get_string_from_ascii() == l, "one plain ASCII line: %s" % l)


## Owner report 8146982663: the read-only line says how many people in the save have a name, so
## the owner can see which file holds the named tower without opening the game.
func test_the_number_of_named_people_is_shown() -> void:
	var rules := shipped_rules()
	rules.starting_balance = 50_000_000
	var state := TowerState.new(rules)
	for b in [0, 6, 12, 20]:
		check(state.build("lobby", b, 0).is_ok(), "lobby %d" % b)
	check(state.build("stairs", 18, 0).is_ok(), "stairs")
	check(state.build("cafe", 26, 0).is_ok(), "cafe")
	check(state.build("office", 10, 1).is_ok(), "office")
	check(state.build("apartment", 20, 1).is_ok(), "flat")
	var sim := TowerSim.new(state)
	sim.founder_visits = false
	sim.stage_full_occupancy()
	var plain := SaveSummary.describe(_write("slot_1.rbsbsave", SaveCodec.encode(state, 1766600000, sim)), rules)
	check(plain.contains("%d people," % sim.people.size()) and not plain.contains("named"), "nobody named: nothing extra said: %s" % plain)
	var ids: Array[int] = []
	for p: Person in sim.people.values():
		if p.is_tenant():
			ids.append(p.id)
	ids.sort()
	if not check(ids.size() >= 2, "two tenants to name"):
		return
	check_eq(sim.set_person_name(ids[0], "Ross"), "", "named")
	check_eq(sim.set_person_name(ids[1], "Sam"), "", "named")
	var named := SaveSummary.describe(_write("slot_2.rbsbsave", SaveCodec.encode(state, 1766600000, sim)), rules)
	check(named.contains("%d people (2 named)," % sim.people.size()), "says two are named: %s" % named)
	check(not named.contains("Ross") and not named.contains("Sam"), "the names themselves are not printed: %s" % named)
