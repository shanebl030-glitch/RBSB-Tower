## Slot-based save storage with atomic replacement and a protected previous save.
##
## Writing slot N (files live in `base_dir`, by default user://saves):
##   1. write the new data to  slot_N.rbsbsave.tmp  and close it;
##   2. read the temporary file back and confirm it decodes as a valid save;
##   3. if the current slot_N.rbsbsave is itself a valid save, copy it to slot_N.rbsbsave.bak;
##      and when it is format 7 or older and the new save is format 8 (a lift inside a lobby, U3),
##      first keep a verified copy of it as slot_N.v7-K.rbsbsave (K = 1, 2, ...), never
##      overwritten: the newest is the current pre-upgrade snapshot, older ones are kept (slot
##      reuse, 8 -> 7 -> 8 cycles). An identical newest copy is reused instead of adding one.
##      Likewise, when it is format 8 or older and the new save is format 9 (a lift through a
##      room, U4), the copy is slot_N.pre-9-K.rbsbsave (a 7 -> 9 step makes only this copy);
##      and when it is format 9 or older and the new save is format 10 (the founder or a name,
##      F1/N1), the copy is slot_N.pre-10-K.rbsbsave (any step up to 10 makes only this copy);
##      and when it is format 10 or older and the new save is format 11 (someone mid-switch between
##      lifts, B3.2), the copy is slot_N.pre-11-K.rbsbsave (any step up to 11 makes only this copy);
##   4. rename the temporary file over slot_N.rbsbsave.
## A failure at any step leaves the existing save untouched (step 4 is an atomic rename on Linux;
## the .bak copy is a second line of defence). Loading reports damaged saves and can fall back
## to the backup. Invalid data is never written over a valid backup.
class_name SaveStore
extends RefCounted

const DEFAULT_DIR := "user://saves"
const SLOT_COUNT := 3
const EXTENSION := ".rbsbsave"

var base_dir: String = DEFAULT_DIR
var rules: GameRules
## Test hook: simulate an interruption after the given step (1-4). -1 disables it.
var fail_after_step: int = -1
## Size in bytes of the largest save file this store has read (diagnostics and tests).
var largest_read_bytes: int = 0
## Test hook (U3): make the pre-format-8 copy fail.
var fail_pre_upgrade_copy: bool = false


class SlotInfo:
	var slot: int
	var exists: bool = false
	var valid: bool = false
	var error: String = ""
	var saved_at_unix: int = 0
	var balance: int = 0
	var room_count: int = 0
	## The game day and time, people, and how many of them have a name (owner report 8146982663):
	## enough to tell two saves of similar towers apart.
	var game_time: String = ""
	var people: int = 0
	var named: int = 0
	var backup_valid: bool = false


class LoadResult:
	var ok: bool = false
	var error: String = ""
	var state: TowerState = null
	## The saved people and lift simulation, or null (start it afresh).
	var sim: TowerSim = null
	var from_backup: bool = false
	var saved_at_unix: int = 0


class WriteResult:
	var ok: bool = false
	var error: String = ""
	var path: String = ""


func _init(p_rules: GameRules, p_base_dir: String = DEFAULT_DIR) -> void:
	rules = p_rules
	base_dir = p_base_dir


func slot_path(slot: int) -> String:
	return base_dir.path_join("slot_%d%s" % [slot, EXTENSION])


func backup_path(slot: int) -> String:
	return slot_path(slot) + ".bak"


