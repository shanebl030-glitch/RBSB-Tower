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
	var when := "unknown time"
	if res.saved_at_unix > 0:
		var offset := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
		when = Time.get_datetime_string_from_unix_time(res.saved_at_unix + offset, true).left(16)
	return "%s: OK - %s, %s, %d rooms, %d people, format %d, saved %s" % [name, res.state.clock.label(),
			Money.format(res.state.balance), res.state.room_count(), people, res.schema_version, when]
