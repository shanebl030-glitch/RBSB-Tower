## Screen-space sky, distant skyline and drifting clouds with camera-driven parallax.
## Everything is generated procedurally from a fixed seed (no image assets).
## P3.2: the sky follows the game clock: night, dawn, day and dusk colours (RoomLighting.daylight),
## the sun's and moon's arcs, stars at night, and skyline windows lighting up after dusk.
## Created By Shane BlackbuRn
class_name Backdrop
extends CanvasLayer

const REPEAT := 2600.0

var camera: Camera2D
## P3.2: returns the game time in seconds; unset = always midday (menus, previews).
var time_source: Callable
var _view: BackdropCanvas

# Sky keyframes: top, middle and horizon haze.
const DAY_SKY: Array[Color] = [Color("2b5d8f"), Color("7fb0d6"), Color("f1d3b0")]
const NIGHT_SKY: Array[Color] = [Color("070c1c"), Color("111a33"), Color("26304a")]
## Mixed in at dawn and dusk (strongest half-way between night and day).
const TWILIGHT_SKY: Array[Color] = [Color("2f3f72"), Color("b9787a"), Color("f39a5c")]


func _ready() -> void:
	layer = -10
	_view = BackdropCanvas.new()
	_view.backdrop = self
	add_child(_view)


## P3.2: the sky's top, middle and horizon colours at the current time of day.
func sky_colors() -> Array[Color]:
	var d := daylight()
	var warm := sin(PI * d) * 0.75
	var out: Array[Color] = []
	for i in 3:
		var base: Color = NIGHT_SKY[i].lerp(DAY_SKY[i], d)
		out.append(base.lerp(TWILIGHT_SKY[i], warm * (0.45 if i == 0 else 1.0)))
	return out


## P3.2: how strongly the stars show (0 by day).
func stars_alpha() -> float:
	return clampf(1.0 - daylight() * 2.5, 0.0, 1.0)


## The game time of day in seconds (midday without a time source).
func time_of_day() -> int:
	if not time_source.is_valid():
		return 12 * 3600
	return posmod(int(time_source.call()), SimClock.SECONDS_PER_DAY)


