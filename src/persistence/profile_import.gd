## PKG2 (D12/D14, James 8162255336 and 8164558269; SAFE-UPDATES-DESIGN §23.3): imports towers from
## a standalone beta's profile (~/.local/share/RBSB-Tower) into the beta package's own data folder
## (~/.local/share/RBSB-Tower-Beta). Only when the player asks, never automatically.
##
## The rules:
## - The source profile is only read, never written, moved or deleted.
## - Each source slot is read with the game's own loader. A damaged save is offered from its
##   backup when that one loads; anything this build can't read, a newer format included, is shown
##   and never imported.
## - A destination slot is free only when it has no save, no backup and no temp file. An import
##   never writes into anything else: the player picks a free slot or skips. All choices are
##   checked before anything happens.
## - Before anything is copied, a verified snapshot (SaveSnapshot, SU2b) of the beta folder is taken
##   into <beta folder>/backups. If it fails, nothing is copied.
## - Each save is written beside its slot as slot_N.rbsbsave.tmp, synced, renamed into place and
##   synced again, then read back with the game's loader: same bytes, same people, same names.
##   Any failure removes the file this import placed for that slot (and only that one), stops,
##   and reports exactly which slots were imported before it.
## - Settings are imported only when the beta has none.
## - PKG2.1 (8169883813): when a slot's save loads and its .bak also loads and is different (the
##   save before the last), the backup is offered as its own optional choice, labelled with its own
##   save time and format. It is never chosen by default, goes into its own free slot as an ordinary
##   save, and is checked, placed and verified exactly like a save.
## The disk is changed only through UpdaterIO, so the tests can fail every step in turn.
## Created By Shane BlackbuRn
class_name ProfileImport
extends RefCounted

const STANDALONE_NAME := "RBSB-Tower"
const BETA_NAME := "RBSB-Tower-Beta"
const SLOTS: Array[int] = [1, 2, 3]

const READY := "ready"
const BACKUP := "backup"
const EMPTY := "empty"
const UNREADABLE := "unreadable"
const NEWER := "newer"
## A healthy backup of a healthy save, offered on its own (Candidate.previous).
const PREVIOUS := "previous"


class Candidate:
	var slot: int
	var status: String = EMPTY
	var summary: String = ""
	var people: int = 0
	var named: int = 0
	var format: int = 0
	## The file an import would copy: the save, or its backup when only that one loads.
	var path: String = ""
	## PKG2.1: the slot's own healthy, different backup, offered separately; null when there is none.
	var previous: Candidate = null

	func importable() -> bool:
		return status == READY or status == BACKUP or status == PREVIOUS


class Outcome:
	var ok: bool = false
	var error: String = ""
	var snapshot: String = ""
	## [from slot, to slot] for each save imported and verified.
	var imported: Array[Vector2i] = []
	## [from slot, to slot] for each slot's backup imported and verified (PKG2.1).
	var imported_backups: Array[Vector2i] = []
	var settings_imported: bool = false


var rules: GameRules
## The operation count of the last run's snapshot (for the step-by-step failure tests).
var last_snapshot_ops: int = 0


func _init(p_rules: GameRules) -> void:
	rules = p_rules


## The standalone betas' profile next to the beta data folder, or "" when this build's data folder
## is not the beta channel's (a standalone build has nothing to import from).
static func default_source(data_dir: String) -> String:
	if data_dir.get_file() != BETA_NAME:
		return ""
	return data_dir.get_base_dir().path_join(STANDALONE_NAME)


static func _saves(root: String) -> String:
	return root.path_join("saves")


static func _slot_file(root: String, slot: int) -> String:
	return _saves(root).path_join("slot_%d%s" % [slot, SaveStore.EXTENSION])


## Reads a regular file of at most `limit` bytes; never follows a link. {} when it can't.
static func _read(path: String, limit: int) -> Dictionary:
	if UpdaterIO.is_link(path) or not FileAccess.file_exists(path):
		return {}
	var size := FileAccess.get_size(path)
	if size < 0 or size > limit:
		return {"too_large": true}
	return {"bytes": FileAccess.get_file_as_bytes(path)}


