## B1: pre-rendered sprite people (walk cycle from the approved MakeHuman bake), behind the
## Graphics > People style setting with Classic kept as the rollback. These tests use a small
## synthetic atlas written to the test folder: the real atlases are private files that are not in
## the repository. Created By Shane BlackbuRn
extends TestCase


func check_near(actual: float, expected: float, tolerance: float, message: String) -> bool:
	return check(absf(actual - expected) <= tolerance, "%s (got %s, expected %s ± %s)" % [message, actual, expected, tolerance])


func _fixture(frames: int = 8, held: int = 3) -> String:
	return B1Fixtures.write_atlas(frames, held)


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


func test_a_288_px_tier_serves_high_zoom_without_magnification() -> void:
	# B1 decision 8131443412: a 288 px level of detail for 2560x1600 at maximum zoom; the lower tiers stay.
	var sp := SpritePeople.load_from(B1Fixtures.write_atlas(8, 3, [48, 96, 192, 288]))
	check(sp != null, "a four-tier atlas set loads")
	if sp == null:
		return
	check_eq(sp.tier_sizes(), [48, 96, 192, 288] as Array[int], "all four tiers kept, smallest first")
	check_eq(sp.tier_for(150.0), 192, "192 px still used up to 192 px on screen")
	check_eq(sp.tier_for(193.0), 288, "above 192 px the 288 px tier is used")
	check_eq(sp.magnification(288.0), 0.0, "up to 288 px on screen nothing is magnified")
	# measured in game: 2560x1600 at 300% zoom draws a person 1.53 x 192 = 293.8 px tall
	check_near(sp.magnification(293.8), 1.02, 0.001, "the measured worst case is now 1.02x (was 1.53x), reported honestly")
	var q := sp.quad(Vector2(100, 0), 1.0, 40.0, 0, 6.14)
	check_eq(q.tier, 288, "a 40 px person at screen scale 6.14 (245 px) draws from the 288 px atlas")


func test_packaged_builds_look_for_the_atlases_beside_the_executable() -> void:
	# The private package drops a people_atlas folder next to the binary; the public build has none.
	var dirs := SpritePeople.candidate_dirs("/opt/rbsb")
	check_eq(dirs, ["res://private_assets/people", "/opt/rbsb/people_atlas"] as Array[String],
			"the project folder first (development), then beside the executable (packaged)")
	check_eq(SpritePeople.candidate_dirs(""), ["res://private_assets/people"] as Array[String], "no executable folder, no second place")
	var dir := B1Fixtures.write_atlas()
	check(SpritePeople.load_first(["user://definitely_missing_atlas", dir]) != null, "the first folder that loads is used")
	check(SpritePeople.load_first(["user://definitely_missing_atlas"]) == null, "none loads: Classic")


func test_exports_never_embed_the_private_atlases() -> void:
	var cfg := ConfigFile.new()
	check_eq(cfg.load("res://export_presets.cfg"), OK, "export presets readable")
	for sec: String in cfg.get_sections():
		if sec.ends_with(".options") or not cfg.has_section_key(sec, "exclude_filter"):
			continue
		var ex := str(cfg.get_value(sec, "exclude_filter", ""))
		check(ex.contains("private_assets/*"), "%s excludes private_assets/* (%s)" % [sec, ex])
		check(not str(cfg.get_value(sec, "include_filter", "")).contains("private_assets"), "%s does not include it back" % sec)


func test_a_personal_phase_breaks_lockstep_but_keeps_feet_planted() -> void:
	# Seen at 1,044 people: neighbours in a queue walked in step. A fixed per-person phase shifts
	# where in the cycle each person is, while one stride of travel is still exactly one cycle.
	var sp := SpritePeople.load_from(B1Fixtures.write_atlas(8, 3))
	var h := 40.0
	var stride := sp.stride_px(h)
	check(sp.frame_for(100.0, 1.0, h, true, 0.0) != sp.frame_for(100.0, 1.0, h, true, 0.5), "same place, different phase: different pose")
	check_eq(sp.frame_for(100.0, 1.0, h, true, 0.0), sp.walk_frame(100.0, 1.0, h), "phase 0 is the plain distance frame")
	for ph: float in [0.13, 0.5, 0.87]:
		check_eq(sp.frame_for(100.0 + stride, 1.0, h, true, ph), sp.frame_for(100.0, 1.0, h, true, ph), "one stride is one cycle at phase %.2f" % ph)
		var seen := {}
		for k in 8:
			seen[sp.frame_for(100.0 + stride * k / 8.0, 1.0, h, true, ph)] = true
		check_eq(seen.size(), 8, "every frame is passed through in one stride at phase %.2f" % ph)
	check_eq(sp.frame_for(100.0, 1.0, h, false, 0.5), sp.held_frame, "standing still ignores the phase")
	check(SpritePeople.phase_for_id(7) != SpritePeople.phase_for_id(8), "neighbouring ids get different phases")
	check_eq(SpritePeople.phase_for_id(7), SpritePeople.phase_for_id(7), "a person's phase never changes (saves reload the same picture)")
	var ok := true
	for id in 200:
		var f := SpritePeople.phase_for_id(id)
		ok = ok and f >= 0.0 and f < 1.0
	check(ok, "phases are in [0, 1)")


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


