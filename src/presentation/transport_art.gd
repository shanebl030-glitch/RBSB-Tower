## Procedural, original artwork for transport structures: stairwells and lift shafts.
## Drawn in structure-local coordinates: origin = top-left of the highest storey, size =
## width x (height * WorldGrid.FLOOR_H). Storey k (0 = top) spans y = k*H .. (k+1)*H.
##
## S2 status: the lift car is drawn parked at the lowest floor with its doors open, and the
## landing indicators are unlit. Moving cars, doors and indicators driven by the simulation
## arrive in S4; until then the car position is a fixed placeholder, not simulated.
class_name TransportArt
extends RefCounted

const H := WorldGrid.FLOOR_H
const SLAB := WorldGrid.SLAB
const CEIL := 6.0

const CONCRETE_TOP := Color("6d7178")
const CONCRETE_BOTTOM := Color("53575e")
const STEEL := Color("a9b1ba")
const STEEL_DARK := Color("6e767f")
const FRAME := Color("1d232b")
const SLAB_COLOR := Color("4a4f57")
const SLAB_EDGE := Color("6b717a")
const SIGN_GREEN := Color("49c27a")


# --- lift shaft -------------------------------------------------------------------------------

static func draw_lift(ci: Object, s: Vector2, rng: RandomNumberGenerator) -> void:
	var storeys := maxi(roundi(s.y / H), 1)
	# Shaft interior: board-marked concrete, darker towards the bottom of each storey.
	for k in storeys:
		var y0 := k * H
		Paint.vgrad(ci, Rect2(0, y0, s.x, H), CONCRETE_TOP, CONCRETE_BOTTOM)
		var by := y0 + 12.0
		while by < y0 + H - SLAB:
			ci.draw_line(Vector2(3, by), Vector2(s.x - 3, by), Color(0, 0, 0, 0.07), 1.0)
			by += 12.0
	# Guide rails (car rails either side, counterweight rail at the back right).
	var rail_l := 10.0
	var rail_r := s.x - 10.0
	for x: float in [rail_l, rail_r]:
		ci.draw_rect(Rect2(x - 1.5, 0, 3, s.y), STEEL_DARK)
		ci.draw_line(Vector2(x - 0.5, 0), Vector2(x - 0.5, s.y), Color(1, 1, 1, 0.18), 1.0)
	ci.draw_rect(Rect2(s.x - 22, 0, 2, s.y), Color(0.25, 0.27, 0.3, 0.8))
	# Rail brackets every half storey.
	var yb := 20.0
	while yb < s.y:
		for x: float in [rail_l, rail_r]:
			ci.draw_rect(Rect2(x - 4, yb, 8, 2), Color("3e434a"))
		yb += H * 0.5
	# Machine at the head of the shaft: sheave and motor block in the top storey's ceiling.
	var sheave := Vector2(s.x * 0.5, CEIL + 8)
	Paint.box(ci, Rect2(sheave.x - 24, CEIL, 48, 6), Color("2f343b"), 1)
	ci.draw_circle(sheave, 7.0, Color("3a4048"), true, -1.0, true)
	ci.draw_circle(sheave, 4.5, Color("8a939d"), true, -1.0, true)
	ci.draw_circle(sheave, 1.6, Color("2a2f35"), true, -1.0, true)
	Paint.box(ci, Rect2(sheave.x + 10, CEIL + 2, 12, 9), Color("44627d"), 1)
	# Car parked at the lowest floor (placeholder position until S4).
	var car_k := storeys - 1
	var car := _car_rect(s, car_k)
	# Hoist ropes from the sheave down to the car crosshead, and the counterweight.
	for dx: float in [-3.0, 0.0, 3.0]:
		ci.draw_line(Vector2(sheave.x + dx, sheave.y + 5), Vector2(car.get_center().x + dx, car.position.y - 6),
				Color(0.12, 0.13, 0.15, 0.85), 1.0)
	var cw_y := clampf(s.y - car.position.y, CEIL + 20, s.y - 30)
	ci.draw_line(Vector2(s.x - 17, sheave.y), Vector2(s.x - 17, cw_y), Color(0.12, 0.13, 0.15, 0.8), 1.0)
	Paint.box(ci, Rect2(s.x - 21, cw_y, 8, 22), Color("33373d"), 1, Color("1d2126"), 1)
	# Landings: slab, door frame, closed doors except where the car stands, and fittings.
	for k in storeys:
		_landing(ci, s, k, k == car_k, rng)
	_car(ci, car)
	# Shaft walls left and right.
	ci.draw_rect(Rect2(0, 0, 3, s.y), FRAME)
	ci.draw_rect(Rect2(s.x - 3, 0, 3, s.y), FRAME)


