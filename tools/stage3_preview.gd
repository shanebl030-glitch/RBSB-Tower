## Interior depth stage 3 LOOK PREVIEW (docs/INTERIOR-DEPTH-STAGED-PROPOSAL.md, stage 3; scope approved in
## PR #3 comments 8299204750 / 8299320176): original stills of a proposed 2.5D room look, for Shano's and
## James's review BEFORE any production rollout. Nothing here is used by the game; tools/ is not exported.
##
## The look: a fixed parallel (oblique) projection. Depth z runs from the cut face of the room (z = 0) to its
## back wall (z = ZB); a point at depth z is drawn SHEAR px right and RISE px up per unit, so the floor shows as
## a shallow band, furniture shows its top and right-hand side faces, and the left wall's inner face shows.
## Horizontal slabs, vertical walls, no perspective and no scaling by depth: every person is the size they
## are in the game today. People stand in rows (front, back, and a walk lane at the cut face); everything is
## drawn back to front, so front-row furniture (desk panels, the counter, the bed) really covers what is
## behind it, and window glass is always behind the people.
##
## Every place keeps its x position from the game (RoomArt / RoomActivity / FounderDay): only the depth row
## is new, and it is drawing only.
##
## People: Classic figures (today's seated, lying and fallback art). With --sprites, standing and walking
## figures use the private MakeHuman set if it is present locally (as in the game); those renders are
## PRIVATE and never committed or posted.
##
##   xvfb-run -a godot --path . --script res://tools/stage3_preview.gd -- --out=DIR [--sprites]
## Writes DIR/S3-*.png. Created By Shane BlackbuRn
extends SceneTree

const H := WorldGrid.FLOOR_H
const BAY := WorldGrid.BAY_W
const COMP_W := 18.0 * WorldGrid.BAY_W # the two-floor sample: 576 px
const CREDIT := "Created By Shane BlackbuRn"


