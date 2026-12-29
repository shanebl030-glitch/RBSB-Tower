## M3 preview (docs/M1T-M3-PROPOSAL.md §3): original stills of the proposed Manager's Office for
## Shano's approval of its look, beside an ordinary Office Suite for scale. Classic figures only
## (the MakeHuman likeness stays private). Test tooling only (tools/ is not exported). Option B
## (with the plaque) was approved (8178713835) and is the room built in the game.
##
##   godot --path . --script res://tools/m3_preview.gd -- --out=DIR     (needs a display: xvfb-run)
## Writes DIR/m3-preview-sheet.png (4x scale).
## Created By Shane BlackbuRn
extends SceneTree

const SCALE := 4.0
const W := 6.0 * WorldGrid.BAY_W
const H := WorldGrid.FLOOR_H


class RoomPanel extends Node2D:
	var mode := "" # "office", or manager: "<plaque|plain>-<in|empty|night>"
	var t := 3.0

	func _draw() -> void:
		var s := Vector2(W if mode != "office" else 8.0 * WorldGrid.BAY_W, H)
		var rng := Paint.rng_for(4242)
		if mode == "office":
			RoomArt.draw_static(self, "office", s, rng)
			RoomArt.draw_animated(self, "office", s, 4242, t)
			return
		var parts := mode.split("-")
		var plaque := parts[0] == "plaque"
		var state := parts[1]
		RoomArt._manager_office(self, s, rng, plaque)
		RoomArt._shell(self, s)
		RoomArt._manager_office_anim(self, s, 4242, t, state == "in", state != "night")
		if state == "night":
			draw_rect(Rect2(Vector2.ZERO, s), Color(0.03, 0.05, 0.12, 0.55))
		if state == "in":
			var seat: Array = RoomArt.manager_seat(s)
			var look := PeopleArt.look_for(1, Person.Kind.FOUNDER)
			PeopleArt.draw_person(self, Vector2(seat[0], RoomArt.FLOOR_Y), seat[1], look, 0.0, false, true, 1.0,
					1.0, RoomArt.OFFICE_SEAT_H, 0.4)


func _init() -> void:
	var out_dir := "user://m3-preview"
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.get_slice("=", 1)
	var modes := ["plain-in", "plaque-in", "plain-empty", "plaque-night"]
	var labels := ["A  Without plaque, Shano at his desk", "B  With the RBSB-Tower plaque, Shano at his desk",
			"C  Without plaque, empty (he is on his rounds)", "D  With plaque, evening (lights off)"]
	var vp := SubViewport.new()
	var gap := 18.0
	var label_h := 26.0
	var col_w := 8.0 * WorldGrid.BAY_W * SCALE
	vp.size = Vector2i(int(2 * col_w + 3 * gap), int(3 * (H * SCALE + label_h) + 4 * gap + 30))
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var bg := ColorRect.new()
	bg.color = Color("161a20")
	bg.size = Vector2(vp.size)
	vp.add_child(bg)
	var title := Label.new()
	title.text = "M3 Manager's Office — PREVIEW for Shano's approval (not in the game yet). 6 bays; Office Suite (8 bays) for scale. Created By Shane BlackbuRn"
	title.position = Vector2(gap, 6)
	title.add_theme_font_size_override("font_size", 16)
	vp.add_child(title)
	for i in modes.size():
		var col := i % 2
		var row := i / 2
		var origin := Vector2(gap + col * (col_w + gap), 30 + gap + row * (H * SCALE + label_h + gap))
		var p := RoomPanel.new()
		p.mode = modes[i]
		p.position = origin + Vector2(0, label_h)
		p.scale = Vector2(SCALE, SCALE)
		vp.add_child(p)
		var l := Label.new()
		l.text = labels[i]
		l.position = origin
		l.add_theme_font_size_override("font_size", 15)
		vp.add_child(l)
	var o := RoomPanel.new()
	o.mode = "office"
	var orow := Vector2(gap, 30 + gap + 2 * (H * SCALE + label_h + gap))
	o.position = orow + Vector2(0, label_h)
	o.scale = Vector2(SCALE, SCALE)
	vp.add_child(o)
	var ol := Label.new()
	ol.text = "For scale: an ordinary Office Suite (8 bays, six staff), as in the game today"
	ol.position = orow
	ol.add_theme_font_size_override("font_size", 15)
	vp.add_child(ol)
	for _f in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(out_dir)
	var img := vp.get_texture().get_image()
	var path := out_dir.path_join("m3-preview-sheet.png")
	img.save_png(path)
	print("M3 preview written: %s (%dx%d)" % [path, img.get_width(), img.get_height()])
	quit(0)
