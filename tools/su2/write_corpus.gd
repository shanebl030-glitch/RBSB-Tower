## Test helper: writes the T8 save corpus (SaveCorpus) into DIR.
## Usage: godot --headless --path . --script res://tools/su2/write_corpus.gd -- DIR
## Created By Shane BlackbuRn
extends SceneTree


func _init() -> void:
	var names := SaveCorpus.write(OS.get_cmdline_user_args()[0])
	print("CORPUS %d files" % names.size())
	quit(0)