## One drawn panel: the two-floor sample ("comp") or one room ("room:<type>"), day or night, proposed depth look
## or today's art ("before").
class DepthPanel extends Node2D:
	const FY := RoomArt.FLOOR_Y
	const CEIL := RoomArt.CEIL
	const ZB := 24.0 # depth of the back wall
	const RISE := 0.55 # screen px up per unit of depth
	const FRONT_Z := 5.0
	const BACK_Z := 14.0
	const WALK_Z := 1.0
	const WALL_H := 70.0 # visible height of the back wall above its floor line

	var what := "comp"
	var night := false
	var before := false
	var shear := 0.3 # screen px right per unit of depth (0 = variant A: tops only, no side faces)
	var sprites: SpritePeople = null
	var founder_sprites: SpritePeople = null
	var zoom := 1.0
	var _w := 0.0 # current room width (for clipping)
	var _clip := PackedVector2Array()

	func _draw() -> void:
		if what == "comp":
			_comp()
		else:
			var type_id := what.get_slice(":", 1)
			_room(type_id, Vector2.ZERO, RoomArt.FLOOR_Y)

	# --- projection ----------------------------------------------------------------------------

	## Screen point of (x along the room, y above the floor, depth z).
	func P(x: float, y: float, z: float) -> Vector2:
		return Vector2(x + shear * z, FY - y - RISE * z)

	func _poly(pts: PackedVector2Array, col: Color) -> void:
		if col.a <= 0.0:
			return
		var inside := true
		for p: Vector2 in pts:
			if p.x < -0.01 or p.x > _w + 0.01:
				inside = false
				break
		if inside or _clip.is_empty():
			Paint.colored_polygon(self, pts, col)
			return
		for piece: PackedVector2Array in Geometry2D.intersect_polygons(pts, _clip):
			Paint.colored_polygon(self, piece, col)

	## A box: x0..x1, y0..y1 above the floor, depth z0 (front) .. z1 (back). Front, top and right side faces.
	func box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, col: Color,
			top: Color = Color(0, 0, 0, 0), side: Color = Color(0, 0, 0, 0)) -> void:
		var tc := top if top.a > 0.0 else col.lightened(0.16)
		var sc := side if side.a > 0.0 else col.darkened(0.24)
		if shear > 0.0:
			_poly(PackedVector2Array([P(x1, y0, z0), P(x1, y0, z1), P(x1, y1, z1), P(x1, y1, z0)]), sc)
		_poly(PackedVector2Array([P(x0, y1, z0), P(x1, y1, z0), P(x1, y1, z1), P(x0, y1, z1)]), tc)
		_poly(PackedVector2Array([P(x0, y0, z0), P(x1, y0, z0), P(x1, y1, z0), P(x0, y1, z0)]), col)

	## Just the front face of a box (a panel drawn over what stands behind it).
	func front(x0: float, x1: float, y0: float, y1: float, z: float, col: Color) -> void:
		_poly(PackedVector2Array([P(x0, y0, z), P(x1, y0, z), P(x1, y1, z), P(x0, y1, z)]), col)

	## A soft contact shadow on the floor under a footprint.
	func shadow(x0: float, x1: float, z0: float, z1: float, a: float = 0.16) -> void:
		for i in 3:
			var g := 1.5 * (2 - i)
			_poly(PackedVector2Array([P(x0 - g, 0, z0 - g * 0.5), P(x1 + g, 0, z0 - g * 0.5), P(x1 + g, 0, z1 + g),
					P(x0 - g, 0, z1 + g)]), Color(0, 0, 0, a / 3.0))

	## A rectangle on the back wall (x0..x1, y0..y1 above the floor).
	func wall_rect(x0: float, x1: float, y0: float, y1: float, col: Color) -> void:
		front(x0, x1, y0, y1, ZB, col)

	func wall_line(x0: float, y0: float, x1: float, y1: float, col: Color, w: float = 1.0) -> void:
		draw_line(P(x0, y0, ZB), P(x1, y1, ZB), col, w, true)

	# --- interaction anchors (James 8300173381 / 8301257492) -------------------------------------

	## How far to raise a seated typist's hands (PeopleArt hand_lift) so they rest on a surface `surface_top`
	## px above the floor: the hips sit on the seat, and the hands are drawn 0.4 px above hip height + 1.
	static func typing_hand_lift(look: PeopleArt.Look, seat_h: float, surface_top: float) -> float:
		var hip_above := minf(seat_h, look.height * 0.47)
		return maxf(surface_top + 1.0 - (hip_above + 0.4), 0.0)

	## Desk things placed from the sitter's anchor (chair x) and facing, never by a blanket flip: the keyboard
	## under their typing hands (PeopleArt reaches 9 px forward), the monitor beyond it, its screen turned back
	## towards them and part way to the viewer (screen_normal is in (x, depth) and points at the sitter).
	static func desk_props(chair_x: float, facing: float) -> Dictionary:
		return {"monitor_x": chair_x + facing * 17.0, "keyboard_x": chair_x + facing * 9.0,
				"screen_normal": Vector2(-facing, -1.0).normalized()}

	## The bed's pillows as rectangles in (x along the room, depth z).
	func bed_pillows() -> Array:
		var bx0 := BAY * 8.0 + 12.0
		return [Rect2(bx0 + 2, 4.0, 12.0, 6.5), Rect2(bx0 + 2, 11.0, 12.0, 7.0)]

	## A flat monitor at (mx, depth zc) standing on a top `top` px high, turned to face `facing`'s sitter.
	func monitor(mx: float, zc: float, facing: float, top: float, lit: bool, i: int) -> void:
		var n: Vector2 = desk_props(0.0, facing)["screen_normal"]
		var half := Vector2(3.2, -3.2 * facing) # along the panel, in (x, z)
		var a := Vector2(mx, zc) - half
		var b := Vector2(mx, zc) + half
		var back := -n * 1.0
		var dark := Color("1f2329")
		box(mx - 0.6, mx + 0.6, top, top + 4, zc - 0.6, zc + 0.6, Color("3a4048"))
		box(mx - 2.5, mx + 2.5, top, top + 0.7, zc - 1.6, zc + 1.6, Color("3a4048"))
		var y0 := top + 4.0
		var y1 := top + 14.0
		_poly(PackedVector2Array([P(a.x + back.x, y0, a.y + back.y), P(b.x + back.x, y0, b.y + back.y), P(b.x + back.x, y1, b.y + back.y), P(a.x + back.x, y1, a.y + back.y)]), dark.darkened(0.2))
		_poly(PackedVector2Array([P(a.x, y0, a.y), P(b.x, y0, b.y), P(b.x, y1, b.y), P(a.x, y1, a.y)]), dark)
		var t := 0.12
		var ia := a.lerp(b, t)
		var ib := a.lerp(b, 1.0 - t)
		var scr := Color.from_hsv(0.55, 0.45, 0.62) if lit else Color("1b2026")
		_poly(PackedVector2Array([P(ia.x, y0 + 1.0, ia.y), P(ib.x, y0 + 1.0, ib.y), P(ib.x, y1 - 1.0, ib.y), P(ia.x, y1 - 1.0, ia.y)]), scr)
		if lit:
			for l in 3:
				var yy := y1 - 3.0 - l * 2.2
				var e := ia.lerp(ib, 0.35 + 0.15 * ((i + l) % 3))
				draw_line(P(ia.x, yy, ia.y).lerp(P(ib.x, yy, ib.y), 0.1), P(e.x, yy, e.y), Color(1, 1, 1, 0.5), 0.6)
			if night:
				Paint.glow(self, P(mx - facing * 4.0, top + 9.0, zc), Vector2(6, 5), Color(0.6, 0.8, 1.0, 0.18), 6)

	## A keyboard on a top, centred under the typing hands.
	func keyboard(kx: float, z: float, top: float) -> void:
		box(kx - 3.6, kx + 3.6, top, top + 0.8, z - 1.2, z + 1.4, Color("2a2e33"), Color("3b4047"))

	# --- the two-floor sample --------------------------------------------------------------------

	func _comp() -> void:
		var total_h := 3.0 * H + 60.0
		# Sky and a distant city behind the tower (original, simple).
		var sky_top := Color("1a2742") if night else Color("7fb2dc")
		var sky_bot := Color("33415e") if night else Color("d7e8f2")
		Paint.vgrad(self, Rect2(-400, -60, COMP_W + 800, total_h + 60), sky_top, sky_bot)
		var rng := Paint.rng_for(913)
		var x := -400.0
		while x < COMP_W + 400:
			var bw := rng.randf_range(24, 60)
			var bh := rng.randf_range(70, 210)
			var base := 2.0 * H + 40.0
			var c := Color("243049") if night else Color("a9bfd1")
			draw_rect(Rect2(x, base - bh, bw - 4, bh + H), c)
			if night:
				for wy in range(int(base - bh) + 6, int(base), 9):
					for wx in range(int(x) + 4, int(x + bw) - 6, 7):
						if rng.randf() < 0.35:
							draw_rect(Rect2(wx, wy, 2, 3), Color(1.0, 0.85, 0.55, 0.55))
			x += bw
		# Street.
		draw_rect(Rect2(-400, 2.0 * H + 40.0 + H, COMP_W + 800, 60), Color("2b2e33") if night else Color("6d7177"))
		# Floor 2 (upper): Office Suite and Manager's Office; floor 1: Apartment and Café; ground floor base.
		var y2 := 40.0
		var y1 := 40.0 + H
		_room("office", Vector2(0, y2), FY)
		_room("manager_office", Vector2(8 * BAY, y2), FY)
		_room("apartment", Vector2(0, y1), FY)
		_room("cafe", Vector2(12 * BAY, y1), FY)
		draw_set_transform(Vector2.ZERO)
		_ground_base(Vector2(0, y1 + H))
		# Roof edges and the facade columns at the building's ends.
		var roof := Color("3a3f47")
		draw_rect(Rect2(-3, y2 - 5, 14 * BAY + 6, 5), roof)
		draw_rect(Rect2(14 * BAY - 3, y1 - 5, 4 * BAY + 6, 5), roof)
		draw_rect(Rect2(-4, y2 - 5, 4, 3 * H + 5), Color("2a2f36"))
		draw_rect(Rect2(COMP_W, y1 - 5, 4, 2 * H + 5), Color("2a2f36"))
		draw_rect(Rect2(14 * BAY, y2 - 5, 4, H), Color("2a2f36"))

	func _ground_base(o: Vector2) -> void:
		draw_rect(Rect2(o, Vector2(COMP_W, H)), Color("20252c"))
		var glass := Color(0.55, 0.62, 0.70, 0.25) if not night else Color(0.95, 0.82, 0.55, 0.18)
		var bx := 0.0
		while bx < COMP_W:
			draw_rect(Rect2(o.x + bx + 3, o.y + 10, 2 * BAY - 6, H - 20), glass)
			bx += 2 * BAY
		draw_rect(Rect2(o.x, o.y + H - 8, COMP_W, 8), Color("4a4f57"))

	# --- one room ------------------------------------------------------------------------------

	func _room(type_id: String, origin: Vector2, _fy: float) -> void:
		var w := float(_width(type_id))
		draw_set_transform(origin)
		_w = w
		_clip = PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, H), Vector2(0, H)])
		if before:
			_before(type_id, w)
		else:
			_depth_room(type_id, w)
		_clip = PackedVector2Array()

	static func _width(type_id: String) -> int:
		match type_id:
			"office", "office_pairs":
				return 8 * int(BAY)
			"apartment":
				return 12 * int(BAY)
		return 6 * int(BAY)

	## Today's art with today's people placement (for before/after).
	func _before(type_id: String, w: float) -> void:
		var s := Vector2(w, H)
		var rng := Paint.rng_for(_seed(type_id))
		RoomArt.draw_static(self, type_id, s, rng)
		RoomArt.draw_animated(self, type_id, s, _seed(type_id), 3.0)
		for p: Dictionary in _people(type_id, w, true):
			_person(p, true)
		if night:
			draw_rect(Rect2(Vector2.ZERO, s), Color(1.0, 0.8, 0.5, 0.05))

	static func _seed(type_id: String) -> int:
		return {"office": 4242, "apartment": 5151, "cafe": 6161, "manager_office": 7171}.get(type_id, 1)

	func _depth_room(type_id: String, w: float) -> void:
		var items: Array = [] # [z, order, Callable]
		match type_id:
			"office":
				_office(w, items)
			"cafe":
				_cafe(w, items)
			"apartment":
				_apartment(w, items)
			"manager_office":
				_manager(w, items)
			"office_pairs":
				_office_pairs(w, items)
		for p: Dictionary in _people(type_id, w, false):
			var pz: float = p["z"]
			items.append([pz, 1, _person.bind(p, false)])
		items.sort_custom(func(a: Array, b: Array) -> bool:
			return float(a[0]) > float(b[0]) or (float(a[0]) == float(b[0]) and int(a[1]) < int(b[1])))
		for it: Array in items:
			(it[2] as Callable).call()
		_lights(type_id, w)
		# Ceiling band (the slab above, seen edge on) and this floor's slab with its lit edge.
		Paint.vgrad(self, Rect2(0, 0, w, CEIL), Color("2d3138"), Color("3a3f47"))
		Paint.vgrad(self, Rect2(0, FY, w, RoomArt.SLAB), Color("5a5f68"), Color("3c4048"))
		draw_line(Vector2(0, FY + 0.5), Vector2(w, FY + 0.5), Color("8a9099"), 1.0)
		# Party walls at both ends (the cut edge of the side walls).
		draw_rect(Rect2(0, 0, 2, FY), RoomArt.FRAME)
		draw_rect(Rect2(w - 2, 0, 2, FY), RoomArt.FRAME)

	## The room shell in depth: back wall, floor band, the left wall's inner face and a skirting line.
	func _shell(w: float, wall_top: Color, wall_bot: Color, floor_c: Color, plank: float = 4.0) -> void:
		Paint.vgrad(self, Rect2(0, CEIL, w, FY - CEIL), wall_top, wall_bot)
		# Floor band from the cut face to the back wall.
		_poly(PackedVector2Array([P(0, 0, 0), P(w, 0, 0), P(w, 0, ZB), P(0, 0, ZB)]), floor_c)
		# Boards run along the room; darker towards the back (soft occlusion under the wall).
		var z := 0.0
		var i := 0
		while z < ZB:
			var c := floor_c.darkened(0.04 + 0.05 * (z / ZB)) if i % 2 == 0 else floor_c.lightened(0.03).darkened(0.05 * (z / ZB))
			_poly(PackedVector2Array([P(0, 0, z), P(w, 0, z), P(w, 0, minf(z + plank, ZB)), P(0, 0, minf(z + plank, ZB))]), c)
			var sx := fposmod(float(i) * 37.0, 60.0)
			while sx < w:
				draw_line(P(sx, 0, z), P(sx, 0, minf(z + plank, ZB)), Color(0, 0, 0, 0.10), 0.6)
				sx += 60.0
			z += plank
			i += 1
		_poly(PackedVector2Array([P(0, 0, ZB - 3), P(w, 0, ZB - 3), P(w, 0, ZB), P(0, 0, ZB)]), Color(0, 0, 0, 0.10))
		# Skirting along the back wall.
		wall_rect(0, w, 0, 2.5, wall_bot.darkened(0.25))
		# The left wall's inner face (seen because the back is drawn to the right).
		if shear > 0.0:
			_poly(PackedVector2Array([P(0, 0, 0), P(0, 0, ZB), P(0, WALL_H + RISE * ZB, ZB), P(0, WALL_H + RISE * ZB, 0)]), wall_bot.darkened(0.14))

	## A window in the back wall with the view beyond it: day sky and city, or night.
	func window(x0: float, x1: float, y0: float, y1: float, seed_value: int) -> void:
		var a := P(x0, y1, ZB)
		var b := P(x1, y0, ZB)
		var r := Rect2(a, b - a)
		if night:
			Paint.vgrad(self, r, Color("0e1628"), Color("1f2b45"))
		else:
			Paint.vgrad(self, r, Color("8cc0e6"), Color("dcebf3"))
		var rng := Paint.rng_for(seed_value)
		var x := r.position.x
		while x < r.end.x:
			var bw := minf(rng.randf_range(5, 11), r.end.x - x)
			var bh := rng.randf_range(0.25, 0.75) * r.size.y
			var c := Color("1a2438") if night else Color(0.55, 0.66, 0.76, 0.85)
			draw_rect(Rect2(x, r.end.y - bh, bw - 1.0, bh), c)
			if night:
				var wy := r.end.y - bh + 2.0
				while wy < r.end.y - 2.0:
					var wx := x + 1.0
					while wx < x + bw - 2.0:
						if rng.randf() < 0.4:
							draw_rect(Rect2(wx, wy, 1.0, 1.2), Color(1.0, 0.84, 0.5, 0.75))
						wx += 2.5
					wy += 3.0
			x += bw
		if not night:
			# Tree tops and a soft reflection on the glass.
			var tx := r.position.x
			while tx < r.end.x:
				draw_circle(Vector2(tx, r.end.y - 2.0), rng.randf_range(2.5, 4.5), Color(0.36, 0.55, 0.34, 0.9))
				tx += rng.randf_range(3.0, 6.0)
			Paint.colored_polygon(self, PackedVector2Array([r.position + Vector2(r.size.x * 0.15, 0), r.position + Vector2(r.size.x * 0.32, 0),
					r.position + Vector2(r.size.x * 0.12, r.size.y), r.position + Vector2(0, r.size.y)]), Color(1, 1, 1, 0.10))
		# Frame and mullions.
		var fc := Color("2b2f35")
		draw_rect(r, fc, false, 1.2)
		var n := maxi(1, int(r.size.x / 18.0))
		for i in range(1, n + 1):
			var mx := r.position.x + r.size.x * i / float(n + 1)
			draw_line(Vector2(mx, r.position.y), Vector2(mx, r.end.y), fc, 0.9)
		wall_rect(x0 - 2, x1 + 2, y0 - 1.5, y0, Color("e9e5dd"))

	func plant(x: float, z: float, h: float, seed_value: int, pot: Color = Color("d8d2c6")) -> void:
		var pw := h * 0.3
		box(x - pw * 0.5, x + pw * 0.5, 0, h * 0.3, z, z + pw * 0.8, pot)
		var rng := Paint.rng_for(seed_value)
		var c := P(x + pw * 0.2, h * 0.62, z + pw * 0.4)
		for i in 7:
			var off := Vector2(rng.randf_range(-h * 0.22, h * 0.22), rng.randf_range(-h * 0.3, h * 0.25))
			draw_circle(c + off, h * rng.randf_range(0.11, 0.17), Color("4f7d45").darkened(rng.randf_range(0.0, 0.25)))
		for i in 4:
			var off := Vector2(rng.randf_range(-h * 0.15, h * 0.15), rng.randf_range(-h * 0.25, h * 0.1))
			draw_circle(c + off, h * 0.07, Color("77a463"))

	func pendant(x: float, z: float, drop: float, col: Color) -> void:
		var lamp := P(x, WALL_H + RISE * ZB - drop, z)
		draw_line(Vector2(lamp.x, 0), lamp, Color("1b1b1b"), 0.7)
		Paint.colored_polygon(self, PackedVector2Array([lamp + Vector2(-4, 5), lamp + Vector2(4, 5), lamp + Vector2(2, 0), lamp + Vector2(-2, 0)]), col)

	# --- rooms ----------------------------------------------------------------------------------

	func _office(w: float, items: Array) -> void:
		var seed_value := _seed("office")
		var span := RoomArt._office_open_span(Vector2(w, H), seed_value)
		var left_meeting := span.x > 20.0
		_shell(w, Color("eceae5"), Color("dcd8cf"), Color("8e8a83"), 3.0)
		# Back wall: oak slat panels at the ends, a wide window band over the open-plan area.
		var wx0 := span.x + 4.0
		var wx1 := span.y - 4.0
		window(wx0, wx1, 30, 62, seed_value)
		for sx in range(0, int(w), 3):
			if float(sx) < wx0 - 6.0 or float(sx) > wx1 + 6.0:
				wall_rect(sx, sx + 2.0, 3, WALL_H - 2, Color("b98d5e") if sx % 6 == 0 else Color("a87c50"))
		# Storage credenza along the back wall under the window, with files and a plant.
		items.append([ZB - 4.0, 0, func() -> void:
			box(wx0, wx1, 0, 17, ZB - 5.0, ZB - 0.5, Color("c9a477"), Color("dcc096"))
			var rng := Paint.rng_for(seed_value + 3)
			var bx := wx0 + 4.0
			while bx < wx1 - 8.0:
				var bw := 2.0 + float(rng.randi() % 3)
				front(bx, bx + bw, 17, 17 + 6 + float(rng.randi() % 3), ZB - 3.0, RoomArt.ACCENTS[rng.randi() % RoomArt.ACCENTS.size()].darkened(0.3))
				bx += bw + (6.0 if rng.randf() < 0.2 else 0.8)
			for dx in range(int(wx0) + 14, int(wx1) - 8, 28):
				draw_line(P(dx, 3, ZB - 5.0), P(dx, 15, ZB - 5.0), Color(0, 0, 0, 0.15), 0.7)
			plant(wx1 - 10.0, ZB - 4.5, 20, seed_value + 9)])
		# Meeting corner behind a glass partition (the same side as in the game).
		var mx0 := 4.0 if left_meeting else w - BAY * 2.6 - 4.0
		var mx1 := mx0 + BAY * 2.6
		var px := mx1 if left_meeting else mx0
		var mc := (mx0 + mx1) * 0.5
		items.append([8.0, 0, func() -> void:
			shadow(mc - 18, mc + 18, 5, 11)
			box(mc - 18, mc + 18, 17, 19, 5, 11, Color("e9e4da"))
			box(mc - 1.5, mc + 1.5, 0, 17, 7.5, 8.5, Color("5a5f66"))
			_side_chair(mc - 25, 8.0, 1.0, Color("6f7d72"))
			_side_chair(mc + 25, 8.0, -1.0, Color("6f7d72"))
			box(mc - 4, mc + 3, 19, 20, 7, 9, Color("f5f2ea"))])
		items.append([0.5, 2, func() -> void:
			# The glass partition: a plane across the room's depth.
			_poly(PackedVector2Array([P(px, 0, 0), P(px, 0, ZB), P(px, WALL_H + RISE * ZB, ZB), P(px, WALL_H + RISE * ZB, 0)]),
					Color(0.75, 0.88, 0.96, 0.16))
			draw_line(P(px, 0, 0), P(px, WALL_H + RISE * ZB, 0), Color("3a424c"), 1.2)
			draw_line(P(px, 0, ZB), P(px, 0, 0), Color("3a424c"), 0.8)])
		# Desks: front row (spots 0-2) and back row (spots 3-5) at their game x positions.
		var desks := RoomArt.office_desks(span.x, span.y)
		for i in desks.size():
			var d: Array = desks[i]
			var rz := FRONT_Z if float(d[1]) <= 0.0 else BACK_Z
			var sp := RoomArt.spot_place("office", Vector2(w, H), seed_value, i)
			_desk_items((sp[0] as Vector2).x, float(sp[1]), rz, i, items)
		plant(span.y - 4.0 if left_meeting else span.x - 2.0, 2.0, 24, seed_value + 5)

	## One desk and its chair, placed from the sitter's anchor: chair at `chair_x`, facing `f` (the desk is in
	## front of them, the chair back behind them, the monitor and keyboard on their facing side).
	func _desk_items(chair_x: float, f: float, rz: float, i: int, items: Array) -> void:
		var top := FurnitureAnchors.OFFICE_DESK_TOP
		var dx := chair_x + f * 9.0 # the desk's centre, as in RoomArt (chair at the desk's end, facing it)
		var oak := Color("d2b48a")
		var dark := Color("3d434b")
		var props := desk_props(chair_x, f)
		var lit := not (night and i % 3 != 0)
		# Behind the worker: the desk's top, pedestal (far end), frame (near end), monitor, keyboard and chair.
		items.append([rz + 0.5, 0, func() -> void:
			shadow(dx - 15, dx + 15, rz - 2, rz + 6, 0.14)
			var ped := dx + f * 9.5
			box(ped - 4.5, ped + 4.5, 0, top - 2.5, rz, rz + 6, dark)
			var leg := dx - f * 13.25
			box(leg - 0.75, leg + 0.75, 0, top - 2.5, rz, rz + 6, dark)
			box(dx - 15, dx + 15, top - 2.5, top, rz - 2, rz + 6, oak, oak.lightened(0.2))
			monitor(float(props["monitor_x"]), rz + 3.0, f, top, lit, i)
			keyboard(float(props["keyboard_x"]), rz - 0.2, top)
			box(float(props["keyboard_x"]) + f * 6.0 - 1.0, float(props["keyboard_x"]) + f * 6.0 + 1.0, top, top + 0.6, rz - 0.6, rz + 0.8, Color("2a2e33"))
			var cx := chair_x
			var seat := FurnitureAnchors.OFFICE_CHAIR_TOP
			box(cx - 5, cx + 5, seat - 2.5, seat, rz - 1, rz + 3, Color("2e3640"))
			var bx := cx - f * 5.5
			box(bx - 1, bx + 1, seat, 25, rz, rz + 2.5, Color("2e3640"))
			box(cx - 0.6, cx + 0.6, 2, seat - 2.5, rz + 0.5, rz + 1.5, Color("6b737c"))
			box(cx - 5, cx + 5, 0, 1.2, rz - 1, rz + 3, Color("50565e"))])
		# In front of the worker: the top's front edge and the modesty panel (they cover the legs under the desk).
		items.append([rz - 2.0, 0, func() -> void:
			front(dx - 15, dx + 15, top - 2.5, top, rz - 2, oak.darkened(0.12))
			var p0 := dx - 14.0 if f < 0.0 else dx - 12.5
			var p1 := dx + 12.5 if f < 0.0 else dx + 14.0
			front(p0, p1, 7, top - 2.5, rz - 1.6, Color("e4ddd1"))
			draw_line(P(p0, 7, rz - 1.6), P(p1, 7, rz - 1.6), Color(0, 0, 0, 0.18), 0.6)])

	## Mirrored places (compact office benches seat pairs facing each other, RoomLayout.spot): the same desk
	## drawing follows each sitter's facing.
	func _office_pairs(w: float, items: Array) -> void:
		_shell(w, Color("eceae5"), Color("dcd8cf"), Color("8e8a83"), 3.0)
		window(20, w - 20, 30, 62, 99)
		var k := 0
		for c: Array in mirrored_places(w):
			_desk_items(float(c[0]), float(c[1]), float(c[2]), k, items)
			k += 1

	static func mirrored_places(w: float) -> Array:
		var out: Array = []
		for pair in 2:
			var base := 30.0 + pair * w * 0.5
			out.append([base, 1.0, FRONT_Z if pair == 0 else BACK_Z])
			out.append([base + 66.0, -1.0, FRONT_Z if pair == 0 else BACK_Z])
		return out

	func _side_chair(x: float, z: float, facing: float, col: Color) -> void:
		var seat := FurnitureAnchors.SIDE_CHAIR_TOP
		box(x - 5, x + 5, seat - 2.5, seat, z - 2.5, z + 2.5, col)
		var bx := x - facing * 5.0
		box(bx - 1, bx + 1, seat, seat + 13, z - 2.5, z + 2.5, col.darkened(0.1))
		for lx: float in [x - 4.5, x + 4.0]:
			box(lx, lx + 0.9, 0, seat - 2.5, z - 2, z - 1.2, Color("2b2b2b"))
			box(lx, lx + 0.9, 0, seat - 2.5, z + 1.5, z + 2.3, Color("2b2b2b"))

	func _cafe(w: float, items: Array) -> void:
		var seed_value := _seed("cafe")
		_shell(w, Color("f0e6d5"), Color("e2d3ba"), Color("a97d55"), 3.5)
		# Back wall: fluted timber below, a window on the seating side, menu board and shelves over the bar.
		wall_rect(0, w, 2.5, 26, Color("8d5b3a"))
		for fx in range(2, int(w), 3):
			wall_line(fx, 3, fx, 25, Color(0, 0, 0, 0.14), 0.6)
		window(8, w * 0.46, 32, 64, seed_value)
		var c0 := w * 0.52
		var cw := w * 0.44
		var board := Rect2(P(c0 + 10, 64, ZB), P(c0 + cw - 10, 46, ZB) - P(c0 + 10, 64, ZB))
		Paint.box(self, board, Color("2f3a34"), 1, Color("6f442a"), 1)
		var rng := Paint.rng_for(seed_value)
		for i in 4:
			draw_line(board.position + Vector2(4, 4 + i * 3.5), board.position + Vector2(4 + board.size.x * rng.randf_range(0.35, 0.6), 4 + i * 3.5), Color(0.95, 0.93, 0.85, 0.7), 0.8)
			draw_line(board.position + Vector2(board.size.x - 10, 4 + i * 3.5), board.position + Vector2(board.size.x - 4, 4 + i * 3.5), Color("f3c66b"), 0.8)
		for sy: float in [36.0, 42.0]:
			wall_rect(c0 + 6, c0 + cw - 4, sy, sy + 1.2, Color("5a3622"))
			var jx := c0 + 8.0
			while jx < c0 + cw - 8:
				wall_rect(jx, jx + 3, sy + 1.2, sy + 4.5, Color(0.9, 0.86, 0.8, 0.9) if int(jx) % 2 == 0 else Color("7a5230"))
				jx += 5.0
		var seats := RoomArt.cafe_seats(Vector2(w, H))
		var tables := maxi(1, int((w * 0.5) / 44.0))
		# The bar: back counter with the espresso machine, then the serving counter (its front covers the
		# barista side), pastry case on top.
		items.append([ZB - 2.0, 0, func() -> void:
			box(c0 + 4, c0 + cw, 0, 24, ZB - 4, ZB - 0.5, Color("6f442a"), Color("e9e6e0"))
			box(c0 + 10, c0 + 28, 24, 36, ZB - 3.5, ZB - 1, Color("b9c0c7"))
			box(c0 + 12, c0 + 26, 31, 33, ZB - 3.6, ZB - 3.4, Color("2a2f35"))
			for gx: float in [c0 + 34.0, c0 + 40.0]:
				box(gx, gx + 4, 24, 33, ZB - 3, ZB - 1.5, Color("3b3f45"))])
		items.append([13.0, 0, func() -> void:
			shadow(c0, c0 + cw, 13, 19, 0.18)
			box(c0, c0 + cw, 0, 24, 13, 19, Color("8a5c39"), Color("efece7"), Color("6b4329"))
			for fx in range(int(c0) + 2, int(c0 + cw), 3):
				draw_line(P(fx, 1, 13), P(fx, 23, 13), Color(0, 0, 0, 0.13), 0.6)
			box(c0 - 1.5, c0 + cw + 1.5, 24, 26.5, 12.5, 19.5, Color("e6e2db"), Color("f4f2ee"))
			draw_line(P(c0, 3, 13), P(c0 + cw, 3, 13), Color(1.0, 0.85, 0.55, 0.55 if night else 0.25), 1.0)
			for st_i in range(2 * tables, seats.size()):
				var mx: float = seats[st_i][0]
				box(mx - 1.5, mx + 1.5, 26.5, 29.5, 14.0, 15.6, Color("f7f4ee"))
			var case_x := c0 + cw - 30
			box(case_x, case_x + 26, 26.5, 38, 14, 18, Color(0.85, 0.93, 1.0, 0.28), Color(0.9, 0.96, 1.0, 0.35), Color(0.8, 0.9, 1.0, 0.25))
			var prng := Paint.rng_for(seed_value + 1)
			for k in 5:
				draw_circle(P(case_x + 4 + k * 4.5, 29.5, 15), 1.6, RoomArt.ACCENTS[prng.randi() % RoomArt.ACCENTS.size()].lightened(0.25))])
		# Stools in front of the counter, tables and chairs in the front row (game x positions).
		for i in range(2 * tables, seats.size()):
			var sx: float = seats[i][0]
			items.append([10.0 + 0.5, 0, func() -> void:
				var st := FurnitureAnchors.STOOL_TOP
				shadow(sx - 4, sx + 4, 8.5, 11.5, 0.12)
				box(sx - 0.7, sx + 0.7, 0, st - 2.5, 9.5, 10.5, Color("2b2b2b"))
				box(sx - 4, sx + 4, 0, 0.8, 8.5, 11.5, Color("2b2b2b"))
				box(sx - 5, sx + 5, st - 2.5, st, 8, 12, Color("b07a4a"))])
		for i in tables:
			var tx := 22.0 + i * 44.0
			items.append([FRONT_Z + 0.5, 0, func() -> void:
				shadow(tx - 10, tx + 10, 2, 9, 0.14)
				box(tx - 0.9, tx + 0.9, 0, FurnitureAnchors.CAFE_TABLE_TOP - 2.5, 5, 6, Color("2b2b2b"))
				box(tx - 4, tx + 4, 0, 0.8, 3.5, 7.5, Color("2b2b2b"))
				_side_chair(tx - 14, FRONT_Z, 1.0, Color("b5753f"))
				_side_chair(tx + 14, FRONT_Z, -1.0, Color("b5753f"))])
			var tt := FurnitureAnchors.CAFE_TABLE_TOP
			items.append([FRONT_Z + 0.2, 0, func() -> void:
				# The table top (behind the sitters' hands, which rest on it), with a cup in front of each place.
				box(tx - 9, tx + 9, tt - 2.5, tt, 2.4, 8.5, Color("d6cdbf"), Color("ece6dc"))
				box(tx - 7.5, tx - 4.5, tt, tt + 2.5, 5.5, 7, Color("f7f4ee"))
				box(tx + 4.5, tx + 7.5, tt, tt + 2.5, 5.5, 7, Color("f7f4ee"))
				box(tx - 2, tx + 2, tt, tt + 0.6, 4.5, 7.5, Color("f0ebe2"))])
			items.append([FRONT_Z - 2.6, 0, func() -> void:
				# Its front edge, in front of the sitters' knees.
				front(tx - 9, tx + 9, tt - 2.5, tt, 2.4, Color("c4baab"))])
		plant(w * 0.47, 20.0, 24, seed_value + 4, Color("c9734f"))

	func _apartment(w: float, items: Array) -> void:
		var seed_value := _seed("apartment")
		_shell(w, Color("efe9df"), Color("e0d6c6"), Color("b58d62"), 4.0)
		var living_end := BAY * 5.0
		var kitchen_end := BAY * 8.0
		var sofa_c := Color("a99a86")
		var duvet := Color("8fa58a")
		# Back wall: windows to the living room and bedroom, kitchen splashback and wall cabinets.
		window(BAY * 1.2, BAY * 1.2 + BAY * 2.2, 22, 62, seed_value)
		window(kitchen_end + 4 + BAY * 1.6, kitchen_end + 4 + BAY * 3.2, 24, 60, seed_value + 1)
		wall_rect(living_end + 4, kitchen_end - 24, 24, 38, Color("d9d2c5"))
		items.append([ZB - 0.2, 0, func() -> void:
			box(living_end + 4, kitchen_end - 26, 40, 56, ZB - 4, ZB, Color("c8a57c"))
			for k in 3:
				var kx := living_end + 4 + (kitchen_end - 30 - living_end - 4) * (k + 1) / 3.0
				draw_line(P(kx, 41, ZB - 4), P(kx, 55, ZB - 4), Color(0, 0, 0, 0.18), 0.6)
			# A framed print over the bed.
			var fr := Rect2(P(kitchen_end + 12, 52, ZB), P(kitchen_end + 40, 36, ZB) - P(kitchen_end + 12, 52, ZB))
			Paint.box(self, fr, Color("efe8da"), 0, Color("6b4a33"), 1)
			Paint.colored_polygon(self, PackedVector2Array([fr.position + Vector2(3, fr.size.y - 3), fr.position + Vector2(fr.size.x * 0.45, fr.size.y * 0.45),
					fr.position + Vector2(fr.size.x - 3, fr.size.y - 3)]), Color("8fa58a"))])
		# Partitions (the back half only: the room is cut away in front of them).
		for wx: float in [living_end, kitchen_end]:
			items.append([11.5, 3, func() -> void:
				box(wx - 1.5, wx + 1.5, 0, WALL_H + RISE * ZB, 12, ZB, Color("d8cfc0"))
				front(wx - 1.5, wx + 1.5, 0, 62, 12, Color("cfc5b4"))])
		# Living room: floor lamp, sofa, rug, coffee table, TV unit.
		items.append([ZB - 3.0, 0, func() -> void:
			box(11, 13, 0, 46, ZB - 4, ZB - 3, Color("2d2d2d"))
			box(6, 18, 46, 56, ZB - 6, ZB - 1, Color("f1e3c6"))
			box(living_end - 46, living_end - 6, 0, 12, ZB - 6, ZB - 1, Color("3a3f46"))
			box(living_end - 42, living_end - 10, 14, 36, ZB - 3.5, ZB - 3, Color("15181c"))
			if night:
				pass
			box(living_end - 27, living_end - 25, 12, 14, ZB - 3.5, ZB - 3, Color("2a2e33"))])
		items.append([17.0, 0, func() -> void:
			_poly(PackedVector2Array([P(10, 0.1, 3), P(120, 0.1, 3), P(120, 0.1, 19), P(10, 0.1, 19)]), Color("d9cdb7"))
			shadow(14, 80, 8, 21, 0.2)
			box(16, 78, 0, 4, 8.5, 20.5, Color("3a2e24"))
			box(16, 78, 4, FurnitureAnchors.SOFA_SEAT_TOP, 8, 18, sofa_c, sofa_c.lightened(0.12))
			box(16, 78, 4, FurnitureAnchors.SOFA_BACK_TOP, 17, 21, sofa_c.darkened(0.08))
			box(13, 18, 4, 22, 8, 21, sofa_c.darkened(0.04))
			box(76, 81, 4, 22, 8, 21, sofa_c.darkened(0.04))
			box(22, 32, FurnitureAnchors.SOFA_SEAT_TOP, FurnitureAnchors.SOFA_SEAT_TOP + 8, 15, 17, Color("7e8f6e"))
			draw_line(P(47, 5, 8), P(47, FurnitureAnchors.SOFA_SEAT_TOP, 8), Color(0, 0, 0, 0.12), 0.6)])
		items.append([3.0, 0, func() -> void:
			shadow(88, 114, 3, 8, 0.14)
			box(89, 91, 0, 8, 4, 7, Color("6b4a33"))
			box(111, 113, 0, 8, 4, 7, Color("6b4a33"))
			box(88, 114, 8, 11, 3, 8, Color("8a6447"), Color("a07a58"))
			box(94, 100, 11, 13, 4.5, 6.5, Color("e9e0cf"))])
		# Kitchen: base run with worktop and hob, fridge.
		var k0 := living_end + 4
		var kw := kitchen_end - living_end - 8
		items.append([15.0, 0, func() -> void:
			shadow(k0, k0 + kw - 22, 15, ZB, 0.15)
			box(k0, k0 + kw - 22, 0, 24, 15, ZB - 0.5, Color("e8e3da"), Color("3b3f45"))
			for k in 3:
				var kx := k0 + (kw - 22) * (k + 1) / 3.0
				draw_line(P(kx, 1, 15), P(kx, 23, 15), Color(0, 0, 0, 0.14), 0.6)
			box(k0 + 8, k0 + 22, 24, 24.6, 17, 21, Color("1e2226"))
			box(k0 + 30, k0 + 38, 24, 30, 17, 19, Color("b58d62"))
			var fx := kitchen_end - 24
			shadow(fx, fx + 18, 13, ZB, 0.15)
			box(fx, fx + 18, 0, 60, 13, ZB - 0.5, Color("dfe3e7"), Color("eef1f3"), Color("bfc6cd"))
			draw_line(P(fx, 38, 13), P(fx + 18, 38, 13), Color("b7bec6"), 0.8)
			box(fx + 2.5, fx + 3.5, 42, 52, 12.6, 13, Color("8a929b"))])
		# Bedroom: double bed across the depth (two sleepers, one behind the other), side table, wardrobe.
		var b0 := kitchen_end + 4
		var bx0 := b0 + 8
		var bx1 := bx0 + 66
		items.append([18.0, 0, func() -> void:
			shadow(bx0 - 4, bx1, 3, 19, 0.2)
			box(bx0 - 5, bx0, 0, 34, 3, 19, Color("7a5a40"))
			box(bx0, bx1, 0, 4, 3.5, 18.5, Color("6b4a33"))
			box(bx0, bx1, 4, FurnitureAnchors.BED_TOP, 3, 19, Color("f5f2ec"), Color("fbfaf7"))
			box(bx0 + 2, bx0 + 14, FurnitureAnchors.BED_TOP, FurnitureAnchors.BED_TOP + 4, 11, 18, Color("ffffff"))
			box(bx0 + 2, bx0 + 14, FurnitureAnchors.BED_TOP, FurnitureAnchors.BED_TOP + 4, 4, 10.5, Color("fafafa"))
			var nx := bx1 + 6
			box(nx, nx + 12, 0, 14, 12, 18, Color("8a6447"))
			box(nx + 5.5, nx + 6.5, 14, 21, 14.5, 15.5, Color("2d2d2d"))
			box(nx + 2, nx + 10, 21, 28, 13, 17, Color("f1e3c6"))
			var wdx := w - 30
			shadow(wdx, wdx + 24, 14, ZB, 0.15)
			box(wdx, wdx + 24, 0, 64, 14, ZB - 0.5, Color("cbb79c"), Color("d8c8b0"), Color("a8916f"))
			draw_line(P(wdx + 12, 2, 14), P(wdx + 12, 62, 14), Color("a8916f"), 0.8)])
		# The duvet over the bed's front half is drawn after the back sleeper and before the front one (see
		# _people): the covers are part of each sleeper, as in the game.
		# Made bed by day (the duvet is part of each sleeper at night, as in the game).
		if not night:
			items.append([11.0, 0, func() -> void:
				box(bx0 + 16, bx1 + 0.5, FurnitureAnchors.BED_TOP - 1.5, FurnitureAnchors.BED_TOP + 2.5, 2.6, 18.6, duvet, duvet.lightened(0.12))
				box(bx1 - 22, bx1 + 0.8, FurnitureAnchors.BED_TOP + 2.5, FurnitureAnchors.BED_TOP + 3.5, 2.5, 18.7, duvet.darkened(0.2))])

	func _manager(w: float, items: Array) -> void:
		var seed_value := _seed("manager_office")
		_shell(w, Color("ece5d8"), Color("dcd2c2"), Color("7a5a40"), 4.0)
		# Walnut panelling, the window, the approved RBSB-TOWER plaque.
		wall_rect(0, w, 2.5, 28, Color("6f533c"))
		for px in range(10, int(w) - 10, 22):
			wall_rect(px, px + 18, 6, 24, Color(0, 0, 0, 0.07))
		window(48, 118, 32, 64, seed_value)
		var dx := w - 58.0
		var pq := Rect2(P(dx - 30, 60, ZB), P(dx + 30, 48, ZB) - P(dx - 30, 60, ZB))
		Paint.box(self, pq, Color("2a2622"), 1, Color("d4af37"), 1)
		var sign_h := 5.0
		Paint.block_text(self, Vector2(pq.position.x + (pq.size.x - Paint.block_text_width("RBSB-TOWER", sign_h)) * 0.5, pq.position.y + (pq.size.y - sign_h) * 0.5),
				"RBSB-TOWER", sign_h, Color("e8c766"))
		# Bookcase, meeting table with two armchairs, plant.
		items.append([ZB - 3.0, 0, func() -> void:
			shadow(8, 38, 16, ZB, 0.16)
			box(8, 38, 0, 66, 16, ZB - 0.5, Color("5d4634"), Color("6e5440"), Color("3e2e22"))
			var rng := Paint.rng_for(seed_value + 2)
			for k in 3:
				var sy := 30.0 + k * 12.0
				front(10, 36, sy, sy + 1.2, 16, Color("3e2e22"))
				var bx := 11.0
				while bx < 34:
					var bw := 2.0 + float(rng.randi() % 2)
					front(bx, bx + bw, sy + 1.2, sy + 8 + float(rng.randi() % 2), 16, RoomArt.ACCENTS[rng.randi() % RoomArt.ACCENTS.size()].darkened(0.3))
					bx += bw + 0.7
			front(10, 36, 2, 27, 16, Color("6e5440"))
			draw_line(P(23, 3, 16), P(23, 26, 16), Color("3e2e22"), 0.7)
			plant(w - 14, ZB - 5, 30, seed_value + 7, Color("c9b79c"))])
		items.append([13.0, 0, func() -> void:
			var mx := 72.0
			_poly(PackedVector2Array([P(36, 0.1, 6), P(106, 0.1, 6), P(106, 0.1, 20), P(36, 0.1, 20)]), Color("9b6b4f"))
			shadow(mx - 18, mx + 18, 10, 16)
			box(mx - 1.2, mx + 1.2, 0, 16, 12.5, 13.5, Color("4b3a2c"))
			box(mx - 18, mx + 18, 16, 19, 10, 16, Color("7a5a40"), Color("8c6a4c"))
			box(mx - 4, mx + 3, 19, 19.6, 12, 14, Color("f4f1ea"))
			_armchair(mx - 27, 13.0, 1.0)
			_armchair(mx + 27, 13.0, -1.0)])
		# Executive desk: founder behind it (his legs hidden by its front panel, which carries his name plate).
		var seat: Array = RoomArt.manager_seat(Vector2(w, H))
		var cx: float = seat[0]
		var cf: float = seat[1]
		var top := FurnitureAnchors.MANAGER_DESK_TOP
		items.append([9.5, 0, func() -> void:
			shadow(dx - 26, dx + 26, 4, 14, 0.2)
			box(dx - 26, dx + 26, top - 3, top, 4, 14, Color("7a5a40"), Color("8c6a4c"))
			var props := desk_props(cx, cf)
			monitor(float(props["monitor_x"]), 11.0, cf, top, true, 1)
			keyboard(float(props["keyboard_x"]), 8.8, top)
			box(dx - 22, dx - 21, top, top + 10, 9, 10, Color("2b2b2b"))
			box(dx - 24, dx - 18, top + 10, top + 13, 8, 11, Color("d9b64a"))
			# His chair (high back behind him, to his right).
			box(cx - 6, cx + 6, FurnitureAnchors.MANAGER_CHAIR_TOP - 3, FurnitureAnchors.MANAGER_CHAIR_TOP, 7, 11, Color("2a2420"))
			var cb := cx - cf * 6.75
			box(cb - 1.25, cb + 1.25, FurnitureAnchors.MANAGER_CHAIR_TOP, 32, 7.5, 10.5, Color("2a2420"))
			box(cx - 0.6, cx + 0.6, 2, FurnitureAnchors.MANAGER_CHAIR_TOP - 3, 8.5, 9.5, Color("6b737c"))
			box(cx - 6, cx + 6, 0, 1.2, 7, 11, Color("50565e"))])
		items.append([4.0, 0, func() -> void:
			front(dx - 26, dx + 26, top - 3, top, 4, Color("6f533c"))
			box(dx - 24, dx + 24, 1.5, top - 3, 4.5, 13, Color("6f533c"), Color(0, 0, 0, 0), Color("5a4331"))
			front(dx - 24, dx + 24, 0, 1.5, 4.5, Color("3e2e22"))
			for k in 3:
				front(dx - 22 + k * 15.5, dx - 9 + k * 15.5, 4, top - 6, 4.4, Color(0, 0, 0, 0.06))
			var plate := Rect2(P(dx - 12, 13, 4.3), P(dx + 12, 8, 4.3) - P(dx - 12, 13, 4.3))
			Paint.box(self, plate, Color("1f2329"), 0, Color("c9a447"), 1)
			var nh := 3.2
			Paint.block_text(self, Vector2(plate.get_center().x - Paint.block_text_width("SHANO", nh) * 0.5, plate.position.y + (plate.size.y - nh) * 0.5),
					"SHANO", nh, Color("e2c160"))])

	func _armchair(x: float, z: float, facing: float) -> void:
		var c := Color("8a7f72")
		shadow(x - 7, x + 7, z - 4, z + 4, 0.14)
		box(x - 6, x + 6, 0, 3, z - 3.5, z + 3.5, Color("3a2e24"))
		box(x - 6, x + 6, 3, FurnitureAnchors.SIDE_CHAIR_TOP, z - 4, z + 4, c, c.lightened(0.1))
		var bx := x - facing * 6.0
		box(bx - 2, bx + 2, 3, FurnitureAnchors.SIDE_CHAIR_TOP + 14, z - 4, z + 4, c.darkened(0.1))

	# --- lighting ---------------------------------------------------------------------------------

	func _lights(type_id: String, w: float) -> void:
		var warm := Color("ffd9a0")
		var spacing := {"office": 54.0, "cafe": 46.0, "apartment": 70.0, "manager_office": 64.0}.get(type_id, 60.0) as float
		var n := maxi(1, int(w / spacing))
		for i in n:
			var x := w * (i + 0.5) / n
			if type_id == "cafe" and x > w * 0.5:
				pendant(x, 16, 22, Color("22262b"))
			elif type_id == "cafe":
				pendant(x, 8, 20, Color("22262b"))
			else:
				var a := P(x - 8, WALL_H + RISE * ZB - 0.5, 10)
				draw_rect(Rect2(a, Vector2(16, 1.2)), Color("f4f1ea") if night else Color("d9d6cf"))
		if night:
			for i in n:
				var x := w * (i + 0.5) / n
				var y := CEIL + (22.0 if type_id == "cafe" else 1.5)
				Paint.glow(self, Vector2(x, y), Vector2(10, 4), Color(warm, 0.45), 12)
				Paint.light_cone(self, Vector2(x, y), 10, 52, FY - y - 4, Color(warm, 0.10))
			draw_rect(Rect2(0, CEIL, w, FY - CEIL), Color(1.0, 0.78, 0.45, 0.05))
		else:
			# Daylight from the back windows: a soft wash on the floor band.
			_poly(PackedVector2Array([P(0, 0.1, 6), P(w, 0.1, 6), P(w, 0.1, ZB - 2), P(0, 0.1, ZB - 2)]), Color(1, 1, 1, 0.05))

	# --- people ---------------------------------------------------------------------------------

	## MINIMUM POSE ADDITION FOR REVIEW (preview only, not in the game): a Classic figure seen from behind,
	## seated on a stool and facing the counter in front of them, forearms on its top `rest` px high.
	func _back_sitter(foot: Vector2, look: PeopleArt.Look, seat_h: float, rest: float, shade: float) -> void:
		var h := look.height
		var top := look.top.darkened(1.0 - shade)
		var bottom := look.bottom.darkened(1.0 - shade)
		var skin := look.skin.darkened(1.0 - shade)
		var hair := look.hair.darkened(1.0 - shade)
		var hip := foot.y - seat_h
		var shoulder := hip - h * 0.33
		var head_c := Vector2(foot.x, hip - h * 0.425)
		var r := h * 0.092
		for sx: float in [-2.3, 2.3]:
			draw_line(Vector2(foot.x + sx, hip + 1.0), Vector2(foot.x + sx * 1.1, foot.y - 6.0), bottom.darkened(0.12), 3.2)
			draw_rect(Rect2(foot.x + sx * 1.1 - 1.6, foot.y - 7.0, 3.2, 2.0), look.shoes.darkened(1.0 - shade))
		draw_rect(Rect2(foot.x - 4.8, hip - 2.0, 9.6, 3.5), bottom)
		for side: float in [-1.0, 1.0]:
			var sh := Vector2(foot.x + side * 4.3, shoulder + 1.5)
			var el := Vector2(foot.x + side * 5.6, foot.y - rest - 0.5)
			draw_line(sh, el, top.darkened(0.15), 2.9)
			draw_circle(el, 1.4, top.darkened(0.15))
		Paint.colored_polygon(self, PackedVector2Array([Vector2(foot.x - 4.8, shoulder + 1.0), Vector2(foot.x - 3.8, shoulder - 0.5),
				Vector2(foot.x + 3.8, shoulder - 0.5), Vector2(foot.x + 4.8, shoulder + 1.0), Vector2(foot.x + 4.2, hip - 0.5),
				Vector2(foot.x - 4.2, hip - 0.5)]), top)
		draw_rect(Rect2(foot.x - 3.8, shoulder - 0.5, 7.6, 1.2), Color(1, 1, 1, 0.10 * shade))
		draw_line(Vector2(foot.x, shoulder + 2.0), Vector2(foot.x, hip - 1.0), top.darkened(0.12), 0.6)
		draw_rect(Rect2(foot.x - 1.3, shoulder - 2.6, 2.6, 3.0), skin.darkened(0.08))
		draw_circle(head_c, r, skin)
		draw_circle(head_c + Vector2(-r, 0.4), 1.0, skin.darkened(0.06))
		draw_circle(head_c + Vector2(r, 0.4), 1.0, skin.darkened(0.06))
		# From behind, the back of the head is hair for every style, down to the nape (a very short cut is a
		# close crop: the same shape, a little lighter so the scalp shows through).
		var pts := PackedVector2Array()
		for k in 15:
			var a := PI * (0.80 + 1.40 * k / 14.0)
			pts.append(head_c + Vector2(cos(a), sin(a)) * (r + (0.5 if look.hair_style != 2 else 0.1)))
		pts.append(head_c + Vector2(r * 0.55, r * 0.85))
		pts.append(head_c + Vector2(-r * 0.55, r * 0.85))
		Paint.colored_polygon(self, pts, hair if look.hair_style != 2 else hair.lerp(skin, 0.3))
		draw_line(head_c + Vector2(-r * 0.45, r * 0.8), head_c + Vector2(r * 0.45, r * 0.8), hair.darkened(0.2), 0.6)

	## Representative occupants, at their game x positions and places; z is the proposed depth row.
	func _people(type_id: String, w: float, flat: bool) -> Array:
		var s := Vector2(w, H)
		var out: Array = []
		match type_id:
			"office":
				var span := RoomArt._office_open_span(s, _seed("office"))
				var desks := RoomArt.office_desks(span.x, span.y)
				var busy := [0, 1, 2, 3, 4, 5] if not night else [0, 4]
				for i: int in busy:
					var sp := RoomArt.spot_place("office", s, _seed("office"), i)
					var back := float(desks[i][1]) > 0.0
					out.append({"x": (sp[0] as Vector2).x, "y_flat": (sp[0] as Vector2).y, "z": BACK_Z if back else FRONT_Z, "facing": float(sp[1]),
							"pose": "sit", "seat": float(sp[2]), "typing": 0.7 * i, "rest": FurnitureAnchors.OFFICE_DESK_TOP, "id": 40 + i, "kind": Person.Kind.WORKER,
							"shade": float(sp[3]) if flat else (0.94 if back else 1.0)})
				if not night:
					out.append({"x": span.x + 20.0, "z": WALK_Z, "facing": 1.0, "pose": "walk", "id": 61, "kind": Person.Kind.WORKER, "phase": 1.2})
			"cafe":
				var seats := RoomArt.cafe_seats(s)
				var tables := maxi(1, int((w * 0.5) / 44.0))
				var sat := [0, 1, 3, 4, 6] if not night else [1, 2, 5]
				for i: int in sat:
					var c: Array = seats[i]
					var stool := i >= 2 * tables
					var person := {"x": float(c[0]), "z": 10.0 if stool else FRONT_Z, "facing": float(c[1]), "pose": "sit", "seat": float(c[2]),
							"id": 70 + i, "kind": Person.Kind.VISITOR}
					if stool and not flat:
						person["pose"] = "sit_back" # faces the counter (into the room)
						person["rest"] = 26.5
					elif not stool:
						person["typing"] = 0.0 # hands resting on the table
						person["rest"] = FurnitureAnchors.CAFE_TABLE_TOP
					out.append(person)
				if not night:
					for k in 2:
						var sp := RoomArt.spot_place("cafe", s, _seed("cafe"), seats.size() + k)
						out.append({"x": (sp[0] as Vector2).x + 20.0 * k, "y_flat": (sp[0] as Vector2).y, "z": WALK_Z + 1.0, "facing": -1.0, "pose": "stand",
								"id": 90 + k, "kind": Person.Kind.VISITOR})
			"apartment":
				if not night:
					for k in 2:
						out.append({"x": 82.0 + (-48.0 if k == 0 else -22.0), "z": 12.0, "facing": 1.0, "pose": "sit", "seat": RoomArt.SOFA_SEAT_H,
								"id": 100 + k, "kind": Person.Kind.RESIDENT})
					out.append({"x": 204.0 - 12.0, "z": 11.0, "facing": -1.0, "pose": "stand", "id": 102, "kind": Person.Kind.RESIDENT})
				else:
					var bed_top := FurnitureAnchors.BED_TOP
					out.append({"x": 315.0 - 35.0, "z": 14.5, "duvet": Vector2(11.0, 18.6), "pose": "lie", "surface": bed_top, "above": FurnitureAnchors.LIE_HEAD_ABOVE + (0.0 if not flat else 2.0),
							"length": 50.0, "cover": Color("8fa58a"), "id": 101, "kind": Person.Kind.RESIDENT, "shade": 0.92 if not flat else 0.85})
					out.append({"x": 315.0 - 38.0, "z": 7.25, "duvet": Vector2(2.6, 11.0), "pose": "lie", "surface": bed_top, "above": FurnitureAnchors.LIE_HEAD_ABOVE,
							"length": 52.0, "cover": Color("8fa58a"), "id": 100, "kind": Person.Kind.RESIDENT})
					out.append({"x": 82.0 - 60.0, "z": 12.0, "pose": "lie", "surface": FurnitureAnchors.SOFA_SEAT_TOP, "above": FurnitureAnchors.LIE_HEAD_ABOVE,
							"length": 52.0, "cover": Color("c8b98f"), "id": 102, "kind": Person.Kind.RESIDENT})
			"manager_office":
				var seat: Array = RoomArt.manager_seat(s)
				out.append({"x": float(seat[0]), "z": 9.0, "facing": float(seat[1]), "pose": "sit", "seat": RoomArt.OFFICE_SEAT_H, "typing": 0.4,
						"rest": FurnitureAnchors.MANAGER_DESK_TOP, "id": 1, "kind": Person.Kind.FOUNDER})
			"office_pairs":
				var k := 0
				for c: Array in mirrored_places(w):
					out.append({"x": float(c[0]), "z": float(c[2]), "facing": float(c[1]), "pose": "sit", "seat": RoomArt.OFFICE_SEAT_H,
							"typing": 0.9 * k, "rest": FurnitureAnchors.OFFICE_DESK_TOP, "id": 120 + k, "kind": Person.Kind.WORKER})
					k += 1
		if flat:
			for p: Dictionary in out:
				p["z"] = 0.0
		return out

	func _person(p: Dictionary, flat: bool) -> void:
		var z: float = p["z"]
		var x: float = p["x"]
		var look := PeopleArt.look_for(int(p["id"]), p["kind"])
		var shade: float = p.get("shade", 1.0)
		var pose: String = p["pose"]
		var foot := P(x, 0, z) if not flat else Vector2(x, float(p.get("y_flat", FY)))
		if pose == "lie":
			var above: float = float(p["surface"]) + float(p["above"])
			var head := Vector2(foot.x, foot.y - above)
			PeopleArt.draw_lying(self, head, float(p["length"]), look, shade, true, p["cover"])
			if p.has("duvet") and not flat:
				# The shared duvet over this sleeper's half of the bed, up to the shoulders.
				var lane: Vector2 = p["duvet"]
				var r := look.height * 0.092
				var cov: Color = (p["cover"] as Color).darkened(1.0 - shade)
				var x0 := x + r * 1.6
				var x1 := BAY * 8.0 + 12.0 + 66.5
				var bt := FurnitureAnchors.BED_TOP
				box(x0, x1, bt - 1.5, bt + 3.0, lane.x, lane.y, cov, cov.lightened(0.12))
				box(x0 + 6, x1 - 6, bt + 3.0, bt + 4.2, lane.x + 1.0, lane.y - 1.0, cov.lightened(0.05), cov.lightened(0.16))
			return
		if pose == "sit_back":
			_back_sitter(foot, look, float(p["seat"]), float(p["rest"]), shade)
			return
		if pose == "sit":
			var lift := 0.0
			if p.has("rest") and p.has("typing") and not flat:
				lift = typing_hand_lift(look, float(p["seat"]), float(p["rest"]))
			PeopleArt.draw_person(self, foot, float(p["facing"]), look, 0.0, false, true, shade, 1.0, float(p["seat"]), float(p.get("typing", -1.0)), lift)
			return
		var walking := pose == "walk"
		var sp_set := founder_sprites if p["kind"] == Person.Kind.FOUNDER else sprites
		if sp_set != null:
			var frame := sp_set.frame_for(foot.x, float(p["facing"]), look.height, walking, float(p.get("phase", 0.0)) / TAU)
			var q := sp_set.quad(foot, float(p["facing"]), look.height, frame, zoom)
			var dest := q.dest
			if q.flip:
				dest = Rect2(dest.position + Vector2(dest.size.x, 0), Vector2(-dest.size.x, dest.size.y))
			draw_texture_rect_region(sp_set.textures[q.tier], dest, q.src, Color(shade, shade, shade))
			return
		PeopleArt.draw_person(self, foot, float(p["facing"]), look, float(p.get("phase", 0.0)), walking, true, shade)


