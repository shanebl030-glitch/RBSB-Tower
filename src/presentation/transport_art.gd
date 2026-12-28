## Procedural, original artwork for transport structures: stairwells and lift shafts.
## Drawn in structure-local coordinates: origin = top-left of the highest storey, size =
## width x (height * WorldGrid.FLOOR_H). Storey k (0 = top) spans y = k*H .. (k+1)*H.
##
## The shaft (dark steel-panelled interior, rails, machine, landing slabs and a large grey floor
## number on the rear panel at every landing; docs/SHAFT-FLOOR-NUMBERS.md) is static and cached.
## The car (with its lit floor indicator), its ropes and counterweight, its doors and the call
## lamps move with the simulation and are drawn every frame by SimLayer through
## draw_car_dynamic(), draw_car_indicator() and draw_call_lamps().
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

const PANEL_TOP := Color("2b2f35")
const PANEL_BOTTOM := Color("1f2227")
const PANEL_SEAM := Color(0, 0, 0, 0.35)
const PANEL_HIGHLIGHT := Color(1, 1, 1, 0.05)
## The floor numbers: a quiet mid grey, opaque (overlapping strokes must not darken).
const NUMBER := Color("858b93")
## B3.3: a passed landing's number, and its striped band.
const NUMBER_PASSED := Color("4a4e54")
const PASSED_STRIPE := Color("c9a227")
const PASSED_DARK := Color("2a2b2e")
const NUMBER_H := 40.0


## Draws the static shaft. `bottom_floor` is the floor index of its lowest landing (for the
## numbers). Returns how many landing numbers were drawn.
## `skipped` (B3.3): the floors the shaft passes without stopping; their landings get no call
## buttons, a dimmed number and a striped "passes" band (skip_mark_rect).
static func draw_lift(ci: Object, s: Vector2, rng: RandomNumberGenerator, bottom_floor: int = 0,
		skipped: PackedInt32Array = PackedInt32Array()) -> int:
	var storeys := maxi(roundi(s.y / H), 1)
	var labels := landing_labels(bottom_floor, storeys)
	# Shaft interior: dark steel panels, a seam down the middle and across each storey.
	for k in storeys:
		var y0 := k * H
		Paint.vgrad(ci, Rect2(0, y0, s.x, H), PANEL_TOP, PANEL_BOTTOM)
		var mid := y0 + CEIL + (H - CEIL - SLAB) * 0.5
		for yy: float in [y0 + CEIL + 2.0, mid]:
			ci.draw_line(Vector2(3, yy), Vector2(s.x - 3, yy), PANEL_SEAM, 1.0)
			ci.draw_line(Vector2(3, yy + 1), Vector2(s.x - 3, yy + 1), PANEL_HIGHLIGHT, 1.0)
		for x: float in [s.x * 0.5 - 34.0, s.x * 0.5 + 34.0]:
			ci.draw_line(Vector2(x, y0 + CEIL), Vector2(x, y0 + H - SLAB), PANEL_SEAM, 1.0)
		# Rivets at the panel corners.
		for x: float in [s.x * 0.5 - 37.0, s.x * 0.5 + 37.0]:
			for yy: float in [y0 + CEIL + 6.0, y0 + H - SLAB - 6.0]:
				ci.draw_rect(Rect2(x - 1, yy - 1, 2, 2), Color("3b4047"))
	# Guide rails (car rails either side, counterweight rail at the back right).
	var rail_l := 10.0
	var rail_r := s.x - 10.0
	for x: float in [rail_l, rail_r]:
		ci.draw_rect(Rect2(x - 1.5, 0, 3, s.y), STEEL_DARK)
		ci.draw_line(Vector2(x - 0.5, 0), Vector2(x - 0.5, s.y), Color(1, 1, 1, 0.14), 1.0)
	ci.draw_rect(Rect2(s.x - 22, 0, 2, s.y), Color(0.2, 0.22, 0.25, 0.8))
	# Rail brackets every half storey.
	var yb := 20.0
	while yb < s.y:
		for x: float in [rail_l, rail_r]:
			ci.draw_rect(Rect2(x - 4, yb, 8, 2), Color("3a3f46"))
		yb += H * 0.5
	# The floor numbers, centred on the rear panel of every landing (the car hides its own).
	var drawn := 0
	for k in storeys:
		var box := floor_number_rect(s, k)
		var passed := skipped.has(bottom_floor + storeys - 1 - k)
		ShaftGlyphs.draw_text(ci, labels[k], box, NUMBER_PASSED if passed else NUMBER)
		drawn += 1
	# Machine at the head of the shaft: sheave and motor block in the top storey's ceiling.
	var sheave := Vector2(s.x * 0.5, CEIL + 8)
	Paint.box(ci, Rect2(sheave.x - 24, CEIL, 48, 6), Color("2a2e34"), 1)
	ci.draw_circle(sheave, 7.0, Color("363b42"), true, -1.0, true)
	ci.draw_circle(sheave, 4.5, Color("7e8790"), true, -1.0, true)
	ci.draw_circle(sheave, 1.6, Color("25292e"), true, -1.0, true)
	Paint.box(ci, Rect2(sheave.x + 10, CEIL + 2, 12, 9), Color("3d566d"), 1)
	# Landings: slab, ceiling band and the call buttons. (The car, ropes and counterweight are
	# drawn on top by SimLayer, at the simulated position.)
	for k in storeys:
		var passed := skipped.has(bottom_floor + storeys - 1 - k)
		_landing(ci, s, k, rng, not passed)
		if passed:
			_passed_band(ci, skip_mark_rect(s, k))
	# Shaft walls left and right.
	ci.draw_rect(Rect2(0, 0, 3, s.y), FRAME)
	ci.draw_rect(Rect2(s.x - 3, 0, 3, s.y), FRAME)
	return drawn