## Car body inside storey k: centred, standing on the storey's floor.
static func _car_rect(s: Vector2, k: int) -> Rect2:
	var floor_y := (k + 1) * H - SLAB
	var w := minf(s.x - 30.0, 62.0)
	return Rect2(s.x * 0.5 - w * 0.5, floor_y - 66.0, w, 66.0)


static func _landing(ci: Object, s: Vector2, k: int, car_here: bool, rng: RandomNumberGenerator) -> void:
	var y0 := k * H
	var floor_y := y0 + H - SLAB
	# Floor slab and lit edge (the landing in front of the doors).
	Paint.vgrad(ci, Rect2(0, floor_y, s.x, SLAB), SLAB_COLOR, SLAB_COLOR.darkened(0.35))
	ci.draw_line(Vector2(0, floor_y + 0.5), Vector2(s.x, floor_y + 0.5), SLAB_EDGE, 1.0)
	# Ceiling band.
	Paint.vgrad(ci, Rect2(0, y0, s.x, CEIL), Color("2d3138"), Color("383d45"))
	if car_here:
		return # the car's own doors stand in the opening (drawn with the car)
	# Door portal: stainless frame, two closed brushed-steel leaves.
	var door := Rect2(s.x * 0.5 - 22, floor_y - 62, 44, 62)
	Paint.box(ci, Rect2(door.position.x - 4, door.position.y - 5, door.size.x + 8, door.size.y + 5), Color("8e979f"), 1)
	Paint.hgrad(ci, Rect2(door.position.x, door.position.y, door.size.x * 0.5, door.size.y), Color("c3cad1"), Color("98a1aa"))
	Paint.hgrad(ci, Rect2(door.get_center().x, door.position.y, door.size.x * 0.5, door.size.y), Color("98a1aa"), Color("c3cad1"))
	ci.draw_line(Vector2(door.get_center().x, door.position.y), Vector2(door.get_center().x, door.end.y), Color("4b525a"), 1.0)
	# Brushed-metal streaks.
	for i in 5:
		var x := door.position.x + 3 + rng.randf() * (door.size.x - 6)
		ci.draw_line(Vector2(x, door.position.y + 4), Vector2(x, door.end.y - 4), Color(1, 1, 1, 0.07), 1.0)
	# Floor indicator above the doors (unlit until the simulation drives it in S4).
	Paint.box(ci, Rect2(door.get_center().x - 9, door.position.y - 13, 18, 7), Color("15181c"), 1)
	ci.draw_rect(Rect2(door.get_center().x - 6, door.position.y - 11, 12, 3), Color(0.9, 0.35, 0.2, 0.25))
	# Call buttons beside the doors.
	var panel := Rect2(door.end.x + 6, floor_y - 40, 6, 14)
	Paint.box(ci, panel, Color("8e979f"), 1)
	ci.draw_circle(panel.position + Vector2(3, 4), 1.6, Color("e9edf1"), true, -1.0, true)
	ci.draw_circle(panel.position + Vector2(3, 10), 1.6, Color("e9edf1"), true, -1.0, true)


