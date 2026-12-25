## Test helper (T8): the real Load result of the build this script runs in. Each corpus file is
## copied in as slot_1 of a fresh throwaway saves folder and loaded with that build's own
## SaveStore.load_slot, exactly as its Load does. Prints `LOAD <name> ok|refused`. Copied into the
## 6526a9b checkout by tools/tests/test_save_reader_agreement.sh; uses only API that build has.
## Usage: godot --headless --path <checkout> --script res://load_probe.gd -- CORPUS
## Created By Shane BlackbuRn
extends SceneTree


func _init() -> void:
	var corpus: String = OS.get_cmdline_user_args()[0]
	var rules := GameRules.load_default()
	var names := Array(DirAccess.get_files_at(corpus))
	names.sort()
	for n: String in names:
		if not n.ends_with(".rbsbsave"):
			continue
		var dir := OS.get_cache_dir().path_join("rbsb-load-%d" % OS.get_process_id())
		DirAccess.make_dir_recursive_absolute(dir)
		for old: String in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(old))
		DirAccess.copy_absolute(corpus.path_join(n), dir.path_join("slot_1.rbsbsave"))
		var r = SaveStore.new(rules, dir).load_slot(1)
		print("LOAD %s %s" % [n.trim_suffix(".rbsbsave"), "ok" if r.ok else "refused"])
		for old: String in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(old))
		DirAccess.remove_absolute(dir)
	quit(0)