## The landing names from the top storey down: `G`, `1`, `2`... and `B1`, `B2`... (Floors.label).
static func landing_labels(bottom_floor: int, storeys: int) -> PackedStringArray:
	var out := PackedStringArray()
	for k in storeys:
		out.append(Floors.label(bottom_floor + storeys - 1 - k))
	return out


## The box of storey k's floor number on the rear panel: centred across the shaft and in the
## storey's clear height, inside the car's outline at that storey (so the car hides it exactly).
static func floor_number_rect(s: Vector2, k: int) -> Rect2:
	var car := _car_rect(s, float(k))
	var w := minf(car.size.x - 4.0, 58.0)
	var cy := car.get_center().y - 3.0
	return Rect2(s.x * 0.5 - w * 0.5, cy - NUMBER_H * 0.5, w, NUMBER_H)


## Car body inside storey k (fractional while moving): centred, standing on the storey's floor.
## The car's interior rectangle in the shaft's local coordinates (k = storeys below the top).
static func car_rect(s: Vector2, k: float) -> Rect2:
	return _car_rect(s, k)


## Rider slots (P2): one place per person, in three staggered depth rows so every head stays
## visible: slots 0-5 front, 6-10 middle, 11-15 back. Returns Vector3(foot x, foot y, row) in the
## car's coordinates (the same space as `car`).
const RIDER_ROWS: Array[int] = [6, 5, 5]


static func rider_slot_foot(car: Rect2, slot: int) -> Vector3:
	var inner := car.size.x - 14.0
	var x0 := car.position.x + 7.0
	var floor_y := car.end.y - 3.0
	if slot < 6:
		return Vector3(x0 + inner * slot / 5.0, floor_y, 0)
	if slot < 11:
		return Vector3(x0 + inner * (slot - 6 + 0.5) / 5.0, floor_y - 2.5, 1)
	return Vector3(x0 + inner * (0.05 + (slot - 11) * 0.225), floor_y - 5.0, 2)


static func _car_rect(s: Vector2, k: float) -> Rect2:
	var floor_y := (k + 1) * H - SLAB
	var w := minf(s.x - 30.0, 62.0)
	return Rect2(s.x * 0.5 - w * 0.5, floor_y - 66.0, w, 66.0)


static func _landing(ci: Object, s: Vector2, k: int, _rng: RandomNumberGenerator, served: bool = true) -> void:
	var y0 := k * H
	var floor_y := y0 + H - SLAB
	# Floor slab and lit edge (the landing in front of the doors).
	Paint.vgrad(ci, Rect2(0, floor_y, s.x, SLAB), SLAB_COLOR, SLAB_COLOR.darkened(0.35))
	ci.draw_line(Vector2(0, floor_y + 0.5), Vector2(s.x, floor_y + 0.5), SLAB_EDGE, 1.0)
	# Ceiling band.
	Paint.vgrad(ci, Rect2(0, y0, s.x, CEIL), Color("2d3138"), Color("383d45"))
	if not served:
		return # B3.3: a floor the lift passes has no call buttons
	# Call buttons beside the car, clear of it.
	var panel := call_panel_rect(s, k)
	Paint.box(ci, panel, Color("8e979f"), 1)
	ci.draw_circle(panel.position + Vector2(3, 4), 1.6, Color("e9edf1"), true, -1.0, true)
	ci.draw_circle(panel.position + Vector2(3, 10), 1.6, Color("e9edf1"), true, -1.0, true)


