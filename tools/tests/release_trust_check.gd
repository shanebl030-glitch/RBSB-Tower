## Test helper for tools/tests/test_release_key.sh: reads trust files with the game's own
## TrustState and reports which key may sign which beta.
##   godot --headless --path . --script res://tools/tests/release_trust_check.gd -- \
##     TRUST.json KEYID:SEQ [KEYID:SEQ ...] [TRUST2.json KEYID:SEQ ...]
## Prints one line per file: "TRUST <file name> ok|bad <key>:<seq>=yes|no ...".
## Created By Shane BlackbuRn
extends SceneTree


func _init() -> void:
	var line := ""
	var trust: TrustState = null
	for a: String in OS.get_cmdline_user_args():
		if a.ends_with(".json"):
			if line != "":
				print(line)
			var r := TrustState.from_bytes(FileAccess.get_file_as_bytes(a))
			trust = r.value if r.ok else null
			line = "TRUST %s %s" % [a.get_file(), "ok" if r.ok else "bad"]
		elif trust != null:
			var parts := a.split(":")
			line += " %s=%s" % [a, "yes" if trust.key_valid_for(parts[0], int(parts[1])) else "no"]
	if line != "":
		print(line)
	quit(0)
