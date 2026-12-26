## Blender → Godot pipeline test (a throwaway project, NOT the game). Shows the Blender-rendered
## room layers with the Blender-rendered sprite animations placed in depth: people are sorted by
## depth between the BACK and FRONT layers, scaled by the room camera's perspective, and the walk
## animation advances with the distance walked (no foot sliding). Three copies at different scales
## show how the bitmaps hold up at close, normal and wide zoom. Created By Shane BlackbuRn
extends Node2D

const PXM := 128.0            # render resolution (px per metre at the open front)
const CAM := 9.0              # camera distance in front of the opening (m)
const CENTRE := Vector2(384.0, 185.6)
const EYE_H := 1.45           # camera height (m)
const ROOM_MID_X := 3.0
const LANE := 0.45            # the depth the walk frames were rendered at
const STRIDE := 1.37          # metres per walk cycle (24 frames)

var meta: Dictionary
var t := 0.0
var views: Array = []         # [root, actors{}]
var shots_dir := ""
var shot_times := [1.5, 2.9, 4.4, 6.1]
var taken := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.trim_prefix("--shots=")
	meta = JSON.parse_string(FileAccess.get_file_as_string("res://art/sprites.json"))
	var bg := ColorRect.new(); bg.color = Color("12161d"); bg.size = Vector2(1600, 900); bg.z_index = -4096; add_child(bg)
	_label("IN-ENGINE TEST · Godot 4.7.2 drawing Blender 5.3.1 renders (Cycles, CPU) · NOT THE GAME · Created By Shane BlackbuRn", Vector2(16, 10), 18, Color(1, 0.85, 0.4))
	_label("Room = 2 rendered layers (back, front). People = rendered sprite sheets placed in depth. Test mannequin, not final character art.", Vector2(16, 36), 14, Color(0.8, 0.84, 0.9))
	# Close-up (about game zoom 2.4 on a HiDPI screen), normal (zoom 1.0 HiDPI), wide (zoom 0.55 HiDPI).
	_view(Vector2(16, 84), 1.2, "close-up: 1.2x of the 128 px/m render (≈ game zoom 2.4, HiDPI)")
	_view(Vector2(16, 560), 0.5, "normal: 0.5x (≈ game zoom 1.0, HiDPI)")
	_view(Vector2(440, 560), 0.275, "wide: 0.275x (≈ game zoom 0.55, HiDPI)")


func _label(text: String, pos: Vector2, size: int, col: Color) -> void:
	var l := Label.new(); l.text = text; l.position = pos
	l.add_theme_font_size_override("font_size", size); l.add_theme_color_override("font_color", col)
	add_child(l)


func _view(pos: Vector2, s: float, caption: String) -> void:
	_label(caption, pos + Vector2(0, -22), 14, Color(0.92, 0.94, 0.97))
	var root := Node2D.new(); root.position = pos; root.scale = Vector2(s, s); add_child(root)
	var back := Sprite2D.new(); back.texture = load("res://art/room_back.png"); back.centered = false; back.z_index = -1000
	root.add_child(back)
	var front := Sprite2D.new(); front.texture = load("res://art/room_front.png"); front.centered = false; front.z_index = 1000
	root.add_child(front)
	var actors := {}
	for name: String in ["walk_side", "walk_34", "sit_eat"]:
		var a: Dictionary = meta["anims"][name]
		var sp := Sprite2D.new()
		sp.texture = load("res://art/" + a["sheet"])
		sp.hframes = int(a["cols"]); sp.vframes = int(ceil(float(a["count"]) / float(a["cols"])))
		sp.centered = false
		var foot: Array = a["foot_in_frame"]
		sp.offset = Vector2(-float(foot[0]), -float(foot[1]))
		root.add_child(sp)
		actors[name] = sp
	views.append([root, actors])


## Pixel position in the room image of a point x across, y deep, z up (metres).
func proj(x: float, y: float, z: float = 0.0) -> Vector2:
	var k := PXM * CAM / (CAM + y)
	return CENTRE + Vector2((x - ROOM_MID_X) * k, (EYE_H - z) * k)


func _process(delta: float) -> void:
	t += delta
	for v: Array in views:
		var act: Dictionary = v[1]
		# Walker A: side walk to and fro along the lane in front of the sofa (turns at each end).
		var span := 3.0
		var u := fposmod(t * 1.37, span * 2.0)
		var x := 0.9 + (u if u < span else span * 2.0 - u)
		var a: Sprite2D = act["walk_side"]
		a.position = proj(x, LANE); a.flip_h = u >= span
		a.frame = int(fposmod(t * 1.37 / STRIDE * 24.0, 24.0))
		a.z_index = int(-LANE * 100.0)
		# Walker B: three-quarter walk from the back of the room towards the viewer, scaled by depth.
		var p := fposmod(t * 0.9, 1.6) / 1.6
		var y := lerpf(2.2, 0.55, p)
		var bx := lerpf(3.35, 3.95, p)
		var b: Sprite2D = act["walk_34"]
		var sc := (CAM + LANE) / (CAM + y)
		b.position = proj(bx, y); b.scale = Vector2(sc, sc)
		b.frame = int(fposmod(t * 1.37 / STRIDE * 24.0 + 7.0, 24.0))
		b.z_index = int(-y * 100.0)
		b.modulate.a = clampf(p * 8.0, 0.0, 1.0) * clampf((1.0 - p) * 8.0, 0.0, 1.0)
		# Seated diner, rendered in place on the dining chair; their own timing.
		var e: Sprite2D = act["sit_eat"]
		var o: Array = meta["anims"]["sit_eat"]["crop_origin_in_room"]
		var f: Array = meta["anims"]["sit_eat"]["foot_in_frame"]
		e.position = Vector2(float(o[0]) + float(f[0]), float(o[1]) + float(f[1]))
		e.frame = int(fposmod(t * 24.0 + 13.0, 48.0))
		e.z_index = int(-1.2 * 100.0)
	if shots_dir != "" and taken < shot_times.size() and t >= shot_times[taken]:
		taken += 1
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shots_dir.path_join("godot_test_%d.png" % taken))
		if taken == shot_times.size():
			get_tree().quit()
