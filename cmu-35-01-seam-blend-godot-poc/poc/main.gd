# RBSB character proof of concept: many captured-walk characters on tower floors, with a repeatable benchmark.
# Isolated from the game: no gameplay, no saves, no network. Created By Shane BlackbuRn
#
# Run:  godot --path <this folder> -- --mode=sprite --count=500 --px=40 --seconds=10 --out=/tmp/result.json
#   --mode=sprite   pre-rendered walk cycle (34 frames from the approved seam-blended loop), one MultiMesh draw
#   --mode=mesh3d   real-time skinned 3D character (reduced-detail GLB) per person, orthographic side camera
#   --count=N       number of characters        --px=H  character height on screen in pixels (tower zoom)
#   --seconds=S     measured time after warm-up --warmup=S  (default 3)   --shot=PATH  save a screenshot at the end
#   --interactive   no auto-quit (look around; numbers still printed every 2 s)
extends Node

const CREDIT := "Created By Shane BlackbuRn"
const CHAR_H_M := 1.78
const FLOOR_M := 3.2
var args := {}
var mode := "sprite"
var count := 200
var px := 80.0
var seconds := 10.0
var warmup := 3.0
var meta := {}
var vw := 1600.0
var vh := 900.0
var t := 0.0
var samples: PackedFloat32Array = []
var proc_samples: PackedFloat32Array = []   # engine-reported script/process time per frame (CPU side)
var last_us := 0
var started_measure := false
var people := []            # per person: [x, floor_y, dir, phase]
var mm: MultiMesh
var mm_buf: PackedFloat32Array
var nodes3d := []
var cam3d: Camera3D
var hud: Label
var px_per_m := 1.0
var speed_px := 0.0
var floor_px := 0.0
var selftest_done := false
var adir := ""                # private assets folder (beside the executable, or --assets=PATH)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	mode = args.get("mode", "sprite"); count = int(args.get("count", "200")); px = float(args.get("px", "80"))
	seconds = float(args.get("seconds", "10")); warmup = float(args.get("warmup", "3"))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED); Engine.max_fps = 0
	DisplayServer.window_set_title("RBSB character PoC (%s, %d people, %d px) - %s" % [mode, count, px, CREDIT])
	var vs := get_viewport().get_visible_rect().size; vw = vs.x; vh = vs.y
	px_per_m = px / CHAR_H_M; floor_px = FLOOR_M * px_per_m
	adir = args.get("assets", "")
	if adir == "":
		adir = OS.get_executable_path().get_base_dir().path_join("assets")
		if not FileAccess.file_exists(adir.path_join("walk_meta.json")): adir = ProjectSettings.globalize_path("res://assets")
	var mf := FileAccess.open(adir.path_join("walk_meta.json"), FileAccess.READ)
	if mf == null:
		push_error("walk_meta.json not found in %s: build the private assets first (tools/export_assets.py)" % adir); get_tree().quit(2); return
	meta = JSON.parse_string(mf.get_as_text())
	speed_px = float(meta["speed_mps"]) * px_per_m
	var rng := RandomNumberGenerator.new(); rng.seed = 20261227        # fixed seed: repeatable layout
	var floors := maxi(1, int(floor(vh / floor_px)))
	if args.has("demo"):
		count = floors * 2
	for i in count:
		var fl := i % floors
		if args.has("demo"):
			people.append([vw * (0.3 if i < floors else 0.7), vh - fl * floor_px - 8.0, 1.0 if i < floors else -1.0, float(i * 5)])
		else:
			people.append([rng.randf_range(0, vw), vh - fl * floor_px - 8.0, 1.0 if rng.randf() < 0.5 else -1.0, rng.randf_range(0, float(meta["frames"]))])
	_build_floors(floors)
	if mode == "sprite": _build_sprites()
	elif mode == "mesh3d": _build_mesh3d()
	else: push_error("unknown --mode"); get_tree().quit(2); return
	hud = Label.new(); hud.position = Vector2(8, 4); hud.add_theme_color_override("font_color", Color(1, 1, 1))
	hud.add_theme_color_override("font_outline_color", Color(0, 0, 0)); hud.add_theme_constant_override("outline_size", 4)
	var cl := CanvasLayer.new(); cl.layer = 10; add_child(cl); cl.add_child(hud)
	last_us = Time.get_ticks_usec()

func _build_floors(floors: int) -> void:
	var bg := ColorRect.new(); bg.color = Color(0.86, 0.83, 0.78); bg.size = Vector2(vw, vh); bg.z_index = -10; add_child(bg)
	for f in floors:
		var y := vh - f * floor_px
		var slab := ColorRect.new(); slab.color = Color(0.42, 0.36, 0.30); slab.position = Vector2(0, y - 8); slab.size = Vector2(vw, 8); slab.z_index = -5; add_child(slab)
		if mode == "mesh3d": slab.z_index = 5    # drawn over the 3D view's floor line (3D scene sits behind the 2D canvas)

