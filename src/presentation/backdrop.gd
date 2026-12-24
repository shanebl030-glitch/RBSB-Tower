## Screen-space sky, distant skyline and drifting clouds with camera-driven parallax.
## Everything is generated procedurally from a fixed seed (no image assets).
class_name Backdrop
extends CanvasLayer

const REPEAT := 2600.0

var camera: Camera2D
var _view: BackdropCanvas


func _ready() -> void:
	layer = -10
	_view = BackdropCanvas.new()
	_view.backdrop = self
	add_child(_view)


## P3.2: the sky's top, middle and horizon colours at the current time of day.
func sky_colors() -> Array[Color]:
	return [Color("2b5d8f"), Color("7fb0d6"), Color("f1d3b0")]


## P3.2: how strongly the stars show (0 by day).
func stars_alpha() -> float:
	return 0.0


func _process(_delta: float) -> void:
	_view.queue_redraw()


class Tower:
	var x: float
	var w: float
	var h: float
	var crown: int
	var lit: PackedVector2Array


class BackdropCanvas extends Node2D:
	var backdrop: Backdrop
	var _far: Array[Tower] = []
	var _near: Array[Tower] = []
	var _clouds: Array[Vector3] = [] # x, y, scale

	func _ready() -> void:
		var rng := Paint.rng_for(2026)
		_far = _make_towers(rng, 34, 60, 260, 70, 130)
		_near = _make_towers(rng, 26, 40, 200, 80, 150)
		for i in 9:
			_clouds.append(Vector3(rng.randf() * Backdrop.REPEAT, rng.randf_range(0.06, 0.38), rng.randf_range(0.7, 1.5)))

	func _make_towers(rng: RandomNumberGenerator, count: int, min_h: float, max_h: float, min_w: float, max_w: float) -> Array[Tower]:
		var list: Array[Tower] = []
		var x := 0.0
		for i in count:
			var t := Tower.new()
			t.w = rng.randf_range(min_w, max_w)
			t.h = rng.randf_range(min_h, max_h) * (1.6 if rng.randf() < 0.18 else 1.0)
			t.x = x
			t.crown = rng.randi() % 4
			for k in int(t.w * t.h / 900.0):
				if rng.randf() < 0.35:
					t.lit.append(Vector2(rng.randf_range(4, t.w - 6), rng.randf_range(8, t.h - 6)))
			list.append(t)
			x += t.w + rng.randf_range(-10, 30)
		return list

	func _draw() -> void:
		var vp := get_viewport().get_visible_rect().size
		var cam_pos := Vector2(1024, -600)
		var zoom := 1.0
		if backdrop.camera != null:
			cam_pos = backdrop.camera.get_screen_center_position()
			zoom = backdrop.camera.zoom.x
		# Sky gradient: deep blue overhead to a warm haze at the horizon.
		var horizon := vp.y * 0.5 + (0.0 - cam_pos.y) * zoom * 0.35 + 40.0
		var top := Color("2b5d8f")
		var mid := Color("7fb0d6")
		var haze := Color("f1d3b0")
		var h_clamped := clampf(horizon, -vp.y, vp.y * 2.0)
		# Fill only what can be seen: the world's opaque street and soil cover everything below
		# street level, and the distant street band (drawn last) covers everything from just
		# below the horizon down. Gradients are clipped with vgrad_band so they look the same.
		var street_y := vp.y * 0.5 - cam_pos.y * zoom
		var bottom := clampf(street_y + 2.0, 0.0, vp.y)
		var under_band := minf(h_clamped + 12.0, bottom)
		var sky := Rect2(0, minf(0, h_clamped - vp.y * 1.2), vp.x, maxf(vp.y * 1.2, h_clamped) - minf(0, h_clamped - vp.y * 1.2))
		Paint.vgrad_band(self, sky, top, mid, sky.position.y, under_band)
		Paint.vgrad_band(self, Rect2(0, h_clamped - vp.y * 0.25, vp.x, vp.y * 0.25), Color(mid, 0.0), haze, -INF, under_band)
		if under_band > h_clamped:
			draw_rect(Rect2(0, h_clamped, vp.x, under_band - h_clamped), haze)
		# Sun glow.
		Paint.glow(self, Vector2(vp.x * 0.78, h_clamped - vp.y * 0.32), Vector2(240, 180), Color(1.0, 0.93, 0.75, 0.35), 28)
		draw_circle(Vector2(vp.x * 0.78, h_clamped - vp.y * 0.32), 26, Color(1.0, 0.97, 0.88, 0.9), true, -1.0, true)
		# Clouds.
		var t := Time.get_ticks_msec() / 1000.0
		for c: Vector3 in _clouds:
			var cx := fposmod(c.x + t * 6.0 * c.z - cam_pos.x * zoom * 0.05, Backdrop.REPEAT) - 200.0
			var cy := c.y * vp.y + (h_clamped - vp.y * 0.5) * 0.4
			_cloud(Vector2(cx * (vp.x / 1600.0 + 0.4), cy), c.z * (0.8 + 0.2 * zoom))
		# Skylines.
		var far_scale := 0.75 + 0.25 * zoom
		var near_scale := 0.7 + 0.5 * zoom
		_skyline(_far, h_clamped + 6, cam_pos.x * zoom * 0.08, far_scale, Color("a9bccd"), Color(1.0, 0.95, 0.8, 0.0), vp, under_band)
		_skyline(_near, h_clamped + 10, cam_pos.x * zoom * 0.18, near_scale, Color("7d93a8"), Color(1.0, 0.93, 0.72, 0.45), vp, under_band)
		# Distant street level fades into the foreground.
		Paint.vgrad_band(self, Rect2(0, h_clamped + 10, vp.x, maxf(0.0, vp.y - h_clamped)), Color("6f8397"), Color("5d6f80"), -INF, bottom)

	func _skyline(list: Array[Tower], base_y: float, scroll: float, s: float, color: Color, window: Color, vp: Vector2, fill_to: float) -> void:
		var span := Backdrop.REPEAT * s
		var start := -fposmod(scroll, span) - span
		while start < vp.x:
			for tw: Tower in list:
				var x := start + tw.x * s
				if x > vp.x or x + tw.w * s < 0:
					continue
				var r := Rect2(x, base_y - tw.h * s, tw.w * s, tw.h * s)
				# Extend each building down to the street band so no gap shows between them.
				draw_rect(Rect2(r.position, Vector2(r.size.x, maxf(r.size.y, fill_to - r.position.y))), color)
				draw_rect(Rect2(r.position.x, r.position.y, 2 * s, r.size.y), color.lightened(0.08))
				match tw.crown:
					1:
						draw_rect(Rect2(r.position.x + r.size.x * 0.3, r.position.y - 10 * s, r.size.x * 0.4, 10 * s), color)
					2:
						draw_line(Vector2(r.get_center().x, r.position.y), Vector2(r.get_center().x, r.position.y - 24 * s), color, 1.5)
					3:
						Paint.colored_polygon(self, PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), Vector2(r.end.x, r.position.y + 8 * s)]), color.darkened(0.06))
				if window.a > 0.0:
					for p: Vector2 in tw.lit:
						draw_rect(Rect2(r.position + p * s, Vector2(3, 2) * s), window)
			start += span

	func _cloud(c: Vector2, s: float) -> void:
		var col := Color(1, 1, 1, 0.55)
		var shade := Color(0.86, 0.9, 0.96, 0.5)
		draw_circle(c + Vector2(-34, 6) * s, 18 * s, shade, true, -1.0, true)
		draw_circle(c + Vector2(30, 6) * s, 20 * s, shade, true, -1.0, true)
		draw_circle(c + Vector2(-14, -6) * s, 24 * s, col, true, -1.0, true)
		draw_circle(c + Vector2(14, -10) * s, 28 * s, col, true, -1.0, true)
		draw_circle(c + Vector2(0, 8) * s, 22 * s, col, true, -1.0, true)