const V7_TAG := "v7"
const PRE9_TAG := "pre-9"
## F1/N1: the copy kept when a save older than format 10 is first replaced by format 10.
const PRE10_TAG := "pre-10"
## B3.2: the copy kept before a slot is first saved as format 11 (someone mid-switch between lifts).
const PRE11_TAG := "pre-11"
## B3.3: the copy kept before a slot is first saved as format 12 (a lift shaft zoned).
const PRE12_TAG := "pre-12"
## M1: the copy kept before a slot is first saved as format 13 (the founder's manager day).
const PRE13_TAG := "pre-13"
## M1-T: kept before a slot was first saved as format 14 (the M1 build reads format 13 only).
const PRE14_TAG := "pre-14"
## M3: kept before a slot was first saved as format 15 (a Manager's Office; M1-T reads 14).
const PRE15_TAG := "pre-15"
## L1: kept before a slot was first saved as format 16 (lunch breaks; the beta-1 build reads 15).
const PRE16_TAG := "pre-16"
## ST1: kept before a slot was first saved as format 17 (a street; the beta-5 build reads 16).
const PRE17_TAG := "pre-17"
## IS1: kept before a slot was first saved as format 18 (interior stairs; the beta-6 build reads 17).
const PRE18_TAG := "pre-18"
## Hotfix: kept before a slot is first saved as format 19 (a café demolished today whose takings wait
## for the close; the beta-10 build reads 18). The slot steps back to its own format after midnight.
const PRE19_TAG := "pre-19"


## Kept copies of older-format saves made before this slot was first saved as format 8 (U3),
## oldest first. The last one is the current pre-upgrade snapshot.
func pre_upgrade_copies(slot: int, tag: String = V7_TAG) -> PackedStringArray:
	var numbered: Dictionary[int, String] = {}
	var d := DirAccess.open(base_dir)
	if d == null:
		return PackedStringArray()
	var prefix := "slot_%d.%s-" % [slot, tag]
	for f: String in d.get_files():
		if f.begins_with(prefix) and f.ends_with(EXTENSION):
			var n := f.trim_prefix(prefix).trim_suffix(EXTENSION)
			if n.is_valid_int() and int(n) > 0:
				numbered[int(n)] = base_dir.path_join(f)
	var keys: Array[int] = []
	keys.assign(numbered.keys())
	keys.sort()
	var out := PackedStringArray()
	for k: int in keys:
		out.append(numbered[k])
	return out


func pre_upgrade_path(slot: int, tag: String = V7_TAG) -> String:
	var copies := pre_upgrade_copies(slot, tag)
	return copies[copies.size() - 1] if not copies.is_empty() else ""


## U4: copies kept before a slot was first saved as format 9, oldest first.
func pre9_copies(slot: int) -> PackedStringArray:
	return pre_upgrade_copies(slot, PRE9_TAG)


func pre9_path(slot: int) -> String:
	return pre_upgrade_path(slot, PRE9_TAG)


func pre10_copies(slot: int) -> PackedStringArray:
	return pre_upgrade_copies(slot, PRE10_TAG)


func pre10_path(slot: int) -> String:
	return pre_upgrade_path(slot, PRE10_TAG)


## B3.2: copies kept before a slot was first saved as format 11, oldest first.
func pre11_copies(slot: int) -> PackedStringArray:
	return pre_upgrade_copies(slot, PRE11_TAG)


func pre11_path(slot: int) -> String:
	return pre_upgrade_path(slot, PRE11_TAG)


## B3.3: copies kept before a slot was first saved as format 12, oldest first.
func pre12_copies(slot: int) -> PackedStringArray:
	return pre_upgrade_copies(slot, PRE12_TAG)


func pre12_path(slot: int) -> String:
	return pre_upgrade_path(slot, PRE12_TAG)


## M1: copies kept before a slot was first saved as format 13, oldest first.
func pre13_copies(slot: int) -> PackedStringArray:
	return pre_upgrade_copies(slot, PRE13_TAG)


func pre13_path(slot: int) -> String:
	return pre_upgrade_path(slot, PRE13_TAG)


## Keeps a verified copy of the existing older-format save before it is replaced by format 8.
## Returns "" on success (or when the newest copy already holds these exact bytes).
func _keep_pre_upgrade_copy(slot: int, existing: PackedByteArray, tag: String = V7_TAG) -> String:
	var copies := pre_upgrade_copies(slot, tag)
	if not copies.is_empty() and FileAccess.get_file_as_bytes(copies[copies.size() - 1]) == existing:
		return ""
	var next := 1
	if not copies.is_empty():
		next = int(copies[copies.size() - 1].get_file().trim_prefix("slot_%d.%s-" % [slot, tag]).trim_suffix(EXTENSION)) + 1
	var path := base_dir.path_join("slot_%d.%s-%d%s" % [slot, tag, next, EXTENSION])
	var err := DirAccess.copy_absolute(slot_path(slot), path)
	if err == OK and fail_pre_upgrade_copy:
		err = ERR_FILE_CANT_WRITE
	if err == OK and FileAccess.get_file_as_bytes(path) != existing:
		err = ERR_FILE_CORRUPT
	if err != OK:
		_remove_quietly(path)
		return error_string(err)
	return ""


