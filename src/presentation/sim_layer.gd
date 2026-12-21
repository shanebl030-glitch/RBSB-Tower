## Draws the people and lift simulation (TowerSim) on top of the rooms: lift cars at their
## simulated positions with their doors, passengers, ropes and counterweights; lit floor
## indicators and call lamps; people walking, climbing stairs and queueing at lift doors.
## Everything comes from the simulation state; this layer never changes it. Motion between
## ticks is smoothed with `alpha` (the fraction of the next tick already elapsed), only where
## the next tick's movement is certain, so nothing is ever drawn somewhere the simulation
## will not be.
class_name SimLayer
extends Node2D

## Below this on-screen scale (window pixels per world pixel: camera zoom times the window's
## stretch) people are drawn as simple shapes; below FAR_ZOOM not at all.
const DETAIL_ZOOM := 0.55
const FAR_ZOOM := 0.22
## Spacing and start offset of the queue beside the lift doors (world pixels).
const QUEUE_GAP := 11.0
const QUEUE_START := 34.0

var state: TowerState
var sim: TowerSim
var camera: Camera2D
## Fraction (0..1) of the next tick already elapsed in real time (from SimClock.ticks_for).
var alpha: float = 0.0

var _mesh: ArrayMesh
var _looks: Dictionary[int, PeopleArt.Look] = {}
## Diagnostics for tests: what the last frame drew.
var drawn_people: int = 0
var drawn_cars: int = 0
var drawn_vacant: int = 0

## Vacant units are dimmed so the player can see at a glance what is not yet let (a plain
## indicator, not final art).
const VACANT_TINT := Color(0.02, 0.03, 0.05, 0.5)
const VACANT_SIGN := Color(0.95, 0.71, 0.27, 0.9)


func _process(_delta: float) -> void:
	if state != null:
		queue_redraw()


func _draw() -> void:
	drawn_people = 0
	drawn_cars = 0
	drawn_vacant = 0
	if state == null:
		return
	var zoom := screen_scale()
	var view := _view_rect().grow(80.0)
	var rec := ArtMesh.new()
	if sim != null:
		_paint_vacancy(rec, view)
	_paint_lifts(rec, view, zoom >= DETAIL_ZOOM)
	if sim != null and zoom >= FAR_ZOOM:
		_paint_people(rec, view, zoom >= DETAIL_ZOOM)
	_mesh = rec.build()
	draw_mesh(_mesh, null)


## Window pixels per world pixel (camera zoom times the stretch to the window size).
func screen_scale() -> float:
	var zoom := camera.zoom.x if camera != null else 1.0
	return zoom * get_viewport().get_final_transform().get_scale().x


func _view_rect() -> Rect2:
	if camera == null:
		return Rect2(-1e6, -1e6, 2e6, 2e6)
	var size := get_viewport_rect().size / camera.zoom.x
	return Rect2(camera.get_screen_center_position() - size * 0.5, size)


func look(p: Person) -> PeopleArt.Look:
	var l: PeopleArt.Look = _looks.get(p.id)
	if l == null:
		if _looks.size() > 4096 and sim != null and _looks.size() > sim.people.size() * 2:
			_looks.clear()
		l = PeopleArt.look_for(p.id, p.kind)
		_looks[p.id] = l
	return l


# --- occupancy --------------------------------------------------------------------------------

func _paint_vacancy(ci: ArtMesh, view: Rect2) -> void:
	for rid: int in sim.tenancy:
		if sim.is_let(rid):
			continue
		var r := state.get_room(rid)
		if r == null:
			continue
		var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width).grow_side(SIDE_BOTTOM, -WorldGrid.SLAB)
		if not rect.intersects(view):
			continue
		drawn_vacant += 1
		ci.draw_rect(rect, VACANT_TINT)
		# A small hanging sign in the middle of the unit.
		var c := Vector2(rect.get_center().x, rect.position.y + 30.0)
		ci.draw_line(c + Vector2(-8, -12), c + Vector2(0, -20), VACANT_SIGN, 1.5)
		ci.draw_line(c + Vector2(8, -12), c + Vector2(0, -20), VACANT_SIGN, 1.5)
		ci.draw_rect(Rect2(c + Vector2(-16, -12), Vector2(32, 14)), VACANT_SIGN)
		ci.draw_rect(Rect2(c + Vector2(-11, -7), Vector2(22, 4)), Color(0.1, 0.08, 0.05, 0.9))