func daylight() -> float:
	return RoomLighting.daylight(time_of_day())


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
	var _stars: Array[Vector3] = [] # x, y (fractions of the screen above the horizon), size

	func _ready() -> void:
		var rng := Paint.rng_for(2026)
		_far = _make_towers(rng, 34, 60, 260, 70, 130)
		_near = _make_towers(rng, 26, 40, 200, 80, 150)
		for i in 9:
			_clouds.append(Vector3(rng.randf() * Backdrop.REPEAT, rng.randf_range(0.06, 0.38), rng.randf_range(0.7, 1.5)))
		for i in 140:
			_stars.append(Vector3(rng.randf(), rng.randf_range(0.0, 0.95), rng.randf_range(0.6, 1.6)))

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
		var sky_c := backdrop.sky_colors()
		var top: Color = sky_c[0]
		var mid: Color = sky_c[1]
		var haze: Color = sky_c[2]
		var d := backdrop.daylight()
		var tod := backdrop.time_of_day()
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
		# Stars (night), above the haze.
		var stars := backdrop.stars_alpha()
		if stars > 0.0:
			for st: Vector3 in _stars:
				var p := Vector2(st.x * vp.x, h_clamped - 30.0 - st.y * maxf(0.0, h_clamped - 30.0))
				var tw := 0.75 + 0.25 * sin(st.x * 97.0 + st.y * 31.0)
				draw_rect(Rect2(p, Vector2(st.z, st.z)), Color(0.92, 0.95, 1.0, stars * tw * (0.35 + 0.65 * st.y)))
		# The sun crosses the sky from dawn to dusk; the moon from dusk to dawn.
		var sun_t := inverse_lerp(float(RoomLighting.DAWN_FROM), float(RoomLighting.DUSK_TO), float(tod))
		if sun_t > 0.0 and sun_t < 1.0:
			var sp := Vector2(vp.x * lerpf(0.1, 0.9, sun_t), h_clamped - sin(PI * sun_t) * vp.y * 0.42 + 10.0)
			var low := 1.0 - sin(PI * sun_t)
			var sun_col := Color(1.0, 0.97, 0.88).lerp(Color(1.0, 0.62, 0.32), low * low)
			Paint.glow(self, sp, Vector2(240, 180), Color(sun_col, 0.35), 28)
			draw_circle(sp, 26, Color(sun_col, 0.92), true, -1.0, true)
		var night_len := float(SimClock.SECONDS_PER_DAY - RoomLighting.DUSK_TO + RoomLighting.DAWN_FROM)
		var moon_t := float(posmod(tod - RoomLighting.DUSK_TO, SimClock.SECONDS_PER_DAY)) / night_len
		if moon_t > 0.0 and moon_t < 1.0:
			var mp := Vector2(vp.x * lerpf(0.88, 0.12, moon_t), h_clamped - sin(PI * moon_t) * vp.y * 0.38 + 10.0)
			Paint.glow(self, mp, Vector2(90, 70), Color(0.75, 0.82, 1.0, 0.18), 18)
			draw_circle(mp, 15, Color(0.93, 0.94, 0.88), true, -1.0, true)
			draw_circle(mp + Vector2(6, -3), 13, Color(top, 0.85), true, -1.0, true) # crescent
		# Clouds.
		var t := Time.get_ticks_msec() / 1000.0
		for c: Vector3 in _clouds:
			var cx := fposmod(c.x + t * 6.0 * c.z - cam_pos.x * zoom * 0.05, Backdrop.REPEAT) - 200.0
			var cy := c.y * vp.y + (h_clamped - vp.y * 0.5) * 0.4
			_cloud(Vector2(cx * (vp.x / 1600.0 + 0.4), cy), c.z * (0.8 + 0.2 * zoom), d)
		# Skylines.
		var far_scale := 0.75 + 0.25 * zoom
		var near_scale := 0.7 + 0.5 * zoom
		# Skylines darken at night and their windows light up from dusk.
		var night := 1.0 - d
		_skyline(_far, h_clamped + 6, cam_pos.x * zoom * 0.08, far_scale, Color("a9bccd").lerp(Color("1c2538"), night),
				Color(1.0, 0.86, 0.55, 0.75 * night), vp, under_band)
		_skyline(_near, h_clamped + 10, cam_pos.x * zoom * 0.18, near_scale, Color("7d93a8").lerp(Color("141b2b"), night),
				Color(1.0, 0.88, 0.6, lerpf(0.45, 0.95, night)), vp, under_band)
		# Distant street level fades into the foreground.
		Paint.vgrad_band(self, Rect2(0, h_clamped + 10, vp.x, maxf(0.0, vp.y - h_clamped)), Color("6f8397").lerp(Color("1d2433"), night),
				Color("5d6f80").lerp(Color("161c28"), night), -INF, bottom)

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

	func _cloud(c: Vector2, s: float, d: float = 1.0) -> void:
		var col := Color(0.34, 0.38, 0.5, 0.35).lerp(Color(1, 1, 1, 0.55), d)
		var shade := Color(0.24, 0.28, 0.38, 0.32).lerp(Color(0.86, 0.9, 0.96, 0.5), d)
		draw_circle(c + Vector2(-34, 6) * s, 18 * s, shade, true, -1.0, true)
		draw_circle(c + Vector2(30, 6) * s, 20 * s, shade, true, -1.0, true)
		draw_circle(c + Vector2(-14, -6) * s, 24 * s, col, true, -1.0, true)
		draw_circle(c + Vector2(14, -10) * s, 28 * s, col, true, -1.0, true)
		draw_circle(c + Vector2(0, 8) * s, 22 * s, col, true, -1.0, true)
