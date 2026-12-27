## B1: pre-rendered sprite people (walk cycle from the approved MakeHuman bake), behind the
## Graphics > People style setting with Classic kept as the rollback. These tests use a small
## synthetic atlas written to the test folder: the real atlases are private files that are not in
## the repository. Created By Shane BlackbuRn
extends TestCase


func check_near(actual: float, expected: float, tolerance: float, message: String) -> bool:
	return check(absf(actual - expected) <= tolerance, "%s (got %s, expected %s ± %s)" % [message, actual, expected, tolerance])


## A synthetic atlas set in the run folder: `frames` cells per tier, a solid opaque body.
func _fixture(frames: int = 8, held: int = 3) -> String:
	var dir := TestCase.run_dir().path_join("people_atlas_%d" % randi())
	DirAccess.make_dir_recursive_absolute(dir)
	var tiers := {}
	for px: int in [48, 96, 192]:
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
	var f := FileAccess.open(dir.path_join("people_atlas.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(meta))
	f.close()
	return dir


func test_missing_or_invalid_assets_report_unavailable_so_classic_is_used() -> void:
	check(SpritePeople.load_from(TestCase.run_dir().path_join("no_such_dir")) == null, "missing folder -> null")
	var dir := TestCase.run_dir().path_join("bad_atlas")
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir.path_join("people_atlas.json"), FileAccess.WRITE)
	f.store_string("{\"frames\": 0}")
	f.close()
	check(SpritePeople.load_from(dir) == null, "invalid metadata -> null")
	var ok := SpritePeople.load_from(_fixture())
	check(ok != null, "valid synthetic atlas loads")
	check_eq(ok.frames, 8, "frame count read from metadata")
	check_eq(ok.held_frame, 3, "held (placeholder) frame read from metadata")
	check_eq(ok.tier_sizes(), [48, 96, 192], "three tiers, smallest first")


func test_frame_follows_distance_walked_not_time() -> void:
	# stride 40 px over 8 frames: a new frame every 5 px of travel, wrapping each stride.
	check_eq(SpritePeople.frame_for_distance(0.0, 40.0, 8), 0, "start of the cycle")
	check_eq(SpritePeople.frame_for_distance(4.9, 40.0, 8), 0, "still frame 0 before 5 px")
	check_eq(SpritePeople.frame_for_distance(5.0, 40.0, 8), 1, "next frame after 1/8 stride")
	check_eq(SpritePeople.frame_for_distance(39.9, 40.0, 8), 7, "last frame")
	check_eq(SpritePeople.frame_for_distance(40.0, 40.0, 8), 0, "wraps at one stride")
	check_eq(SpritePeople.frame_for_distance(-5.0, 40.0, 8), 7, "negative distance wraps backwards")
	# The same position gives the same frame however fast the game runs (pause/1x/3x/10x only
	# change how far people have walked, never the frame for a given position).
	for x: float in [0.0, 12.5, 333.3, 1234.0]:
		check_eq(SpritePeople.frame_for_distance(x, 40.0, 8), SpritePeople.frame_for_distance(x, 40.0, 8), "deterministic")


func test_walking_left_mirrors_and_advances_with_leftward_travel() -> void:
	var sp := SpritePeople.load_from(_fixture())
	var stride := sp.stride_px(47.0)
	var right_a := sp.walk_frame(100.0, 1.0, 47.0)
	var right_b := sp.walk_frame(100.0 + stride / 8.0, 1.0, 47.0)
	check_eq(posmod(right_b - right_a, 8), 1, "walking right: frame advances as x grows")
	var left_a := sp.walk_frame(100.0, -1.0, 47.0)
	var left_b := sp.walk_frame(100.0 - stride / 8.0, -1.0, 47.0)
	check_eq(posmod(left_b - left_a, 8), 1, "walking left: frame advances as x shrinks")
	var q_right := sp.quad(Vector2(100, 200), 1.0, 47.0, 0, 1.0)
	var q_left := sp.quad(Vector2(100, 200), -1.0, 47.0, 0, 1.0)
	check(not q_right.flip, "facing right is the rendered direction")
	check(q_left.flip, "facing left is mirrored")


func test_stride_matches_the_figure_height_so_feet_stay_planted() -> void:
	var sp := SpritePeople.load_from(_fixture())
	# stride_m / char_height_m of the figure's drawn height.
	check_near(sp.stride_px(47.0), 47.0 * 1.5 / 1.75, 0.001, "stride scales with drawn height")
	check_near(sp.stride_px(50.0) / sp.stride_px(44.0), 50.0 / 44.0, 0.0001, "taller people take longer strides")


func test_tier_choice_uses_the_smallest_atlas_that_is_not_magnified() -> void:
	var sp := SpritePeople.load_from(_fixture())
	check_eq(sp.tier_for(20.0), 48, "far: 48")
	check_eq(sp.tier_for(48.0), 48, "exactly 48 on screen")
	check_eq(sp.tier_for(48.5), 96, "just over 48 -> 96")
	check_eq(sp.tier_for(96.0), 96, "96")
	check_eq(sp.tier_for(150.0), 192, "close: 192")
	check_eq(sp.tier_for(400.0), 192, "beyond the largest: largest (magnified, reported)")
	check_near(sp.magnification(400.0), 400.0 / 192.0, 0.0001, "magnification is reported for quality limits")
	check_near(sp.magnification(40.0), 0.0, 0.0001, "no magnification when an atlas is big enough")


func test_quad_puts_the_sole_on_the_foot_and_the_body_centred() -> void:
	var sp := SpritePeople.load_from(_fixture())
	var foot := Vector2(300, 480)
	var q := sp.quad(foot, 1.0, 48.0, 2, 1.0)
	check_eq(q.tier, 48, "48 px figure at scale 1 uses the 48 atlas")
	var t: Dictionary = sp.tier_meta(48)
	var scale := 48.0 / 48.0
	check_near(q.dest.position.y + float(t["sole_y"]) * scale, foot.y, 0.001, "sole line on the floor")
	check_near(q.dest.position.x + float(t["centre_x"]) * scale, foot.x, 0.001, "cell centre over the foot")
	check_near(q.dest.size.y, float(t["cell"][1]) * scale, 0.001, "height scaled to the figure")
	check_eq(q.src.position.x, float(t["cell"][0]) * 2.0, "source cell for frame 2")
	# A 46 px figure at a 3x screen scale is ~138 px on screen: the 192 atlas, scaled down.
	var big := sp.quad(foot, 1.0, 46.0, 0, 3.0)
	check_eq(big.tier, 192, "close zoom picks the 192 atlas")
	check_near(big.dest.position.y + float(sp.tier_meta(192)["sole_y"]) * 46.0 / 192.0, foot.y, 0.001, "sole stays on the floor at any tier")


func test_standing_uses_the_labelled_placeholder_frame() -> void:
	var sp := SpritePeople.load_from(_fixture(8, 5))
	check_eq(sp.frame_for(123.0, 1.0, 47.0, false), 5, "standing -> held placeholder frame")
	check_eq(sp.frame_for(123.0, -1.0, 47.0, false), 5, "same when facing left")
	check(sp.frame_for(123.0, 1.0, 47.0, true) == sp.walk_frame(123.0, 1.0, 47.0), "walking -> distance frame")
	check(SpritePeople.PLACEHOLDER_NOTE.contains("placeholder"), "the held pose is labelled as a placeholder")


func test_batch_builds_one_textured_surface_per_tier() -> void:
	var sp := SpritePeople.load_from(_fixture())
	var batch := SpriteBatch.new()
	batch.add(sp.quad(Vector2(10, 100), 1.0, 47.0, 0, 1.0), 1.0)
	batch.add(sp.quad(Vector2(40, 100), -1.0, 47.0, 1, 1.0), 0.8)
	batch.add(sp.quad(Vector2(70, 100), 1.0, 47.0, 2, 3.0), 1.0)
	check_eq(batch.count(), 3, "three sprites")
	check_eq(batch.tiers_used(), [48, 192], "two tiers used")
	var mesh := batch.build(48)
	check(mesh != null and mesh.get_surface_count() == 1, "one surface (one draw call) per tier")
	var arrays := mesh.surface_get_arrays(0)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var col: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	check_eq(uv.size(), 12, "two quads of two triangles in the 48 surface")
	check_near(col[6].r, 0.8, 0.0001, "shade carried as a vertex colour")
	# The mirrored quad swaps its u coordinates.
	check(uv[6].x > uv[7].x, "mirrored quad: u runs right to left")
	check(batch.build(96) == null, "no surface for an unused tier")


func test_people_style_setting_persists_and_defaults_to_classic() -> void:
	var s := SettingsStore.new()
	s.path = TestCase.run_dir().path_join("b1_settings.cfg")
	check_eq(s.people_style, SettingsStore.PEOPLE_CLASSIC, "Classic until B1 is accepted")
	s.people_style = SettingsStore.PEOPLE_MAKEHUMAN
	check_eq(s.save_settings(), OK, "saved")
	var t := SettingsStore.new()
	t.path = s.path
	t.load_settings()
	check_eq(t.people_style, SettingsStore.PEOPLE_MAKEHUMAN, "round trip")
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "people_style", "nonsense")
	cfg.save(s.path)
	var u := SettingsStore.new()
	u.path = s.path
	u.load_settings()
	check_eq(u.people_style, SettingsStore.PEOPLE_CLASSIC, "unknown value falls back to Classic")