var _out := "user://stage3-preview"
var _sprites: SpritePeople = null


func _init() -> void:
	var use_sprites := false
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.get_slice("=", 1)
		elif a == "--sprites":
			use_sprites = true
	if use_sprites and DirAccess.dir_exists_absolute(SpritePeople.DEFAULT_DIR):
		_sprites = SpritePeople.load_from(SpritePeople.DEFAULT_DIR)
	DirAccess.make_dir_recursive_absolute(_out)
	_run.call_deferred()


func _run() -> void:
	var tag := "PRIVATE" if _sprites != null else "preview"
	var people_note := "standing/walking: private MakeHuman set; seated/lying: Classic (as in the game today)" if _sprites != null \
			else "Classic figures"
	var head := "Stage 3 LOOK PREVIEW: not in the game, for review before rollout. %s\nPeople: %s." % [CREDIT, people_note]
	# 1. The two-floor sample at 200 % and 100 %, day and night.
	var rows: Array = [["comp", false, 2.0, "200 %  Day"], ["comp", true, 2.0, "200 %  Night (lights on)"]]
	await _sheet("S3-overview-200.%s.png" % tag, head, rows, 1)
	await _sheet("S3-overview-100.%s.png" % tag, head, [["comp", false, 1.0, "100 %  Day"], ["comp", true, 1.0, "100 %  Night"]], 2)
	# 2. Each room at 300 %: today's art, the proposal by day, the proposal at night.
	for t: String in ["office", "apartment", "cafe", "manager_office"]:
		await _sheet("S3-room-%s-300.%s.png" % [t, tag], head, [
			["room:" + t, false, 3.0, "TODAY (as in the game, 300 %)", true],
			["room:" + t, false, 3.0, "PROPOSED depth look, day (300 %)"],
			["room:" + t, true, 3.0, "PROPOSED depth look, night (300 %)"]], 1)
	# 3. Projection choice: tops only (A) or tops and side faces (B, proposed), office at 300 %.
	await _sheet("S3-projection-AB.%s.png" % tag, head, [
		["room:office", false, 3.0, "A  Depth with tops only (no side faces)", false, 0.0],
		["room:office", false, 3.0, "B  Depth with tops and side faces (proposed)", false, 0.3]], 1)
	# 3b. Mirrored places (compact office benches seat pairs facing each other): desk things follow each facing.
	await _sheet("S3-mirrored-desks-300.%s.png" % tag, head, [
		["room:office_pairs", false, 3.0, "Mirrored places (compact office benches: pairs face each other), day (300 %)"],
		["room:office_pairs", true, 3.0, "Mirrored places, night (300 %)"]], 1)
	# 4. Screen-size frames: 1280 x 720 at 200 % and 2560 x 1600 at 300 %, day and night.
	for night: bool in [false, true]:
		await _frame("S3-1280x720-%s.%s.png" % ["night" if night else "day", tag], Vector2i(1280, 720), 2.0, night)
		await _frame("S3-2560x1600-%s.%s.png" % ["night" if night else "day", tag], Vector2i(2560, 1600), 3.0, night)
	print("STAGE3 PREVIEW DONE: %s" % _out)
	quit(0)