## Describes the save at `path`: [status, summary, decode result or null].
func _describe(path: String) -> Array:
	var read := _read(path, SaveCodec.MAX_FILE_BYTES)
	if read.is_empty():
		return [UNREADABLE, "can't be opened", null]
	if read.has("too_large"):
		return [UNREADABLE, "larger than any save can be", null]
	var bytes: PackedByteArray = read.bytes
	var header := SaveSnapshot.header_of("slot", bytes)
	if header.get("status", "") == "save" and int(header.schema) > SaveCodec.SCHEMA_VERSION:
		return [NEWER, "made by a newer version (save format %d; this one reads up to %d)" % [header.schema, SaveCodec.SCHEMA_VERSION], null]
	var res := SaveCodec.decode(bytes.get_string_from_utf8(), rules)
	if not res.ok:
		return [UNREADABLE, res.error, null]
	return [READY, "", res]


## Every slot of the profile at `source_root`, read and never written.
func scan(source_root: String) -> Array[Candidate]:
	var out: Array[Candidate] = []
	for slot: int in SLOTS:
		var c := Candidate.new()
		c.slot = slot
		out.append(c)
		var main := _slot_file(source_root, slot)
		if not UpdaterIO.exists_any(main):
			c.status = EMPTY
			c.summary = "Empty"
			continue
		var d := _describe(main)
		var why: String = d[1]
		if d[0] == READY:
			_fill(c, main, d[2], READY, "")
			c.previous = _previous_of(slot, main)
			continue
		var bak := main + ".bak"
		if d[0] == UNREADABLE and UpdaterIO.exists_any(bak):
			var b := _describe(bak)
			if b[0] == READY:
				_fill(c, bak, b[2], BACKUP, "From its backup (the save itself %s): " % _lower_first(why))
				continue
		c.status = d[0]
		c.summary = ("Can't be imported: %s" if d[0] == NEWER else "Can't be read, so it won't be imported: %s") % why
	return out


## The slot's backup as its own candidate, when it loads and is not the same file as the save.
func _previous_of(slot: int, main: String) -> Candidate:
	var bak := main + ".bak"
	if not UpdaterIO.exists_any(bak):
		return null
	var b := _describe(bak)
	if b[0] != READY or UpdaterIO.sha256_file(bak) == UpdaterIO.sha256_file(main):
		return null
	var p := Candidate.new()
	p.slot = slot
	_fill(p, bak, b[2], PREVIOUS, "Its backup, the save before the last: ")
	return p


static func _lower_first(s: String) -> String:
	return s.left(1).to_lower() + s.substr(1) if s != "" else s


func _fill(c: Candidate, path: String, res: SaveCodec.DecodeResult, status: String, prefix: String) -> void:
	c.status = status
	c.path = path
	c.format = res.schema_version
	c.people = res.sim.people.size() if res.sim != null else 0
	c.named = res.sim.names.size() if res.sim != null else 0
	var when := ""
	if res.saved_at_unix > 0:
		var offset := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
		when = ", saved " + Time.get_datetime_string_from_unix_time(res.saved_at_unix + offset, true).left(16)
	c.summary = "%s%s, %s, %d people%s, format %d%s" % [prefix, res.state.clock.label(), Money.format(res.state.balance),
			c.people, " (%d named)" % c.named if c.named > 0 else "", c.format, when]


## Whether `slot` of the data folder at `root` is free: no save, no backup and no temp file.
static func slot_is_free(root: String, slot: int) -> bool:
	var p := _slot_file(root, slot)
	return not (UpdaterIO.exists_any(p) or UpdaterIO.exists_any(p + ".bak") or UpdaterIO.exists_any(p + ".tmp"))


func free_slots(dest_root: String) -> Array[int]:
	var out: Array[int] = []
	for slot: int in SLOTS:
		if slot_is_free(dest_root, slot):
			out.append(slot)
	return out


