## SU2b-2: the save corpus for reader agreement (SAFE-UPDATES-DESIGN §6.3, T8). Built from this
## project's own code and synthetic towers only; never a real save.
##
## Formats 1–9 (1 from the shipped v0.1.0 fixture; 2–6 rebuilt as those builds wrote them, using
## the same transforms as the save tests; 7–9 written natively). Plus a save mid-journey (people
## walking, waiting and riding), and saves that must be refused: damaged (checksum), truncated,
## empty, not JSON, another format, overlapping rooms, a newer format, and one over the size limit.
## Created By Shane BlackbuRn
class_name SaveCorpus
extends RefCounted

const P2_PERSON_FIELDS := 14


## The game's own default rules, unchanged: a loader checks the ledger against them.
static func _rules() -> GameRules:
	return GameRules.load_default()


static func _build(state: TowerState, type_id: String, bay: int, floor_index: int, height := 0) -> void:
	var r := state.build(type_id, bay, floor_index, height)
	assert(r.is_ok(), "corpus build %s at %d/%d: %s" % [type_id, bay, floor_index, r.message])
	if not r.is_ok():
		push_error("corpus build %s at %d/%d failed: %s" % [type_id, bay, floor_index, r.message])


static func _busy(state: TowerState) -> void:
	for b in [0, 9, 15, 21, 27, 33]:
		_build(state, "lobby", b, 0)
	_build(state, "lift", 6, 0, 7)
	for f in range(1, 7):
		_build(state, "office", 9, f)
		_build(state, "office", 17, f)
		_build(state, "cafe", 0, f)
	_build(state, "office", 31, 1)
	_build(state, "stairs", 39, 0)


## A tower in its morning rush, with people in every travelling state.
static func _rush() -> Array:
	var state := TowerState.new(_rules())
	_busy(state)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	sim.run(sim.day_start(1) + 8 * 3600 + 40 * 60 - state.clock.seconds)
	return [state, sim]


static func _doc(state: TowerState, sim: TowerSim) -> Dictionary:
	return JSON.parse_string(SaveCodec.encode(state, 1766600000, sim))


static func _finish(doc: Dictionary) -> String:
	doc["checksum"] = SaveCodec.checksum(doc["state"])
	return JSON.stringify(doc)


## name -> file text (or bytes for the oversized case, as a PackedByteArray).
static func build() -> Dictionary:
	var out := {}
	out["f1-v0.1.0"] = FileAccess.get_file_as_string("res://tests/fixtures/save_schema1_v0.1.0.json")
	var r := _rush()
	var state: TowerState = r[0]
	var sim: TowerSim = r[1]
	var st := SaveCodec.state_to_dict(state, 7)
	out["f2-no-people"] = JSON.stringify({"format": SaveCodec.FORMAT_ID, "schema_version": 2, "game_version": "0.2.0-s2",
			"saved_at_unix": 1, "state": st, "checksum": SaveCodec.checksum(st)})
	var d3 := _doc(state, sim)
	d3["schema_version"] = 3
	d3["state"]["sim"].erase("tenancy")
	d3["state"]["sim"].erase("book")
	_strip_5(d3)
	out["f3"] = _finish(d3)
	var d4 := _doc(state, sim)
	d4["schema_version"] = 4
	_strip_5(d4)
	var book: Dictionary = d4["state"]["sim"]["book"]
	book["today"] = (book["today"] as Array).slice(0, 5)
	for h: Dictionary in book["history"]:
		for k: String in DayBook.LEGACY_UNKNOWN_KEYS:
			h.erase(k)
		h.erase("wait_basis")
	out["f4"] = _finish(d4)
	var d5 := _doc(state, sim)
	d5["schema_version"] = 5
	_strip_6(d5)
	out["f5"] = _finish(d5)
	var d6 := _doc(state, sim)
	d6["schema_version"] = 6
	for p: Array in d6["state"]["sim"]["people"]:
		p.resize(P2_PERSON_FIELDS)
	out["f6"] = _finish(d6)
	out["f7-mid-journey"] = SaveCodec.encode(state, 1766600000, sim)
	var s8 := TowerState.new(_rules())
	_build(s8, "lobby", 0, 0)
	_build(s8, "lobby", 6, 0)
	_build(s8, "lift", 2, 0, 3)
	out["f8-lift-in-lobby"] = SaveCodec.encode(s8, 1766600000, TowerSim.new(s8))
	var s9 := TowerState.new(_rules())
	_build(s9, "lobby", 0, 0)
	_build(s9, "lobby", 6, 0)
	_build(s9, "office", 0, 1)
	_build(s9, "lift", 2, 0, 3)
	var t9 := SaveCodec.encode(s9, 1766600000, TowerSim.new(s9))
	out["f9-lift-through-office"] = t9
	var dmg := t9.replace("\"balance\":", "\"balance\":1")
	out["bad-checksum"] = dmg
	out["bad-truncated"] = t9.left(t9.length() / 2)
	out["bad-empty"] = ""
	out["bad-not-json"] = "this is not a save"
	out["bad-other-format"] = "{\"format\":\"some-other-game\",\"schema_version\":1}"
	var ov: Dictionary = JSON.parse_string(t9)
	var rooms: Array = ov["state"]["rooms"]
	var copy: Dictionary = (rooms[0] as Dictionary).duplicate()
	copy["id"] = int(ov["state"]["next_room_id"])
	ov["state"]["next_room_id"] = int(copy["id"]) + 1
	rooms.append(copy)
	out["bad-overlap"] = _finish(ov)
	var nw: Dictionary = JSON.parse_string(t9)
	nw["schema_version"] = SaveCodec.SCHEMA_VERSION + 1
	out["bad-newer-format"] = _finish(nw)
	var big := t9.to_utf8_buffer()
	big.resize(SaveCodec.MAX_FILE_BYTES + 100)
	for i in range(t9.length(), big.size()):
		big[i] = 0x20
	out["bad-oversized"] = big
	return out


static func _strip_5(doc: Dictionary) -> void:
	for person: Array in doc["state"]["sim"]["people"]:
		person.resize(12)
	_strip_6(doc)


static func _strip_6(doc: Dictionary) -> void:
	for car: Array in doc["state"]["sim"]["cars"]:
		car.resize(8)
	for p: Array in doc["state"]["sim"]["people"]:
		if p.size() > 14:
			p.resize(14)


## Writes the corpus into `dir` as <name>.rbsbsave files. Returns the names.
static func write(dir: String) -> PackedStringArray:
	DirAccess.make_dir_recursive_absolute(dir)
	var names := PackedStringArray()
	var c := build()
	for n: String in c:
		var f := FileAccess.open(dir.path_join(n + ".rbsbsave"), FileAccess.WRITE)
		if c[n] is PackedByteArray:
			f.store_buffer(c[n])
		else:
			f.store_string(c[n])
		f.close()
		names.append(n)
	return names