func _panel(spec: Array) -> DepthPanel:
	var p := DepthPanel.new()
	p.what = spec[0]
	p.night = spec[1]
	p.zoom = spec[2]
	p.before = spec.size() > 4 and bool(spec[4])
	if spec.size() > 5:
		p.shear = float(spec[5])
	p.sprites = _sprites
	p.scale = Vector2(p.zoom, p.zoom)
	return p


static func _panel_size(spec: Array) -> Vector2:
	var z: float = spec[2]
	if String(spec[0]) == "comp":
		return Vector2(COMP_W + 40.0, 3.0 * H + 60.0 + 30.0) * z
	return Vector2(DepthPanel._width(String(spec[0]).get_slice(":", 1)), H) * z


## A sheet of labelled panels, `cols` per row.
func _sheet(name: String, head: String, specs: Array, cols: int) -> void:
	var gap := 20.0
	var label_h := 26.0
	var sizes: Array[Vector2] = []
	var col_w := 0.0
	var row_h := 0.0
	for sp: Array in specs:
		var s := _panel_size(sp)
		sizes.append(s)
		col_w = maxf(col_w, s.x)
		row_h = maxf(row_h, s.y)
	var nrows := int(ceil(specs.size() / float(cols)))
	var vp := SubViewport.new()
	vp.size = Vector2i(int(cols * col_w + (cols + 1) * gap), int(50 + nrows * (row_h + label_h + gap) + gap))
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var bg := ColorRect.new()
	bg.color = Color("161a20")
	bg.size = Vector2(vp.size)
	vp.add_child(bg)
	_label(vp, head, Vector2(gap, 6), 12, float(vp.size.x) - 2.0 * gap)
	for i in specs.size():
		var sp: Array = specs[i]
		var origin := Vector2(gap + (i % cols) * (col_w + gap), 50 + (i / cols) * (row_h + label_h + gap))
		_label(vp, String(sp[3]), origin, 15)
		var clip := Control.new()
		clip.position = origin + Vector2(0, label_h)
		clip.size = sizes[i]
		clip.clip_contents = true
		vp.add_child(clip)
		var p := _panel(sp)
		if String(sp[0]) == "comp":
			p.position = Vector2(20.0, 30.0) * p.zoom
		clip.add_child(p)
	await _save(vp, name)