## The car's lit floor indicator: a compact display on the car's crosshead, so it travels with
## the car (as in the approved concept).
static func car_indicator_rect(car: Rect2) -> Rect2:
	return Rect2(car.get_center().x - 13.0, car.position.y - 15.0, 26.0, 9.0)


## B3.3: the striped band across a landing the lift passes without stopping (storey k from the
## top), just above its slab and between the shaft walls.
static func skip_mark_rect(s: Vector2, k: int) -> Rect2:
	var floor_y := k * H + H - SLAB
	return Rect2(4.0, floor_y - 10.0, s.x - 8.0, 9.0)


static func _passed_band(ci: Object, r: Rect2) -> void:
	ci.draw_rect(r, PASSED_DARK)
	var x := r.position.x - r.size.y
	while x < r.end.x:
		var a := Vector2(maxf(x, r.position.x), r.end.y)
		var b := Vector2(minf(x + r.size.y, r.end.x), r.position.y)
		var a2 := Vector2(maxf(x + 4.0, r.position.x), r.end.y)
		var b2 := Vector2(minf(x + 4.0 + r.size.y, r.end.x), r.position.y)
		if a.x < a2.x and b.x < b2.x:
			Paint.colored_polygon(ci, PackedVector2Array([a, a2, b2, b]), PASSED_STRIPE)
		x += 8.0
	ci.draw_rect(r, Color(0, 0, 0, 0.5), false, 1.0)



## Call buttons beside the car at storey k (up lamp on top, down lamp below).
static func call_panel_rect(s: Vector2, k: int) -> Rect2:
	var floor_y := k * H + H - SLAB
	return Rect2(s.x * 0.5 + 36, floor_y - 40, 6, 14)


## The moving parts of a lift, in the shaft's local coordinates (`s` = shaft size).
## `car_k` is the car's position in storeys from the top (fractional while moving), `open` the
## door opening 0..1, `riders` the looks of the people aboard (PeopleArt), `detail` false for a
## simplified far-zoom drawing.
## `riders`: [slot, PeopleArt.Look] for every rider to draw (P2: all of them, in their slots).
## Returns how many riders were drawn.
static func draw_car_dynamic(ci: Object, s: Vector2, car_k: float, open: float, riders: Array, detail: bool) -> int:
	var car := _car_rect(s, car_k)
	var sheave := Vector2(s.x * 0.5, CEIL + 8)
	# Hoist ropes from the sheave to the crosshead, and the counterweight, which moves the other way.
	for dx: float in [-3.0, 0.0, 3.0]:
		ci.draw_line(Vector2(sheave.x + dx, sheave.y + 5), Vector2(car.get_center().x + dx, car.position.y - 15),
				Color(0.12, 0.13, 0.15, 0.45), 1.0) # light: they pass in front of the floor numbers
	var cw_y := clampf(s.y - car.position.y, CEIL + 20, s.y - 30)
	ci.draw_line(Vector2(s.x - 17, sheave.y), Vector2(s.x - 17, cw_y), Color(0.12, 0.13, 0.15, 0.8), 1.0)
	ci.draw_rect(Rect2(s.x - 21, cw_y, 8, 22), Color("33373d"))
	# Crosshead and safety gear above the car.
	ci.draw_rect(Rect2(car.position.x - 3, car.position.y - 6, car.size.x + 6, 4), Color("30353c"))
	Paint.box(ci, car_indicator_rect(car), Color("15181c"), 1)
	# Lit interior: warm panels, mirror, handrail, ceiling light.
	Paint.vgrad(ci, car, Color("f3e6cc"), Color("d7c3a0"))
	if detail:
		var mirror := Rect2(car.position.x + 8, car.position.y + 10, car.size.x - 16, 30)
		Paint.vgrad(ci, mirror, Color("b9cbd6"), Color("8ea4b1"))
		ci.draw_line(mirror.position + Vector2(4, 26), mirror.position + Vector2(18, 4), Color(1, 1, 1, 0.25), 2.0)
		ci.draw_rect(Rect2(car.position.x + 4, car.position.y + 44, car.size.x - 8, 2), Color("b48a4e"))
	ci.draw_rect(Rect2(car.position.x + 6, car.position.y + 1, car.size.x - 12, 2), Color("fff6dd"))
	# Passengers in their slots: back row first, so the front row stands in front.
	var drawn := 0
	for row in [2, 1, 0]:
		for entry: Array in riders:
			var f := rider_slot_foot(car, entry[0])
			if int(f.z) != row:
				continue
			var facing := 1.0 if int(entry[0]) % 2 == 0 else -1.0
			PeopleArt.draw_person(ci, Vector2(f.x, f.y), facing, entry[1], 0.0, false, detail, [1.0, 0.9, 0.8][row])
			drawn += 1
	ci.draw_rect(Rect2(car.position.x, car.end.y - 3, car.size.x, 3), Color("6d5a44"))
	# Doors: two glass-panelled leaves that slide apart from the middle.
	var half := car.size.x * 0.5
	var leaf := maxf(half * (1.0 - clampf(open, 0.0, 1.0)), 4.0)
	for side: int in [-1, 1]:
		var x0 := car.position.x if side < 0 else car.end.x - leaf
		var r := Rect2(x0, car.position.y, leaf, car.size.y)
		ci.draw_rect(r, Color(0.66, 0.70, 0.74, 0.95))
		if r.size.x > 8.0:
			ci.draw_rect(r.grow_individual(-2.0, -4.0, -2.0, -6.0), Color(0.72, 0.84, 0.92, 0.32))
	if open < 0.02:
		ci.draw_line(Vector2(car.get_center().x, car.position.y), Vector2(car.get_center().x, car.end.y), Color("4b525a"), 1.0)
	# Car frame.
	ci.draw_rect(Rect2(car.position.x - 2, car.position.y - 2, car.size.x + 4, 2), FRAME)
	ci.draw_rect(Rect2(car.position.x - 2, car.position.y, 2, car.size.y), FRAME)
	ci.draw_rect(Rect2(car.end.x, car.position.y, 2, car.size.y), FRAME)
	if open > 0.05 and detail:
		# Light spilling onto the landing in front of the open car.
		Paint.glow(ci, Vector2(car.get_center().x, car.end.y + 1), Vector2(car.size.x * 0.6 * open, 3),
				Color(1.0, 0.9, 0.7, 0.25), 16)
	return drawn


