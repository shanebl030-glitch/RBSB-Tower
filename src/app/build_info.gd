## Which build this is (James 8147417833): tools/build.sh writes data/build_info.json just before
## exporting ({"commit": "<12 hex>", "dirty": false}) and removes it afterwards, so the exported
## game carries its commit and the repository never does. Shown on the main menu, in About and in
## the system report, so the owner can tell two candidates apart on screen. Read only; a missing,
## damaged or odd file is never shown as a commit.
## Created By Shane BlackbuRn
class_name BuildInfo
extends RefCounted

const PATH := "res://data/build_info.json"
const UNRECORDED := "build not recorded (run from source)"
const MAX_BYTES := 1024


## "build <commit>", "build <commit> + local changes", or UNRECORDED.
static func label(path: String = PATH) -> String:
	if not FileAccess.file_exists(path):
		return UNRECORDED
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > MAX_BYTES:
		return UNRECORDED
	var json := JSON.new()
	if json.parse(f.get_as_text()) != OK:
		return UNRECORDED
	var data: Variant = json.data
	if typeof(data) != TYPE_DICTIONARY:
		return UNRECORDED
	var commit: Variant = (data as Dictionary).get("commit", null)
	var dirty: Variant = (data as Dictionary).get("dirty", false)
	if typeof(commit) != TYPE_STRING or typeof(dirty) != TYPE_BOOL:
		return UNRECORDED
	var c := String(commit)
	if c.length() < 7 or c.length() > 40 or not c.is_valid_hex_number(false):
		return UNRECORDED
	return "build %s%s" % [c, " + local changes" if dirty else ""]
