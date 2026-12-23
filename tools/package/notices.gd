## Writes the third-party notices for the exported game, straight from the engine that built it
## (Godot's MIT licence and the copyright and licence of every component it bundles, including
## the Open Sans font under SIL OFL 1.1). Used by tools/package.sh. Created By Shane BlackbuRn
## Usage: godot --headless --script tools/package/notices.gd -- <output file>
extends SceneTree


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: -- <output file>")
		quit(1)
		return
	var out := PackedStringArray()
	out.append("RBSB-Tower - third-party notices")
	out.append("Created By Shane BlackbuRn")
	out.append("")
	out.append("RBSB-Tower is built with Godot Engine %s. The game's own code, artwork and data are" % Engine.get_version_info()["string"])
	out.append("original to the project. The exported game contains the engine and the components it")
	out.append("bundles, listed below with their licences. The interface uses Open Sans, Godot's default")
	out.append("font (SIL Open Font License 1.1, full text below). No third-party audio or artwork is")
	out.append("included.")
	out.append("")
	out.append("=" .repeat(78))
	out.append("Godot Engine licence")
	out.append("=" .repeat(78))
	out.append(Engine.get_license_text())
	out.append("")
	out.append("=" .repeat(78))
	out.append("Components bundled with Godot Engine (copyright and licence)")
	out.append("=" .repeat(78))
	for c: Dictionary in Engine.get_copyright_info():
		out.append("")
		out.append("- %s" % c["name"])
		for part: Dictionary in c["parts"]:
			for line: String in part["copyright"]:
				out.append("    Copyright %s" % line)
			out.append("    Licence: %s" % part["license"])
	var texts := Engine.get_license_info()
	var names: Array = texts.keys()
	names.sort()
	for n: String in names:
		out.append("")
		out.append("=" .repeat(78))
		out.append("Licence text: %s" % n)
		out.append("=" .repeat(78))
		out.append(String(texts[n]))
	var f := FileAccess.open(args[0], FileAccess.WRITE)
	if f == null:
		push_error("cannot write %s" % args[0])
		quit(1)
		return
	f.store_string("\n".join(out) + "\n")
	f.close()
	quit(0)