func settings_importable(source_root: String, dest_root: String) -> bool:
	var src := source_root.path_join("settings.cfg")
	return FileAccess.file_exists(src) and not UpdaterIO.is_link(src) \
			and not UpdaterIO.exists_any(dest_root.path_join("settings.cfg"))


static func _real(path: String) -> String:
	var out: Array = []
	if SafeExec.execute("realpath", ["-m", "--", path], out) != 0 or out.is_empty():
		return path.simplify_path()
	return (out[0] as String).strip_edges()


## Checks everything before anything happens. Returns "" or the reason it can't be done.
func _check(source_root: String, dest_root: String, cands: Array[Candidate], choices: Dictionary, import_settings: bool,
		backups: Dictionary = {}) -> String:
	var io := UpdaterIO.new()
	if io.kind_of(source_root) != "dir":
		return "The folder to import from is missing or is not a real folder."
	if _real(source_root) == _real(dest_root):
		return "That is this game's own data folder; there is nothing to import from it."
	if choices.is_empty() and backups.is_empty() and not import_settings:
		return "Nothing was chosen to import."
	var used := {}
	for pair: Array in [[choices, false], [backups, true]]:
		var chosen: Dictionary = pair[0]
		var is_backup: bool = pair[1]
		for from: Variant in chosen:
			var to: Variant = chosen[from]
			if typeof(from) != TYPE_INT or typeof(to) != TYPE_INT or not SLOTS.has(from):
				return "Unknown slot to import from: %s." % str(from)
			if not SLOTS.has(to):
				return "Slot %s to import into doesn't exist." % str(to)
			var c: Candidate = cands[SLOTS.find(from)]
			if is_backup:
				if c.previous == null:
					return "Slot %d of the earlier beta has no separate backup to import." % from
				c = c.previous
			if not c.importable():
				return "Slot %d of the earlier beta can't be imported: %s" % [from, c.summary]
			if used.has(to):
				return "Two towers can't both go into slot %d." % to
			used[to] = true
			if not slot_is_free(dest_root, to):
				return "Slot %d of this game is already in use; an import never replaces anything. Choose a free slot or skip it." % to
	if import_settings and not settings_importable(source_root, dest_root):
		return "Settings are imported only when this game has none of its own yet."
	return ""


## Imports `choices` ({from slot: to slot}), `backups` ({from slot: to slot}, each slot's separate
## backup, PKG2.1) and, if asked, the settings. See the rules above.
func run(source_root: String, dest_root: String, choices: Dictionary, import_settings: bool, io: UpdaterIO = null,
		backups: Dictionary = {}) -> Outcome:
	var out := Outcome.new()
	if io == null:
		io = UpdaterIO.new()
	var cands := scan(source_root)
	var why := _check(source_root, dest_root, cands, choices, import_settings, backups)
	if why != "":
		out.error = why
		return out
	# Saves first, then backups, each in slot order. Read every source file now, so the copies
	# are exactly what was checked.
	var jobs: Array = [] # [from, to, candidate, is backup, bytes]
	for pair: Array in [[choices, false], [backups, true]]:
		var order: Array = (pair[0] as Dictionary).keys()
		order.sort()
		for from: int in order:
			var c: Candidate = cands[from - 1].previous if pair[1] else cands[from - 1]
			var read := _read(c.path, SaveCodec.MAX_FILE_BYTES)
			if not read.has("bytes"):
				out.error = "%s could not be read again; nothing was imported." % _what(from, pair[1])
				return out
			jobs.append([from, (pair[0] as Dictionary)[from], c, pair[1], read.bytes])
	var settings_bytes := PackedByteArray()
	if import_settings:
		var s := _read(source_root.path_join("settings.cfg"), 1024 * 1024)
		if not s.has("bytes"):
			out.error = "The earlier beta's settings could not be read; nothing was imported."
			return out
		settings_bytes = s.bytes
	# The snapshot of this game's data comes first. Folders it needs are made here.
	if not DirAccess.dir_exists_absolute(_saves(dest_root)) and DirAccess.make_dir_recursive_absolute(_saves(dest_root)) != OK:
		out.error = "This game's saves folder could not be made; nothing was imported."
		return out
	var backups_dir := dest_root.path_join("backups")
	if not UpdaterIO.exists_any(backups_dir):
		var e := io.mkdir_private(backups_dir)
		if e != OK:
			out.error = "The backups folder could not be made (error %d); nothing was imported." % e
			return out
	var version := str(ProjectSettings.get_setting("application/config/version", "unknown"))
	var snap := SaveSnapshot.take(io, dest_root, backups_dir, "import", 0, version, "import")
	last_snapshot_ops = io.ops
	if not snap.ok:
		out.error = "No backup of this game's saves could be made, so nothing was imported: %s" % snap.error
		return out
	out.snapshot = snap.value
	for job: Array in jobs:
		var from: int = job[0]
		var to: int = job[1]
		var bytes: PackedByteArray = job[4]
		var err := _place(io, _slot_file(dest_root, to), bytes)
		if err == "":
			err = _verify(dest_root, to, bytes, job[2])
			if err != "":
				io.remove_file(_slot_file(dest_root, to))
		if err != "":
			out.error = "%s could not be imported into slot %d: %s%s The backup taken first is in %s." % [
					_what(from, job[3]), to, err, _so_far(out), InstallInfo.shown(out.snapshot, OS.get_environment("HOME"))]
			return out
		if job[3]:
			out.imported_backups.append(Vector2i(from, to))
		else:
			out.imported.append(Vector2i(from, to))
	if import_settings:
		var err := _place(io, dest_root.path_join("settings.cfg"), settings_bytes)
		if err != "":
			out.error = "The settings could not be imported: %s%s" % [err, _so_far(out)]
			return out
		out.settings_imported = true
	out.ok = true
	return out