## A screen-size frame of the two-floor sample, centred, with a small caption.
func _frame(name: String, size: Vector2i, zoom: float, night: bool) -> void:
	var vp := SubViewport.new()
	vp.size = size
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var p := _panel(["comp", night, zoom, ""])
	var content := Vector2(COMP_W, 3.0 * H + 60.0) * zoom
	p.position = (Vector2(size) - content) * 0.5 + Vector2(0, -20.0 * zoom)
	# Fill the sky around the sample.
	var bg := ColorRect.new()
	bg.color = Color("1a2742") if night else Color("7fb2dc")
	bg.size = Vector2(size)
	vp.add_child(bg)
	vp.add_child(p)
	_label(vp, "Stage 3 LOOK PREVIEW %d x %d at %d %% (not in the game). %s" % [size.x, size.y, int(zoom * 100), CREDIT], Vector2(12, size.y - 28), 14)
	await _save(vp, name)


func _label(parent: Node, text: String, pos: Vector2, size: int, width: float = 0.0) -> void:
	var l := Label.new()
	l.text = text
	l.position = pos
	if width > 0.0:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size = Vector2(width, 0)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color("e8e8e8"))
	parent.add_child(l)


func _save(vp: SubViewport, name: String) -> void:
	for _f in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	var path := _out.path_join(name)
	img.save_png(path)
	print("wrote %s (%dx%d)" % [path, img.get_width(), img.get_height()])
	vp.queue_free()