func temp_path(slot: int) -> String:
	return slot_path(slot) + ".tmp"


## Absolute OS path of the save folder, for display and documentation.
func absolute_dir() -> String:
	return ProjectSettings.globalize_path(base_dir)


func is_valid_slot(slot: int) -> bool:
	return slot >= 1 and slot <= SLOT_COUNT


## `sim`: the people and lift simulation to store with the tower (optional).
func save_slot(slot: int, state: TowerState, sim: TowerSim = null) -> WriteResult:
	var out := WriteResult.new()
	out.path = slot_path(slot)
	if not is_valid_slot(slot):
		out.error = "Invalid save slot."
		return out
	var err := DirAccess.make_dir_recursive_absolute(base_dir)
	if err != OK and not DirAccess.dir_exists_absolute(base_dir):
		out.error = "Could not create the save folder (%s)." % error_string(err)
		return out
	var text := SaveCodec.encode(state, -1, sim)
	var tmp := temp_path(slot)

	# Step 1: write the temporary file.
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		out.error = "Could not write the save file (%s)." % error_string(FileAccess.get_open_error())
		return out
	file.store_string(text)
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		_remove_quietly(tmp)
		out.error = "Writing the save file failed (%s). Your previous save is unchanged." % error_string(write_error)
		return out
	if fail_after_step == 1:
		out.error = "Simulated interruption after writing the temporary file."
		return out

	# Step 2: verify what is actually on disk.
	var written := _read_bounded(tmp)
	var check := SaveCodec.decode(written.text, rules) if written.ok else SaveCodec.DecodeResult.new()
	if not written.ok:
		check.error = written.error
	if not check.ok:
		_remove_quietly(tmp)
		out.error = "The new save could not be verified (%s). Your previous save is unchanged." % check.error
		return out
	if fail_after_step == 2:
		out.error = "Simulated interruption after verification."
		return out

	# Step 3: protect the existing save if (and only if) it is valid.
	var final_path := slot_path(slot)
	if FileAccess.file_exists(final_path):
		# Size-checked first: an oversized or unreadable file is simply not valid, so it is not
		# backed up (and is never read into memory); the existing backup stays as it is.
		var existing := _read_bounded(final_path)
		var existing_save := SaveCodec.decode(existing.text, rules) if existing.ok else null
		var tag := ""
		if existing_save != null and existing_save.ok:
			if existing_save.schema_version < SaveCodec.CLOSED_TAKINGS_VERSION and check.schema_version >= SaveCodec.CLOSED_TAKINGS_VERSION:
				tag = PRE19_TAG
			elif existing_save.schema_version < SaveCodec.INTERIOR_STAIRS_VERSION and check.schema_version >= SaveCodec.INTERIOR_STAIRS_VERSION:
				tag = PRE18_TAG
			elif existing_save.schema_version < SaveCodec.STREET_VERSION and check.schema_version >= SaveCodec.STREET_VERSION:
				tag = PRE17_TAG
			elif existing_save.schema_version < SaveCodec.LUNCH_VERSION and check.schema_version >= SaveCodec.LUNCH_VERSION:
				tag = PRE16_TAG
			elif existing_save.schema_version < SaveCodec.OUTING_VERSION and check.schema_version >= SaveCodec.OUTING_VERSION:
				tag = PRE13_TAG
			elif existing_save.schema_version < SaveCodec.CIRCUIT_VERSION and check.schema_version >= SaveCodec.CIRCUIT_VERSION:
				tag = PRE14_TAG
			elif existing_save.schema_version < SaveCodec.MANAGER_OFFICE_VERSION and check.schema_version >= SaveCodec.MANAGER_OFFICE_VERSION:
				tag = PRE15_TAG
			elif existing_save.schema_version < SaveCodec.ZONING_VERSION and check.schema_version >= SaveCodec.ZONING_VERSION:
				tag = PRE12_TAG
			elif existing_save.schema_version < SaveCodec.LIFT_CHOICE_VERSION and check.schema_version >= SaveCodec.LIFT_CHOICE_VERSION:
				tag = PRE11_TAG
			elif existing_save.schema_version < SaveCodec.IDENTITY_VERSION and check.schema_version >= SaveCodec.IDENTITY_VERSION:
				tag = PRE10_TAG
			elif existing_save.schema_version < SaveCodec.ROOM_CROSSING_VERSION and check.schema_version >= SaveCodec.ROOM_CROSSING_VERSION:
				tag = PRE9_TAG
			elif existing_save.schema_version < SaveCodec.LOBBY_LAYER_VERSION and check.schema_version >= SaveCodec.LOBBY_LAYER_VERSION:
				tag = V7_TAG
		if tag != "":
			var copy_error := _keep_pre_upgrade_copy(slot, FileAccess.get_file_as_bytes(final_path), tag)
			if copy_error != "":
				_remove_quietly(tmp)
				out.error = "Could not keep a copy of your older-format save (%s). Nothing was changed." % copy_error
				return out
		if existing_save != null and existing_save.ok:
			err = DirAccess.copy_absolute(final_path, backup_path(slot))
			if err != OK:
				_remove_quietly(tmp)
				out.error = "Could not back up the previous save (%s). Nothing was changed." % error_string(err)
				return out
	if fail_after_step == 3:
		out.error = "Simulated interruption after backup."
		return out

	# Step 4: atomically move the verified file into place.
	err = DirAccess.rename_absolute(tmp, final_path)
	if err != OK:
		out.error = "Could not finish saving (%s). Your previous save is unchanged or in the backup." % error_string(err)
		return out
	out.ok = true
	return out