static func _car(ci: Object, car: Rect2) -> void:
	# Crosshead and safety gear above the car.
	ci.draw_rect(Rect2(car.position.x - 3, car.position.y - 6, car.size.x + 6, 4), Color("30353c"))
	ci.draw_rect(Rect2(car.get_center().x - 5, car.position.y - 9, 10, 3), Color("30353c"))
	# Lit interior: warm panels, mirror, handrail, ceiling light.
	Paint.vgrad(ci, car, Color("f3e6cc"), Color("d7c3a0"))
	var mirror := Rect2(car.position.x + 8, car.position.y + 10, car.size.x - 16, 30)
	Paint.vgrad(ci, mirror, Color("b9cbd6"), Color("8ea4b1"))
	ci.draw_line(mirror.position + Vector2(4, 26), mirror.position + Vector2(18, 4), Color(1, 1, 1, 0.25), 2.0)
	ci.draw_rect(Rect2(car.position.x + 4, car.position.y + 44, car.size.x - 8, 2), Color("b48a4e"))
	ci.draw_rect(Rect2(car.position.x, car.end.y - 3, car.size.x, 3), Color("6d5a44"))
	ci.draw_rect(Rect2(car.position.x + 6, car.position.y + 1, car.size.x - 12, 2), Color("fff6dd"))
	Paint.light_cone(ci, Vector2(car.get_center().x, car.position.y + 3), car.size.x - 16, car.size.x, car.size.y - 6,
			Color(1.0, 0.95, 0.8, 0.12))
	# Open car doors folded to each side and the car frame.
	ci.draw_rect(Rect2(car.position.x, car.position.y, 5, car.size.y), Color("a7b0b8"))
	ci.draw_rect(Rect2(car.end.x - 5, car.position.y, 5, car.size.y), Color("a7b0b8"))
	ci.draw_rect(Rect2(car.position.x - 2, car.position.y - 2, car.size.x + 4, 2), FRAME)
	ci.draw_rect(Rect2(car.position.x - 2, car.position.y, 2, car.size.y), FRAME)
	ci.draw_rect(Rect2(car.end.x, car.position.y, 2, car.size.y), FRAME)
	# Spill of light onto the landing floor in front of the open car.
	Paint.glow(ci, Vector2(car.get_center().x, car.end.y + 1), Vector2(car.size.x * 0.6, 3), Color(1.0, 0.9, 0.7, 0.25), 16)


# --- stairs -----------------------------------------------------------------------------------