static func _what(from: int, is_backup: bool) -> String:
	return ("The backup of slot %d of the earlier beta" if is_backup else "Slot %d of the earlier beta") % from


func _so_far(out: Outcome) -> String:
	if out.imported.is_empty() and out.imported_backups.is_empty():
		return " No tower was imported."
	var parts: PackedStringArray = []
	for v: Vector2i in out.imported:
		parts.append("slot %d into slot %d" % [v.x, v.y])
	for v: Vector2i in out.imported_backups:
		parts.append("slot %d's backup into slot %d" % [v.x, v.y])
	return " Imported before this: %s." % ", ".join(parts)


## Writes `bytes` to `target`, which must not exist, through `target.tmp`: write, sync, rename,
## sync the folder. On failure removes what it wrote. Returns "" or what went wrong.
func _place(io: UpdaterIO, target: String, bytes: PackedByteArray) -> String:
	var tmp := target + ".tmp"
	if UpdaterIO.exists_any(target) or UpdaterIO.exists_any(tmp):
		return "the place for it is no longer free."
	var e := io.write_new(tmp, bytes)
	if e == OK:
		e = io.sync([tmp])
	if e == OK and UpdaterIO.exists_any(target):
		e = ERR_ALREADY_EXISTS
	if e == OK:
		e = io.rename_over(tmp, target)
	if e != OK:
		io.remove_file(tmp)
		return "writing failed (error %d)." % e
	e = io.sync([target.get_base_dir()])
	if e != OK:
		io.remove_file(target)
		return "the file could not be made durable (error %d)." % e
	return ""


## Reads the imported save back with the game's own loader.
func _verify(dest_root: String, slot: int, bytes: PackedByteArray, c: Candidate) -> String:
	var store := SaveStore.new(rules, _saves(dest_root))
	if UpdaterIO.sha256_file(store.slot_path(slot)) != UpdaterIO.sha256_bytes(bytes):
		return "the copy is not identical to the original."
	var got := store.load_slot(slot)
	if not got.ok:
		return "the copy doesn't load: %s" % got.error
	var people := got.sim.people.size() if got.sim != null else 0
	var named := got.sim.names.size() if got.sim != null else 0
	if people != c.people or named != c.named:
		return "the copy has %d people (%d named), the original %d (%d named)." % [people, named, c.people, c.named]
	return ""