## The car's lit floor indicator: the floor it is at (or passing) and its direction.
static func draw_car_indicator(ci: Object, car: Rect2, floor_text: String, dir: int) -> void:
	var box := car_indicator_rect(car)
	var lit := Color(1.0, 0.55, 0.25)
	if dir != 0:
		var c := Vector2(box.position.x + 5, box.get_center().y)
		var tip := -3.0 if dir > 0 else 3.0
		Paint.colored_polygon(ci, PackedVector2Array([c + Vector2(-2.5, -tip * 0.7), c + Vector2(2.5, -tip * 0.7), c + Vector2(0, tip)]), lit)
	SevenSeg.draw_text(ci, floor_text, Vector2(box.position.x + 10, box.position.y + 2), 5.0, lit)


## The call lamps on storey k (up on top, down below).
static func draw_call_lamps(ci: Object, s: Vector2, k: int, call_up: bool, call_down: bool) -> void:
	var panel := call_panel_rect(s, k)
	if call_up:
		Paint.glow(ci, panel.position + Vector2(3, 4), Vector2(3.2, 3.2), Color(1.0, 0.75, 0.3, 0.55), 10)
		ci.draw_circle(panel.position + Vector2(3, 4), 1.6, Color("ffcf6b"))
	if call_down:
		Paint.glow(ci, panel.position + Vector2(3, 10), Vector2(3.2, 3.2), Color(1.0, 0.75, 0.3, 0.55), 10)
		ci.draw_circle(panel.position + Vector2(3, 10), 1.6, Color("ffcf6b"))


# --- stairs -----------------------------------------------------------------------------------

const FLIGHT_X0 := 8.0
const FLIGHT_LANDING_W := 14.0


## World x where a staircase's flight leaves the lower floor (x) and reaches the upper (y).
static func stairs_flight_x(room: RoomInstance) -> Vector2:
	if room == null:
		return Vector2.ZERO
	var left := room.bay * WorldGrid.BAY_W
	return Vector2(left + FLIGHT_X0, left + room.width * WorldGrid.BAY_W - FLIGHT_LANDING_W)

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
	var landing_w := FLIGHT_LANDING_W
	Paint.vgrad(ci, Rect2(s.x - landing_w, top_floor_y, landing_w, SLAB), SLAB_COLOR, SLAB_COLOR.darkened(0.35))
	ci.draw_line(Vector2(s.x - landing_w, top_floor_y + 0.5), Vector2(s.x, top_floor_y + 0.5), SLAB_EDGE, 1.0)
	# Bottom floor slab across the full width.
	Paint.vgrad(ci, Rect2(0, bottom_floor_y, s.x, SLAB), SLAB_COLOR, SLAB_COLOR.darkened(0.35))
	ci.draw_line(Vector2(0, bottom_floor_y + 0.5), Vector2(s.x, bottom_floor_y + 0.5), SLAB_EDGE, 1.0)
	# The flight: risers from the bottom-left landing to the upper landing.
	var x0 := FLIGHT_X0
	var x1 := s.x - FLIGHT_LANDING_W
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