## A stair flight joining the lower storey (bottom) to the upper one (top), drawn as a stair
## core: back wall, a straight flight rising left to right, upper landing, handrail and signs.
static func draw_stairs(ci: Object, s: Vector2, rng: RandomNumberGenerator) -> void:
	var storeys := maxi(roundi(s.y / H), 1)
	# Painted block-work back wall with a dado band.
	Paint.vgrad(ci, Rect2(0, 0, s.x, s.y), Color("d9dcd6"), Color("b9bdb6"))
	var by := 9.0
	var row := 0
	while by < s.y:
		ci.draw_line(Vector2(2, by), Vector2(s.x - 2, by), Color(0, 0, 0, 0.07), 1.0)
		var off := 0.0 if row % 2 == 0 else 9.0
		var bx := off
		while bx < s.x:
			ci.draw_line(Vector2(bx, by - 9), Vector2(bx, by), Color(0, 0, 0, 0.05), 1.0)
			bx += 18.0
		by += 9.0
		row += 1
	for k in storeys:
		var floor_y := (k + 1) * H - SLAB
		ci.draw_rect(Rect2(0, floor_y - 30, s.x, 3), Color("4f7d6b"))
	# Upper landing slab (top storey floor) only on the right; the flight lands on it.
	var top_floor_y := H - SLAB
	var bottom_floor_y := storeys * H - SLAB
	var landing_w := 14.0
	Paint.vgrad(ci, Rect2(s.x - landing_w, top_floor_y, landing_w, SLAB), SLAB_COLOR, SLAB_COLOR.darkened(0.35))
	ci.draw_line(Vector2(s.x - landing_w, top_floor_y + 0.5), Vector2(s.x, top_floor_y + 0.5), SLAB_EDGE, 1.0)
	# Bottom floor slab across the full width.
	Paint.vgrad(ci, Rect2(0, bottom_floor_y, s.x, SLAB), SLAB_COLOR, SLAB_COLOR.darkened(0.35))
	ci.draw_line(Vector2(0, bottom_floor_y + 0.5), Vector2(s.x, bottom_floor_y + 0.5), SLAB_EDGE, 1.0)
	# The flight: risers from the bottom-left landing to the upper landing.
	var x0 := 8.0
	var x1 := s.x - landing_w
	var rise := bottom_floor_y - top_floor_y
	var steps := 12
	var tread := (x1 - x0) / steps
	var riser := rise / steps
	var under := PackedVector2Array()
	var stringer_col := Color("7b8088")
	for i in steps:
		var sx := x0 + i * tread
		var sy := bottom_floor_y - (i + 1) * riser
		# Each step: tread (lit top) and riser face.
		ci.draw_rect(Rect2(sx, sy, tread + 0.6, riser + 0.6), Color("9aa0a7"))
		ci.draw_rect(Rect2(sx, sy, tread + 0.6, 1.2), Color("c9ced3"))
		ci.draw_rect(Rect2(sx, sy + 1.2, 1.0, riser - 1.2), Color(0, 0, 0, 0.12))
		# Anti-slip nosing.
		ci.draw_rect(Rect2(sx + tread - 2.0, sy, 2.0, 1.2), Color("e2b33f"))
	# Stringer (the sloped beam under the flight) and soffit shadow.
	under.append(Vector2(x0, bottom_floor_y))
	under.append(Vector2(x1, top_floor_y))
	under.append(Vector2(x1, top_floor_y + 7))
	under.append(Vector2(x0 + 10, bottom_floor_y))
	Paint.colored_polygon(ci, under, stringer_col)
	var shadow := PackedVector2Array([Vector2(x0 + 10, bottom_floor_y), Vector2(x1, top_floor_y + 7),
			Vector2(x1, top_floor_y + 24), Vector2(x0 + 30, bottom_floor_y)])
	Paint.colored_polygon(ci, shadow, Color(0, 0, 0, 0.10))
	# Balustrade: posts and a sloped handrail following the flight.
	var hr := 24.0
	var p0 := Vector2(x0, bottom_floor_y - hr)
	var p1 := Vector2(x1, top_floor_y - hr)
	ci.draw_line(p0, p1, Color("6c4b2e"), 2.5, true)
	ci.draw_line(p0 + Vector2(0, -1), p1 + Vector2(0, -1), Color(1, 1, 1, 0.18), 1.0, true)
	for i in range(0, steps + 1, 3):
		var t := float(i) / steps
		var base := Vector2(lerpf(x0, x1, t), lerpf(bottom_floor_y, top_floor_y, t))
		ci.draw_line(base, base + Vector2(0, -hr), Color("3f454d"), 1.0)
	# Upper landing guard rail.
	ci.draw_line(Vector2(x1, top_floor_y - hr), Vector2(s.x - 2, top_floor_y - hr), Color("6c4b2e"), 2.5)
	ci.draw_line(Vector2(s.x - 3, top_floor_y - hr), Vector2(s.x - 3, top_floor_y), Color("3f454d"), 1.0)
	# Emergency lighting and exit signs on every storey.
	for k in storeys:
		var y0 := k * H
		Paint.vgrad(ci, Rect2(0, y0, s.x, CEIL), Color("2d3138"), Color("383d45"))
		ci.draw_rect(Rect2(s.x * 0.5 - 8, y0 + CEIL, 16, 2), Color("fff4d6"))
		Paint.light_cone(ci, Vector2(s.x * 0.5, y0 + CEIL + 2), 14, s.x - 6, H * 0.55, Color(1.0, 0.97, 0.86, 0.07))
		var sign := Rect2(4, y0 + CEIL + 6, 14, 7)
		Paint.box(ci, sign, SIGN_GREEN, 1)
		ci.draw_rect(Rect2(sign.position.x + 3, sign.position.y + 2, 3, 3), Color("f2fff6"))
		ci.draw_line(sign.position + Vector2(7, 3.5), sign.position + Vector2(12, 3.5), Color("f2fff6"), 1.0)
	# A little wear and a fire extinguisher by the lower landing for scale.
	var ex := Vector2(4 + rng.randf() * 2.0, bottom_floor_y)
	Paint.box(ci, Rect2(ex.x, ex.y - 13, 5, 11), Color("c8352b"), 1)
	ci.draw_rect(Rect2(ex.x + 1, ex.y - 15, 3, 2), Color("2b2f35"))
	ci.draw_rect(Rect2(0, 0, 2, s.y), FRAME)
	ci.draw_rect(Rect2(s.x - 2, 0, 2, s.y), FRAME)
