## One line describing a save file, read with the game's own reader and never written:
##   slot_1.rbsbsave: OK - Day 3 · 09:30, $1,234,567, 20 rooms, 84 people, format 8, saved 2026-12-24 21:03
##   slot_2.rbsbsave: NOT READABLE - <reason>
## The package's save scripts print it (via `RBSB-Tower.x86_64 --headless -- --save-info=FILE`)
## so the owner can confirm which tower is which before anything is copied. James 8061732211.
## Created By Shane BlackbuRn
class_name SaveSummary
extends RefCounted


static func describe(path: String, rules: GameRules) -> String:
	var name := path.get_file()
	if not FileAccess.file_exists(path):
		return "%s: NOT READABLE - no such file" % name
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return "%s: NOT READABLE - the file is empty or cannot be opened" % name
	var res := SaveCodec.decode(text, rules)
	if not res.ok:
		return "%s: NOT READABLE - %s" % [name, res.error]
	var people := res.sim.people.size() if res.sim != null else 0
	var named := res.sim.names.size() if res.sim != null else 0
	var when := "unknown time"
	if res.saved_at_unix > 0:
		var offset := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
		when = Time.get_datetime_string_from_unix_time(res.saved_at_unix + offset, true).left(16)
	return "%s: OK - %s, %s, %d rooms, %d people%s, format %d, saved %s" % [name, res.state.clock.label(),
			Money.format(res.state.balance), res.state.room_count(), people, " (%d named)" % named if named > 0 else "",
			res.schema_version, when]


## SU2b-2 (SAFE-UPDATES-DESIGN §6.3): the updater's machine-readable verdict, from the same loader
## as Load, and never written. One plain ASCII line:
##   RBSB-CHECK-SAVE ok format=9 day=3 time=09:30
##   RBSB-CHECK-SAVE refused <reason>
## A file larger than the save limit is refused without being read. The updater runs this on a
## copy, with a throwaway data folder (`-- --check-save=FILE`).
static func check_line(path: String, rules: GameRules) -> String:
	if not FileAccess.file_exists(path):
		return "RBSB-CHECK-SAVE refused no such file"
	var size := FileAccess.get_size(path)
	if size == 0:
		return "RBSB-CHECK-SAVE refused the file is empty"
	if size > SaveCodec.MAX_FILE_BYTES:
		return "RBSB-CHECK-SAVE refused the file is larger than any save can be"
	var res := SaveCodec.decode(FileAccess.get_file_as_string(path), rules)
	if not res.ok:
		return "RBSB-CHECK-SAVE refused " + _plain(res.error)
	var c := res.state.clock
	return "RBSB-CHECK-SAVE ok format=%d day=%d time=%02d:%02d" % [res.schema_version, c.day(), c.hour(), c.minute()]


static func _plain(text: String) -> String:
	var out := ""
	for ch in text.replace("\n", " "):
		out += ch if ch.unicode_at(0) >= 0x20 and ch.unicode_at(0) < 0x7f else "?"
	return out
