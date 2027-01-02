## The third-party notices for the game, straight from the engine that runs it: Godot's MIT
## licence and the copyright and licence of every component it bundles (including the Open Sans
## font, SIL OFL 1.1). Shown in About & Credits > Third-party notices and written to the
## package's THIRD-PARTY-NOTICES.txt by tools/package/notices.gd, so both always match.
## Created By Shane BlackbuRn
class_name ThirdPartyNotices
extends RefCounted


static func text() -> String:
	var out := PackedStringArray()
	out.append("RBSB-Tower - third-party notices")
	out.append("Created By Shane BlackbuRn")
	out.append("")
	out.append("RBSB-Tower is built with Godot Engine %s." % Engine.get_version_info()["string"])
	out.append("The game's own code, artwork and data are original to the project. The")
	out.append("exported game contains the engine and the components it bundles, listed")
	out.append("below with their licences. The interface uses Open Sans, Godot's default")
	out.append("font (SIL Open Font License 1.1, full text below). No third-party audio or")
	out.append("artwork is included.")
	out.append("")
	out.append("=".repeat(78))
	out.append("Godot Engine licence")
	out.append("=".repeat(78))
	out.append(Engine.get_license_text())
	out.append("")
	out.append("=".repeat(78))
	out.append("Components bundled with Godot Engine (copyright and licence)")
	out.append("=".repeat(78))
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
		out.append("=".repeat(78))
		out.append("Licence text: %s" % n)
		out.append("=".repeat(78))
		out.append(String(texts[n]))
	return "\n".join(out) + "\n"
