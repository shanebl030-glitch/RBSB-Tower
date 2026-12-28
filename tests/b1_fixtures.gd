## B1 test fixtures: a small synthetic sprite-people atlas set (the real atlases are private
## files outside the repository). Created By Shane BlackbuRn
class_name B1Fixtures
extends RefCounted


## Writes `frames` cells per tier (`sizes`, default 48/96/192 px) and people_atlas.json into a new folder under
## the test run folder; returns the folder. `subject` "founder" marks the founder's own set (FS1).
static func write_atlas(frames: int = 8, held: int = 3, sizes: Array = [48, 96, 192], subject: String = "") -> String:
	var dir := TestCase.run_dir().path_join("people_atlas_%d" % randi())
	DirAccess.make_dir_recursive_absolute(dir)
	var tiers := {}
	for px: int in sizes:
		var cw := int(px * 0.7)
		var ch := int(px * 1.1)
		var img := Image.create(cw * frames, ch, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		for k in frames:
			img.fill_rect(Rect2i(k * cw + cw / 3, ch - px - 2, cw / 3, px), Color(0.8, 0.2, 0.2, 1))
		img.save_png(dir.path_join("walk_%d.png" % px))
		tiers[str(px)] = {"file": "walk_%d.png" % px, "cell": [cw, ch], "sole_y": ch - 2, "char_px": px, "centre_x": cw / 2.0}
	var meta := {"frames": frames, "held_frame": held, "stride_m": 1.5, "char_height_m": 1.75, "tiers": tiers,
			"kind": "walk_profile_facing_right"}
	if subject != "":
		meta["subject"] = subject
	var f := FileAccess.open(dir.path_join("people_atlas.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(meta))
	f.close()
	return dir