func load_slot(slot: int, use_backup: bool = false) -> LoadResult:
	var out := LoadResult.new()
	out.from_backup = use_backup
	if not is_valid_slot(slot):
		out.error = "Invalid save slot."
		return out
	var path := backup_path(slot) if use_backup else slot_path(slot)
	if not FileAccess.file_exists(path):
		out.error = "No backup exists for this slot." if use_backup else "This slot is empty."
		return out
	var read := _read_bounded(path)
	if not read.ok:
		out.error = read.error
		return out
	var result := SaveCodec.decode(read.text, rules)
	if not result.ok:
		out.error = result.error
		return out
	out.ok = true
	out.state = result.state
	out.sim = result.sim
	out.saved_at_unix = result.saved_at_unix
	return out


func info(slot: int) -> SlotInfo:
	var s := SlotInfo.new()
	s.slot = slot
	var path := slot_path(slot)
	s.exists = FileAccess.file_exists(path)
	if s.exists:
		var result := load_slot(slot)
		s.valid = result.ok
		s.error = result.error
		if result.ok:
			s.balance = result.state.balance
			s.room_count = result.state.room_count()
			s.saved_at_unix = result.saved_at_unix
			s.game_time = result.state.clock.label()
			if result.sim != null:
				s.people = result.sim.people.size()
				s.named = result.sim.names.size()
	if FileAccess.file_exists(backup_path(slot)):
		s.backup_valid = load_slot(slot, true).ok
	return s


class ReadResult:
	var ok := false
	var text := ""
	var error := ""


## The only place save files are read: checks the size before reading, so an oversized file is
## rejected without being loaded into memory.
func _read_bounded(path: String) -> ReadResult:
	var out := ReadResult.new()
	var size := _file_size(path)
	if size < 0:
		out.error = "The save file could not be opened."
		return out
	if size > SaveCodec.MAX_FILE_BYTES:
		out.error = "The save file is too large to be a valid save."
		return out
	largest_read_bytes = maxi(largest_read_bytes, size)
	out.text = FileAccess.get_file_as_string(path)
	out.ok = true
	return out


func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return -1
	var n := f.get_length()
	f.close()
	return n


func _remove_quietly(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