# Owner decision 2026-12-30 (Shano): a private build with his sprite sets installed starts with the
# MakeHuman people; builds without them, and every editor/test run, keep Classic. A choice the
# player makes in Settings always wins, but a "classic" that older builds wrote without asking is
# not a choice.

func _settings_at(file: String, default_style: String) -> SettingsStore:
	var s := SettingsStore.new()
	s.path = TestCase.run_dir().path_join(file)
	s.default_people_style = default_style
	s.load_settings()
	return s


func test_without_a_choice_the_people_style_follows_the_default() -> void:
	var path := TestCase.run_dir().path_join("b1_default.cfg")
	DirAccess.remove_absolute(path)
	check_eq(_settings_at("b1_default.cfg", SettingsStore.PEOPLE_MAKEHUMAN).people_style,
			SettingsStore.PEOPLE_MAKEHUMAN, "no settings file: the default (MakeHuman when installed)")
	check_eq(_settings_at("b1_default.cfg", SettingsStore.PEOPLE_CLASSIC).people_style,
			SettingsStore.PEOPLE_CLASSIC, "no settings file, nothing installed: Classic")
	# A file written by beta 1/2/3: every setting stored, people_style "classic", no choice recorded.
	var cfg := ConfigFile.new()
	cfg.set_value("display", "vsync", false)
	cfg.set_value("graphics", "people_style", "classic")
	cfg.save(path)
	var s := _settings_at("b1_default.cfg", SettingsStore.PEOPLE_MAKEHUMAN)
	check_eq(s.people_style, SettingsStore.PEOPLE_MAKEHUMAN, "an older build's unasked-for Classic is not a choice")
	check_eq(s.vsync, false, "the file's other settings are still read")
	check(not s.people_style_chosen, "no choice recorded")
	# Saving without a choice keeps following the default (the sets may be installed later).
	var c := _settings_at("b1_default.cfg", SettingsStore.PEOPLE_CLASSIC)
	check_eq(c.save_settings(), OK, "saved")
	check_eq(_settings_at("b1_default.cfg", SettingsStore.PEOPLE_MAKEHUMAN).people_style,
			SettingsStore.PEOPLE_MAKEHUMAN, "a Classic default saved by a build without sprites is not a choice either")


func test_a_people_style_the_player_chose_is_always_kept() -> void:
	var path := TestCase.run_dir().path_join("b1_chosen.cfg")
	DirAccess.remove_absolute(path)
	var s := _settings_at("b1_chosen.cfg", SettingsStore.PEOPLE_MAKEHUMAN)
	s.choose_people_style(SettingsStore.PEOPLE_CLASSIC)
	check(s.people_style_chosen, "choosing records the choice")
	check_eq(s.save_settings(), OK, "saved")
	var t := _settings_at("b1_chosen.cfg", SettingsStore.PEOPLE_MAKEHUMAN)
	check_eq(t.people_style, SettingsStore.PEOPLE_CLASSIC, "Classic chosen in Settings beats the MakeHuman default")
	check(t.people_style_chosen, "and stays a choice")
	t.choose_people_style(SettingsStore.PEOPLE_MAKEHUMAN)
	t.save_settings()
	check_eq(_settings_at("b1_chosen.cfg", SettingsStore.PEOPLE_CLASSIC).people_style,
			SettingsStore.PEOPLE_MAKEHUMAN, "MakeHuman chosen is kept where Classic is the default")
	# An older build's file that already says MakeHuman: that was always a choice (never a default).
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "people_style", "makehuman")
	cfg.save(path)
	check_eq(_settings_at("b1_chosen.cfg", SettingsStore.PEOPLE_CLASSIC).people_style,
			SettingsStore.PEOPLE_MAKEHUMAN, "an older file's MakeHuman is kept")
	# A damaged choice falls back to the default.
	cfg.set_value("graphics", "people_style", "nonsense")
	cfg.set_value("graphics", "people_style_chosen", true)
	cfg.save(path)
	check_eq(_settings_at("b1_chosen.cfg", SettingsStore.PEOPLE_MAKEHUMAN).people_style,
			SettingsStore.PEOPLE_MAKEHUMAN, "an unknown value falls back to the default")


func test_the_makehuman_default_is_only_for_an_exported_build_with_the_sets_installed() -> void:
	check_eq(GameController.default_people_style(false, true), SettingsStore.PEOPLE_MAKEHUMAN,
			"exported build with the private sets beside it (the private .deb / tarball)")
	check_eq(GameController.default_people_style(false, false), SettingsStore.PEOPLE_CLASSIC,
			"exported build without them (any public build)")
	check_eq(GameController.default_people_style(true, true), SettingsStore.PEOPLE_CLASSIC,
			"editor and test runs stay Classic, so tests read the same on every machine")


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