# ---------------------------------------------------------------- sprite mode
func _build_sprites() -> void:
	var img := Image.load_from_file(adir.path_join("walk_sprites.png"))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	var grid: Array = meta["grid"]; var cell: Array = meta["cell_px"]
	var scale := px / float(meta["char_height_px_in_cell"])
	var q := QuadMesh.new(); q.size = Vector2(float(cell[0]) * scale, -float(cell[1]) * scale)   # negative y: canvas y points down
	mm = MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_2D; mm.use_custom_data = true; mm.mesh = q; mm.instance_count = count
	var mmi := MultiMeshInstance2D.new(); mmi.multimesh = mm; mmi.texture = tex
	mmi.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var mat := ShaderMaterial.new(); mat.shader = load("res://sprite.gdshader"); mat.set_shader_parameter("grid", Vector2(float(grid[0]), float(grid[1])))
	mmi.material = mat; add_child(mmi)
	mm_buf = PackedFloat32Array(); mm_buf.resize(count * 12)
	# anchor: the quad is centred on its origin, so shift up so the sole line sits on the floor
	meta["_yoff"] = (float(cell[1]) * 0.5 - float(meta["sole_y_px_in_cell"])) * scale

func _update_sprites(dt: float) -> void:
	var frames := float(meta["frames"]); var fps := float(meta["fps"]); var yoff := float(meta["_yoff"])
	for i in count:
		var p: Array = people[i]
		p[0] = fposmod(p[0] + p[2] * speed_px * dt, vw + 200.0)    # wrap off-screen (no fake turn is shown)
		var fr := fposmod(t * fps + p[3], frames)
		# hold the drawn position at the shown animation frame's time, so a planted foot does not creep
		# between 30 fps animation frames (otherwise up to speed/30 = 44 mm of sub-frame slide)
		var x: float = p[0] - p[2] * speed_px * (fr - floor(fr)) / fps
		var b := i * 12
		mm_buf[b] = 1.0; mm_buf[b + 1] = 0.0; mm_buf[b + 2] = 0.0; mm_buf[b + 3] = x - 100.0
		mm_buf[b + 4] = 0.0; mm_buf[b + 5] = 1.0; mm_buf[b + 6] = 0.0; mm_buf[b + 7] = p[1] + yoff
		mm_buf[b + 8] = floor(fr); mm_buf[b + 9] = 1.0 if p[2] < 0 else 0.0; mm_buf[b + 10] = 0.0; mm_buf[b + 11] = 0.0
	mm.buffer = mm_buf

# ---------------------------------------------------------------- mesh3d mode
func _build_mesh3d() -> void:
	var doc := GLTFDocument.new(); var st := GLTFState.new()
	var err := doc.append_from_file(adir.path_join("walk_lod.glb"), st)
	if err != OK: push_error("GLB load failed: %d" % err); get_tree().quit(2); return
	var proto: Node3D = doc.generate_scene(st)
	var world := Node3D.new(); add_child(world)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-35, -60, 0); world.add_child(sun)
	var env := WorldEnvironment.new(); env.environment = Environment.new(); env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.environment.ambient_light_color = Color(0.6, 0.6, 0.62); world.add_child(env)
	cam3d = Camera3D.new(); cam3d.projection = Camera3D.PROJECTION_ORTHOGONAL; cam3d.size = vh / px_per_m   # vertical metres in view
	cam3d.position = Vector3(vw / px_per_m * 0.5, vh / px_per_m * 0.5, 30); world.add_child(cam3d); cam3d.current = true
	var anim_name := String(meta["anim_name"])
	for i in count:
		var n: Node3D = proto.duplicate(); world.add_child(n)
		var ap: AnimationPlayer = n.find_child("AnimationPlayer", true, false)
		if ap:
			var a := ap.get_animation(anim_name if ap.has_animation(anim_name) else ap.get_animation_list()[0]); a.loop_mode = Animation.LOOP_LINEAR
			ap.play(ap.current_animation if ap.current_animation != "" else (anim_name if ap.has_animation(anim_name) else ap.get_animation_list()[0]))
			ap.seek(float(people[i][3]) / float(meta["fps"]), true)
		nodes3d.append(n)
	proto.queue_free()
	get_children()[0].visible = false   # hide the 2D background rect; 3D clear colour shows instead
	RenderingServer.set_default_clear_color(Color(0.86, 0.83, 0.78))

func _update_mesh3d(dt: float) -> void:
	var wm := vw / px_per_m
	for i in count:
		var p: Array = people[i]
		p[0] = fposmod(p[0] + p[2] * speed_px * dt, vw + 200.0)
		var n: Node3D = nodes3d[i]
		n.position = Vector3((p[0] - 100.0) / px_per_m, (vh - p[1]) / px_per_m, -float(i % 7) * 0.5)
		n.rotation.y = PI * 0.5 if p[2] > 0 else -PI * 0.5      # character faces -Y in Blender = +Z here after glTF axis change