# --- lifts ------------------------------------------------------------------------------------

## Car position in floors (fractional while moving) and door opening 0..1, smoothed by alpha.
func car_view(car: LiftCar) -> Vector2:
	var pos := float(car.pos)
	if car.door == LiftCar.Door.CLOSED and not car.at_floor() and car.dir != 0:
		pos += car.dir * alpha # between floors the car always moves on next tick
	var open := 0.0
	match car.door:
		LiftCar.Door.OPENING:
			open = 1.0 - clampf((car.timer - alpha) / LiftCar.DOOR_TICKS, 0.0, 1.0)
		LiftCar.Door.OPEN:
			open = 1.0
		LiftCar.Door.CLOSING:
			open = clampf((car.timer - alpha) / LiftCar.DOOR_TICKS, 0.0, 1.0)
	return Vector2(car.bottom + pos / car.steps_per_floor, open)


func _paint_lifts(rec: ArtMesh, view: Rect2, detail: bool) -> void:
	for r: RoomInstance in state.rooms():
		var t := state.rules.get_type(r.type_id)
		if t == null or not t.is_lift():
			continue
		var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height)
		if not view.intersects(rect):
			continue
		var car: LiftCar = sim.cars.get(r.id) if sim != null else null
		var floor_pos := float(r.floor_index)
		var open := 0.0
		var dir := 0
		var riders: Array = []
		var calls: Dictionary[int, Vector2i] = {} # floor -> (up, down)
		if car != null and car.bottom == r.floor_index and car.top == r.top_floor():
			var v := car_view(car)
			floor_pos = v.x
			open = v.y
			dir = car.dir
			for pid: int in car.passengers:
				var p: Person = sim.people.get(pid)
				if p != null:
					riders.append(look(p))
			for f: int in car.waiting:
				var c := Vector2i.ZERO
				for pid: int in car.waiting[f]:
					var p: Person = sim.people.get(pid)
					if p != null:
						if p.lift_direction() > 0:
							c.x = 1
						elif p.lift_direction() < 0:
							c.y = 1
				calls[f] = c
		var local := _LocalCanvas.new(rec, rect.position)
		var car_k := float(r.top_floor()) - floor_pos
		TransportArt.draw_car_dynamic(local, rect.size, car_k, open, riders, detail)
		drawn_cars += 1
		if detail:
			var shown := Floors.label(roundi(floor_pos))
			for f in range(r.floor_index, r.top_floor() + 1):
				var c: Vector2i = calls.get(f, Vector2i.ZERO)
				TransportArt.draw_landing_signals(local, rect.size, r.top_floor() - f, shown, dir, c.x == 1, c.y == 1)


# --- people -----------------------------------------------------------------------------------

## Height of the walkable floor surface of a storey (world y).
static func floor_surface_y(floor_index: int) -> float:
	return -floor_index * WorldGrid.FLOOR_H - WorldGrid.SLAB


static func x_to_world(x_units: float) -> float:
	return x_units * WorldGrid.BAY_W / TransportNetwork.X_UNITS_PER_BAY


