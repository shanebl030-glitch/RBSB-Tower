## James 8147417833: the game shows which build it is (the commit tools/build.sh stamps into
## data/build_info.json at export), so the owner can tell two candidates apart on screen: on the
## main menu, in About and in the system report. A run from source says it has no recorded build,
## and a damaged or forged file is never shown as a commit.
## Created By Shane BlackbuRn
extends TestCase

var DIR := TestCase.scratch("build_info")


func before_each() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)


func _file(name: String, text: String) -> String:
	var p := DIR.path_join(name)
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	return p


func test_a_stamped_build_names_its_commit() -> void:
	var p := _file("ok.json", "{\"commit\": \"4f3b2ce1a2b3\", \"dirty\": false}")
	check_eq(BuildInfo.label(p), "build 4f3b2ce1a2b3", "the commit")
	var d := _file("dirty.json", "{\"commit\": \"7aff1e4c0ffe\", \"dirty\": true}")
	check_eq(BuildInfo.label(d), "build 7aff1e4c0ffe + local changes", "a build from a tree with uncommitted changes says so")


func test_no_file_or_a_bad_one_is_never_shown_as_a_commit() -> void:
	var none := BuildInfo.UNRECORDED
	check_eq(BuildInfo.label(DIR.path_join("missing.json")), none, "no file: run from source")
	var cases := {
		"not json": "commit 4f3b2ce",
		"not an object": "[\"4f3b2ce1a2b3\"]",
		"no commit": "{\"dirty\": false}",
		"not hex": "{\"commit\": \"4f3b2ce1a2bz\", \"dirty\": false}",
		"too short": "{\"commit\": \"4f3b2c\", \"dirty\": false}",
		"too long": "{\"commit\": \"%s\", \"dirty\": false}" % "a".repeat(41),
		"text around it": "{\"commit\": \"4f3b2ce1a2b3 <b>\", \"dirty\": false}",
		"dirty not a flag": "{\"commit\": \"4f3b2ce1a2b3\", \"dirty\": \"no\"}",
	}
	for what: String in cases:
		check_eq(BuildInfo.label(_file("bad.json", cases[what])), none, "rejected: %s" % what)


func test_the_shipped_tree_has_no_stamp_and_the_screens_show_the_label() -> void:
	check(not FileAccess.file_exists(BuildInfo.PATH), "the repository never holds a stamp (build.sh writes and removes it)")
	check_eq(BuildInfo.label(), BuildInfo.UNRECORDED, "so a run from source says so")
	check(SystemReport.build().contains("Build: %s" % BuildInfo.label()), "the system report names the build")
	var about := Dialogs.AboutDialog.new()
	var texts: Array[String] = []
	for c: Node in about.find_children("*", "Label", true, false):
		texts.append((c as Label).text)
	check(" ".join(texts).contains(BuildInfo.label()), "About names the build: %s" % " | ".join(texts))
	about.free()