# ---------------------------------------------------------------- loop and measurement
func _process(delta: float) -> void:
	var now := Time.get_ticks_usec(); var wall := (now - last_us) / 1e6; last_us = now
	var dt := delta
	t += dt
	if mode == "sprite": _update_sprites(dt)
	else: _update_mesh3d(dt)
	if t > warmup:
		started_measure = true; samples.append(wall * 1000.0); proc_samples.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	if Engine.get_process_frames() % 30 == 0:
		hud.text = "%s  %d people  %d px  %.0f fps  draw calls %d\n%s  (isolated proof of concept, not the game)" % [mode, count, px,
			Engine.get_frames_per_second(), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), CREDIT]
	if args.has("selftest") and not selftest_done and Engine.get_process_frames() >= 10: _selftest()
	var may_quit := selftest_done or not args.has("selftest")    # never quit before the self-test has run
	if not args.has("interactive") and t > warmup + seconds and may_quit: _finish()

# Checks that each drawn character is where the simulation says and faces its walking direction.
# mesh3d: pelvis projected to screen vs the person's x; toe-minus-heel sign vs direction.
# sprite: instance transform x vs the person's x (facing is the mirror flag). Prints SELFTEST PASS/FAIL.
func _selftest() -> void:
	selftest_done = true
	var fails := 0; var worst := 0.0
	for i in count:
		var p: Array = people[i]
		var expect_x: float = p[0] - 100.0
		if mode == "mesh3d":
			var sk: Skeleton3D = nodes3d[i].find_child("*Skeleton*", true, false)
			var pel := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("spine05"))
			# facing from both feet (ankle -> big-toe base), so one foot at toe-off cannot flip the answer
			var fdx := 0.0
			for side in ["L", "R"]:
				var toe := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("toe1-1." + side))
				var heel := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("foot." + side))
				fdx += cam3d.unproject_position(toe.origin).x - cam3d.unproject_position(heel.origin).x
			var sx := cam3d.unproject_position(pel.origin).x
			var facing := signf(fdx)
			worst = maxf(worst, absf(sx - expect_x))
			if absf(sx - expect_x) > 0.12 * px or facing != signf(p[2]): fails += 1
			print("ST %d dir %+d expect_x %.1f pelvis_x %.1f facing %+d (feet dx %.1f px)" % [i, int(p[2]), expect_x, sx, int(facing), fdx])
		else:
			var dx := absf(mm.get_instance_transform_2d(i).origin.x - expect_x)
			worst = maxf(worst, dx)
			var mirrored := mm.get_instance_custom_data(i).g > 0.5
			if dx > 0.12 * px or mirrored != (p[2] < 0): fails += 1
	print("SELFTEST %s mode=%s people=%d failures=%d worst_dx_px=%.1f" % ["PASS" if fails == 0 else "FAIL", mode, count, fails, worst])

func _pct(a: PackedFloat32Array, q: float) -> float:
	var s := Array(a); s.sort(); return s[clampi(int(q * (s.size() - 1)), 0, s.size() - 1)]

func _finish() -> void:
	set_process(false)
	var n := samples.size(); var tot := 0.0
	for v in samples: tot += v
	var res := {"credit": CREDIT, "mode": mode, "count": count, "char_px": px, "frames_measured": n, "seconds": seconds,
		"fps_avg": (n * 1000.0 / tot) if tot > 0 else 0.0, "frame_ms_p50": _pct(samples, 0.5), "frame_ms_p95": _pct(samples, 0.95),
		"frame_ms_p99": _pct(samples, 0.99), "frame_ms_max": _pct(samples, 1.0), "process_ms_p50": _pct(proc_samples, 0.5),
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"static_mem_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		"video_mem_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		"cpu": OS.get_processor_name(), "cpu_threads": OS.get_processor_count(), "gpu": RenderingServer.get_video_adapter_name(),
		"gpu_vendor": RenderingServer.get_video_adapter_vendor(), "driver": RenderingServer.get_video_adapter_api_version(),
		"godot": Engine.get_version_info()["string"], "os": OS.get_name(), "viewport": [vw, vh],
		"rendering_method": RenderingServer.get_current_rendering_method(),
		"rendering_driver": RenderingServer.get_current_rendering_driver_name(),
		"display_server": DisplayServer.get_name(),
		"window_size": [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y],
		"window_mode": DisplayServer.window_get_mode(),
		"screen_size": [DisplayServer.screen_get_size().x, DisplayServer.screen_get_size().y],
		"screen_refresh_hz": DisplayServer.screen_get_refresh_rate(),
		"vsync_mode_actual": DisplayServer.window_get_vsync_mode(),
		"max_fps_cap": Engine.max_fps,
		"gpu_label_requested": OS.get_environment("RBSB_GPU_LABEL"),
		"prime_offload_env": OS.get_environment("__NV_PRIME_RENDER_OFFLOAD"),
		"profile_inside_package": OS.get_user_data_dir().begins_with(OS.get_executable_path().get_base_dir())}
	print("BENCH ", JSON.stringify(res))
	if args.has("out"):
		var f := FileAccess.open(args["out"], FileAccess.WRITE); f.store_string(JSON.stringify(res, " ")); f.close()
	if args.has("shot"):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(args["shot"])
	get_tree().quit(0)