## Where a travelling person is drawn: Vector3(world x, world y of the feet, facing), or null
## for people not visible in the corridors (in their room, away, or inside a lift car).
func person_view(p: Person, queue_slot: int = 0) -> Variant:
	var leg := p.current_leg()
	match p.state:
		Person.State.WALKING:
			if leg == null:
				return null
			var dx := leg.x - p.x
			var step := clampf(dx, -TransportNetwork.WALK_UNITS_PER_TICK, TransportNetwork.WALK_UNITS_PER_TICK)
			var x := float(p.x) + step * alpha
			return Vector3(x_to_world(x), floor_surface_y(p.floor), 1.0 if dx >= 0 else -1.0)
		Person.State.ON_STAIRS:
			if leg == null:
				return null
			var k := 1.0 - clampf((p.timer - alpha) / TransportNetwork.STAIR_TICKS_PER_FLOOR, 0.0, 1.0)
			var wx := x_to_world(lerpf(p.x, leg.x, k))
			var lo := mini(p.floor, leg.to_floor)
			# Feet on the flight: TransportArt draws it rising from x0 (left, lower floor) to x1
			# (right, upper floor) across the stairwell.
			var flight := TransportArt.stairs_flight_x(state.get_room(leg.link_id))
			var up := clampf(inverse_lerp(flight.x, flight.y, wx), 0.0, 1.0) if flight.y > flight.x else k
			var y := lerpf(floor_surface_y(lo), floor_surface_y(lo + 1), up)
			return Vector3(wx, y, 1.0 if leg.x >= p.x else -1.0)
		Person.State.WAITING:
			# Queue on the landing beside the doors: first left of the doors, then right, then
			# further out, facing the doors.
			var side := -1.0 if queue_slot % 2 == 0 else 1.0
			var off := QUEUE_START + (queue_slot / 2) * QUEUE_GAP
			return Vector3(x_to_world(p.x) + side * off, floor_surface_y(p.floor), -side)
	return null


func _paint_people(rec: ArtMesh, view: Rect2, detail: bool) -> void:
	var slots: Dictionary[int, int] = {}
	for car: LiftCar in sim.cars.values():
		for f: int in car.waiting:
			var q: Array = car.waiting[f]
			for i in q.size():
				slots[q[i]] = i
	var ids: Array[int] = []
	ids.assign(sim.people.keys())
	ids.sort() # stable draw order
	for pid: int in ids:
		var p: Person = sim.people[pid]
		if p.state in [Person.State.AWAY, Person.State.IN_ROOM, Person.State.RIDING]:
			continue
		var v: Variant = person_view(p, slots.get(pid, 0))
		if v == null:
			continue
		var pv: Vector3 = v
		var foot := Vector2(pv.x, pv.y)
		if not view.has_point(foot):
			continue
		var moving := p.state in [Person.State.WALKING, Person.State.ON_STAIRS]
		var phase := foot.x * 0.33 + (foot.y * 0.2 if p.state == Person.State.ON_STAIRS else 0.0)
		PeopleArt.draw_person(rec, foot, pv.z, look(p), phase, moving, detail)
		drawn_people += 1


## Forwards drawing calls with an offset, so artwork written in a structure's local
## coordinates can be recorded straight into the layer's world-space mesh. (Filled polygons
## arrive through Paint as add_triangles, like everything else in the game's artwork.)
class _LocalCanvas:
	var rec: ArtMesh
	var o: Vector2

	func _init(p_rec: ArtMesh, origin: Vector2) -> void:
		rec = p_rec
		o = origin

	func draw_rect(r: Rect2, color: Color, filled: bool = true, width: float = -1.0, aa: bool = false) -> void:
		rec.draw_rect(Rect2(r.position + o, r.size), color, filled, width, aa)

	func draw_line(a: Vector2, b: Vector2, color: Color, width: float = -1.0, aa: bool = false) -> void:
		rec.draw_line(a + o, b + o, color, width, aa)

	func draw_circle(c: Vector2, radius: float, color: Color, filled: bool = true, width: float = -1.0, aa: bool = false) -> void:
		rec.draw_circle(c + o, radius, color, filled, width, aa)

	func draw_arc(c: Vector2, radius: float, a0: float, a1: float, n: int, color: Color, width: float = -1.0, aa: bool = false) -> void:
		rec.draw_arc(c + o, radius, a0, a1, n, color, width, aa)

	func add_triangles(indices: PackedInt32Array, pts: PackedVector2Array, colors: PackedColorArray) -> void:
		rec.add_triangles(indices, _shift(pts), colors)

	func draw_style_box(sb: StyleBox, r: Rect2) -> void:
		rec.draw_style_box(sb, Rect2(r.position + o, r.size))

	func _shift(pts: PackedVector2Array) -> PackedVector2Array:
		var out := PackedVector2Array()
		out.resize(pts.size())
		for i in pts.size():
			out[i] = pts[i] + o
		return out
