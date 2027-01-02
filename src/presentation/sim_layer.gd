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
## Stage 3 integration (James 8302881646): the InteriorDepth style rooms are drawn in. In a depth style, people
## resting in a room stand, sit or lie at their row's depth, and the seated and lying are drawn in the two
## people slices (slice_nodes: TowerView.people_back, people_front) between the rooms' depth layers. Classic
## draws exactly as before.
var interior_style: String = InteriorDepth.STYLE_CLASSIC
var depth_shear: float = 0.0
var slice_nodes: Array = []
var _slice_recs: Array[ArtMesh] = []
var _slice_meshes: Array = []

var _mesh: ArrayMesh
## B1: pre-rendered sprite people (null = Classic figures). Set by the game from the People style
## setting when the private atlases are installed.
var sprites: SpritePeople = null
var _batch: SpriteBatch = null
## FS1: Shano's own set (private; null when not installed). Used only while `sprites` is on
## (MakeHuman style) and only for the founder; without it he is drawn as his Classic figure.
var founder_sprites: SpritePeople = null
## TI1: per person while walking with a known standstill: [px since setting off (INF unknown), px
## left (INF unknown), from standing, to standing, known straight length to the end (INF unknown)].
## Filled by the layout each paint; read when choosing sprite cells. Presentation only.
var _motion: Dictionary = {}
## TI1 refinement: person id -> the stop's settle cell for someone who has just arrived at their place
## in a room after a walk that played the stop take (rebuilt with the layout; presentation only).
var _settle: Dictionary = {}
## TI2 (approved "stop then pivot", 31 December 2026): the head of a lift queue turns on the spot to
## face the doors once standing there for the settle's time, holds it, and turns back when their car's
## doors open. `_pivot` maps person id -> the pivot cell drawn now (rebuilt with the layout);
## `_pivot_turn` remembers each turn as [angle (0 profile .. 1 facing the doors) at t0, t0 in ticks,
## direction +1 turning to the doors / -1 turning back]; `_pivot_still` the tick each head was first
## seen standing at the front. Presentation only, for the sim it was made for.
var _pivot: Dictionary = {}
## TI3: person id -> the 180-degree turn cell drawn now (rebuilt with the layout; see room_view).
var _turn: Dictionary = {}
var _pivot_turn: Dictionary = {}
var _pivot_still: Dictionary = {}
var _pivot_sim: TowerSim = null
var _approach_first: Dictionary = {}
## TI1-F: what the drawing remembers of the founder's walks (presentation only, never saved):
## standing (seen standing at his point at the last layout), stand_x, trip (trip_since of the walk
## being drawn), from_stand (that walk began from standing), start_x, leg, first_remain, and
## arrive = [facing, walk px, from_stand, trip] of the walk that ended in a stop, for his settle.
## Unknown after loading a save: he then walks on the loop and stands without a settle, as before.
var _founder_walk: Dictionary = {}
## TI1 diagnostics per paint: sprite cells per mode, and walks that had a standstill but no fit.
var transition_modes: Dictionary = {}
var transition_misses: int = 0
var _founder_batch: SpriteBatch = null
## This frame: the founder drawn with his own sprites (0 or 1) / as his Classic figure.
var drawn_founder_sprites: int = 0
var drawn_founder_classic: int = 0
var _zoom_now: float = 1.0
var _after_mesh: ArrayMesh
## The sprite meshes drawn last frame: kept referenced until the next draw, because the renderer
## uses them after _draw() returns (a freed mesh would be drawn as "mesh is null").
var _sprite_meshes: Array[ArrayMesh] = []
## B1 diagnostics: sprite people drawn last frame, per tier, and the largest magnification seen.
var drawn_sprites: int = 0
var sprite_tiers: Dictionary[int, int] = {}
var max_sprite_magnification: float = 0.0
var _looks: Dictionary[int, PeopleArt.Look] = {}
## Diagnostics for tests: what the last frame drew.
var drawn_people: int = 0
var drawn_cars: int = 0
var drawn_vacant: int = 0
## P2: riders drawn inside cars (close and medium zoom), the sum of the "×N" badges (far zoom),
## and every person id drawn this frame by any painter (each person must appear at most once).
var drawn_riders: int = 0
var badge_total: int = 0
## P3.1: the sum of the "N inside" room badges drawn (far zoom), and how many people were drawn
## in their rooms (closer zoom).
var inside_badge_total: int = 0
var drawn_in_rooms: int = 0
## U4b: landing passage plates drawn this frame (one per landing in view).
var drawn_passages: int = 0
## RL1: people drawn lying asleep and seated typing in the last frame (tests and QA).
var drawn_lying: int = 0
var drawn_typing: int = 0
## RL1: a presentation clock for small in-place motion (typing): advances only while the game
## clock does, so the picture stands still when paused.
var anim_time: float = 0.0
var _anim_key: float = -1.0
## Tests: called on every in-room evaluation (LOD check). Never set in the game.
var room_view_probe: Callable = Callable()
var drawn_ids: Array[int] = []
## Diagnostic overlay (QA/review aid, never on by default): per car id, floor, direction, doors,
## aboard/capacity, getting off and waiting; per person (close zoom) a small id > destination tag.
var diagnostics: bool = false
var _tags: Array = [] # [world position, text] gathered while painting, drawn as text after the mesh
## F2/N2: the person picked in the inspector (a quiet ring) and the one just found with Find
## (a pulsing ring and their name for HIGHLIGHT_SECONDS of real time). 0 = nobody.
var selected_person_id: int = 0
## Someone who leaves a queue without boarding (L1: a lunch-goer who gives up on the lifts) walks
## from the place they were drawn in the queue rather than jumping to the landing: the feet each
## waiter was drawn at last layout, and for each such leaver [from, since (tick + alpha), ticks].
## Presentation memory only, for the sim it was made for (see _queue_memory_for).
var _queued_at: Dictionary = {}
var _leaving_queue: Dictionary = {}
var _queue_memory_sim: TowerSim = null
## Waiters walking up to a new place after someone ahead left the queue without boarding (giving
## up on a lunch, rerouting at the landing): pid -> [from (drawn feet), since (sim time), ticks].
## Moving up behind a boarder is already continuous (crossing progress) and never starts one.
var _queue_shift: Dictionary = {}
## A drawn queue place moving more than this between two layouts is a step, not a slide.
const QUEUE_STEP_PX := 4.0
var highlight_id: int = 0
var highlight_left: float = 0.0
const HIGHLIGHT_SECONDS := 4.0
const SELECT_RING := Color(0.98, 0.84, 0.4, 0.95)
var _marks: Array = [] # [person id, feet] for the selected/highlighted people drawn this frame

## Vacant units are dimmed so the player can see at a glance what is not yet let (a plain
## indicator, not final art).
const VACANT_TINT := Color(0.02, 0.03, 0.05, 0.5)
const VACANT_SIGN := Color(0.95, 0.71, 0.27, 0.9)


func _process(delta: float) -> void:
	if state != null:
		if sim != null:
			var key := float(sim.now()) + alpha
			if key != _anim_key:
				anim_time += delta
				_anim_key = key
		queue_redraw()
	if highlight_left > 0.0:
		highlight_left = maxf(0.0, highlight_left - delta)
		if highlight_left == 0.0:
			highlight_id = 0


## Stage 3 integration: switches between Classic and the 2.5D interiors (A or B).
func set_interior(style: String) -> void:
	interior_style = style if InteriorDepth.STYLES.has(style) else InteriorDepth.STYLE_CLASSIC
	depth_shear = InteriorDepth.shear(interior_style)
	_layout_rev += 1
	_place_cache.clear()
	_spot_cache.clear()
	queue_redraw()


func depth_on() -> bool:
	return InteriorDepth.is_depth(interior_style)


## This frame's mesh of people slice `index` (InteriorDepth.SLICE_BACK / SLICE_FRONT), or null.
func slice_mesh(index: int) -> ArrayMesh:
	return _slice_meshes[index] if index < _slice_meshes.size() else null


## Starts the Find highlight on a person (real seconds, so it also shows while paused).
func highlight(pid: int, seconds: float = HIGHLIGHT_SECONDS) -> void:
	highlight_id = pid
	highlight_left = seconds


## The person drawn under a world position, or 0. Only people actually drawn at this zoom count;
## of overlapping figures the one painted last (in front) wins.
func person_at(world: Vector2) -> int:
	if sim == null or screen_scale() < FAR_ZOOM:
		return 0
	var layout := people_layout()
	var best := 0
	var best_d := INF
	for pid: int in layout:
		var p: Person = sim.people.get(pid)
		if p == null:
			continue
		var feet: Vector2 = layout[pid]
		var h := look(p).height
		var box := Rect2(feet.x - 9.0, feet.y - h - 4.0, 18.0, h + 7.0)
		if box.has_point(world):
			var d := absf(world.x - feet.x)
			if d <= best_d: # later entries are painted in front
				best_d = d
				best = pid
	return best


func _draw() -> void:
	drawn_people = 0
	drawn_cars = 0
	drawn_vacant = 0
	drawn_riders = 0
	badge_total = 0
	inside_badge_total = 0
	drawn_in_rooms = 0
	drawn_passages = 0
	drawn_lying = 0
	drawn_typing = 0
	drawn_ids.clear()
	_tags.clear()
	_marks.clear()
	_slice_meshes.clear()
	_slice_recs.clear()
	if depth_on():
		_slice_recs = [ArtMesh.new(), ArtMesh.new()]
	if state == null:
		_redraw_slices()
		return
	drawn_sprites = 0
	transition_modes.clear()
	transition_misses = 0
	drawn_founder_sprites = 0
	drawn_founder_classic = 0
	sprite_tiers.clear()
	max_sprite_magnification = 0.0
	var zoom := screen_scale()
	_zoom_now = zoom
	var view := _view_rect().grow(80.0)
	var rec := ArtMesh.new()
	# Counts and badges go in a second mesh so they stay above sprite people (B1).
	var after := ArtMesh.new()
	_batch = SpriteBatch.new() if sprites != null else null
	_founder_batch = SpriteBatch.new() if sprites != null and founder_sprites != null else null
	if sim != null:
		_paint_vacancy(rec, view)
	_paint_lifts(rec, view, zoom >= DETAIL_ZOOM, zoom >= FAR_ZOOM, zoom)
	_paint_passages(rec, view)
	if sim != null and zoom >= FAR_ZOOM:
		_paint_people(rec, view, zoom >= DETAIL_ZOOM)
		_paint_queue_counts(after, view, zoom)
	if sim != null and zoom < DETAIL_ZOOM:
		_paint_inside_badges(after, view, zoom)
	_mesh = rec.build()
	draw_mesh(_mesh, null)
	for sr: ArtMesh in _slice_recs:
		_slice_meshes.append(sr.build() if sr.vertex_count() > 0 else null)
	_redraw_slices()
	_sprite_meshes.clear()
	if _batch != null:
		for tier: int in _batch.tiers_used():
			var sm := _batch.build(tier)
			_sprite_meshes.append(sm)
			draw_mesh(sm, sprites.textures[tier])
	if _founder_batch != null:
		for tier: int in _founder_batch.tiers_used():
			var fm := _founder_batch.build(tier)
			_sprite_meshes.append(fm)
			draw_mesh(fm, founder_sprites.textures[tier])
	_after_mesh = after.build()
	if after.vertex_count() > 0: # an empty mesh has no surface to draw (it would log an error)
		draw_mesh(_after_mesh, null)
	if diagnostics:
		_draw_diagnostics(zoom)


## The people slices draw this frame's meshes (queued after this layer's own draw, so in the same frame).
func _redraw_slices() -> void:
	for n: Variant in slice_nodes:
		if is_instance_valid(n):
			(n as CanvasItem).queue_redraw()


## Rings round the selected and the found person, and the found person's name above them,
## drawn by PeopleMarks on `canvas` (above walls and lighting) from this frame's people.
func draw_marks(canvas: CanvasItem) -> void:
	if sim == null:
		return
	var px := 1.0 / maxf(_zoom_now, 0.01) # one window pixel in world units
	for m: Array in _marks:
		var p: Person = sim.people.get(m[0])
		if p == null:
			continue
		var feet: Vector2 = m[1]
		var h := look(p).height
		var centre := feet + Vector2(0, -h * 0.5)
		var r := maxf(h * 0.52, 9.0 * px)
		if p.id == highlight_id and highlight_left > 0.0:
			var pulse := 0.5 + 0.5 * sin(anim_time * 7.0)
			canvas.draw_arc(centre, r + (3.0 + 5.0 * pulse) * px, 0.0, TAU, 40, Color(1.0, 0.92, 0.45, 0.55 + 0.4 * pulse), 3.0 * px, true)
			canvas.draw_arc(centre, r, 0.0, TAU, 40, Color(0.05, 0.06, 0.08, 0.6), 2.0 * px, true)
			var font := ThemeDB.fallback_font
			var size := maxi(8, roundi(15.0 * px))
			var label := sim.person_name(p)
			var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			var at := Vector2(feet.x - w * 0.5, feet.y - h - r * 0.4 - 6.0 * px)
			canvas.draw_rect(Rect2(at + Vector2(-4, -size) * Vector2(px, 1.0), Vector2(w + 8.0 * px, size * 1.3)), Color(0.05, 0.07, 0.1, 0.8))
			canvas.draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(1.0, 0.94, 0.62))
		if p.id == selected_person_id:
			canvas.draw_arc(centre, r, 0.0, TAU, 40, SELECT_RING, 2.0 * px, true)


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
	if car.door == LiftCar.Door.CLOSED:
		if not car.at_floor():
			pos += car.dir * alpha # between floors the car always moves on next tick
		else:
			# At a floor it moves on only if it neither stops nor waits: ask the car's own plan,
			# so a car passing a floor does not pause a tick and then jump.
			var plan := car.plan_step(sim.people)
			if plan.x == LiftCar.PLAN_MOVE:
				pos += plan.y * alpha
	var open := 0.0
	match car.door:
		LiftCar.Door.OPENING:
			open = 1.0 - clampf((car.timer - alpha) / LiftCar.DOOR_TICKS, 0.0, 1.0)
		LiftCar.Door.OPEN:
			open = 1.0
		LiftCar.Door.CLOSING:
			open = clampf((car.timer - alpha) / LiftCar.DOOR_TICKS, 0.0, 1.0)
	return Vector2(car.bottom + pos / car.steps_per_floor, open)


func _paint_lifts(rec: ArtMesh, view: Rect2, detail: bool, people_shown: bool, zoom: float) -> void:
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
		var aboard := 0
		var calls: Dictionary[int, Vector2i] = {} # floor -> (up, down)
		if car != null and car.bottom == r.floor_index and car.top == r.top_floor():
			var v := car_view(car)
			floor_pos = v.x
			open = v.y
			dir = car.dir
			aboard = car.passengers.size()
			if people_shown:
				# Car painter: every rider in their slot, except one still crossing the doors
				# (drawn by the crossing painter until their transfer ends).
				for i in car.slots.size():
					var pid := car.slots[i]
					if pid == 0 or (pid == car.crossing and car.step > 0):
						continue
					var p: Person = sim.people.get(pid)
					if p != null:
						riders.append([i, look(p)])
						drawn_ids.append(pid)
						if diagnostics and detail:
							var foot := TransportArt.rider_slot_foot(TransportArt.car_rect(rect.size, float(r.top_floor()) - floor_pos), i)
							_tags.append([rect.position + Vector2(foot.x, foot.y - 26.0), _tag(p)])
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
		drawn_riders += TransportArt.draw_car_dynamic(local, rect.size, car_k, open, riders, detail)
		drawn_cars += 1
		# The count shows whenever riders are too small to count by eye: simple shapes (below
		# DETAIL_ZOOM, reachable at the camera's minimum zoom) or not drawn at all (FAR_ZOOM).
		if not detail and aboard > 0:
			_paint_badge(rec, rect.position + TransportArt.car_rect(rect.size, car_k).get_center(), aboard, zoom)
		if detail:
			TransportArt.draw_car_indicator(local, TransportArt.car_rect(rect.size, car_k), Floors.label(roundi(floor_pos)), dir)
			for f in range(r.floor_index, r.top_floor() + 1):
				var c: Vector2i = calls.get(f, Vector2i.ZERO)
				if c != Vector2i.ZERO:
					TransportArt.draw_call_lamps(local, rect.size, r.top_floor() - f, c.x == 1, c.y == 1)
		if diagnostics and car != null:
			var cr := TransportArt.car_rect(rect.size, car_k)
			_tags.append([rect.position + Vector2(cr.position.x, cr.position.y - 12.0), _car_tag(car)])


## U4 §7: the foreground passage. At every landing a slim floor plate spans the shaft's full width
## at floor level, drawn in front of the car (which sinks behind it between floors) and behind
## the people, so anyone walking along the floor crosses the core in front of it on the plate.
func passage_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for r: RoomInstance in state.rooms():
		var t := state.rules.get_type(r.type_id)
		if t == null or not t.is_lift():
			continue
		var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height)
		for k in r.height:
			out.append(Rect2(rect.position.x, rect.position.y + (k + 1) * WorldGrid.FLOOR_H - WorldGrid.SLAB, rect.size.x, WorldGrid.SLAB))
	return out


func _paint_passages(rec: ArtMesh, view: Rect2) -> void:
	for p: Rect2 in passage_rects():
		if not view.intersects(p):
			continue
		Paint.vgrad(rec, p, Color("50565e"), Color("343a42"))
		rec.draw_line(Vector2(p.position.x, p.position.y + 0.5), Vector2(p.end.x, p.position.y + 0.5), Color("8a929b"), 1.0)
		# Nosing strips where the plate meets the room floor either side.
		rec.draw_rect(Rect2(p.position.x, p.position.y, 3, p.size.y), Color("23282f"))
		rec.draw_rect(Rect2(p.end.x - 3, p.position.y, 3, p.size.y), Color("23282f"))
		drawn_passages += 1


## Below DETAIL_ZOOM (riders are simple shapes, or not drawn below FAR_ZOOM): an exact "×N"
## count on the car, sized to stay readable.
func _paint_badge(rec: ArtMesh, centre: Vector2, n: int, zoom: float) -> void:
	badge_total += n
	_paint_count(rec, centre, n, zoom, true)


## A readable count badge: "×N" with an amber border (riders in a car), or the bare number with a
## teal border (people inside a room; a sign before the digits read as an extra "1" when small).
## `plus`: "+N" with a grey-blue border (people waiting beyond a queue's cap, U4 §7).
## Digit heights in screen pixels: ordinary count badges, and the larger "+N" queue overflow
## count (James 8057139028: legible at mid zoom beside people and signs).
const COUNT_DIGIT_PX := 11.0
const OVERFLOW_DIGIT_PX := 15.0
## A badge box is this many digit heights tall.
const BOX_PER_DIGIT := 1.6


## The world rect of a count badge centred on `centre` (drawn by _paint_count).
static func count_box(centre: Vector2, n: int, zoom: float, cross_sign: bool, plus: bool = false) -> Rect2:
	var h := (OVERFLOW_DIGIT_PX if plus else COUNT_DIGIT_PX) / maxf(zoom, 0.01)
	var lead := h * 0.65 if cross_sign or plus else 0.0
	var w := h * 0.5 + lead + SevenSeg.advance(h) * str(n).length() + h * 0.3
	return Rect2(centre.x - w * 0.5, centre.y - h * BOX_PER_DIGIT * 0.5, w, h * BOX_PER_DIGIT)


func _paint_count(rec: ArtMesh, centre: Vector2, n: int, zoom: float, cross_sign: bool, plus: bool = false) -> void:
	var box := count_box(centre, n, zoom, cross_sign, plus)
	var h := box.size.y / BOX_PER_DIGIT
	var text := str(n)
	var lead := h * 0.65 if cross_sign or plus else 0.0
	rec.draw_rect(box, Color(0.06, 0.08, 0.11, 0.95 if plus else 0.92))
	var edge := Color(1.0, 0.78, 0.35, 0.95) if cross_sign else (Color(1.0, 0.72, 0.3, 1.0) if plus else Color(0.35, 0.85, 0.8, 0.95))
	rec.draw_rect(box, edge, false, h * (0.12 if plus else 0.08))
	var x0 := box.position.x + h * 0.25
	var y0 := centre.y - h * 0.25
	var ink := Color(1.0, 0.85, 0.5) if cross_sign else (Color(1.0, 0.93, 0.78) if plus else Color(0.75, 0.97, 0.93))
	if plus:
		rec.draw_line(Vector2(x0, y0 + h * 0.25), Vector2(x0 + h * 0.45, y0 + h * 0.25), ink, h * 0.12)
		rec.draw_line(Vector2(x0 + h * 0.225, y0), Vector2(x0 + h * 0.225, y0 + h * 0.5), ink, h * 0.12)
	elif cross_sign:
		rec.draw_line(Vector2(x0, y0), Vector2(x0 + h * 0.45, y0 + h * 0.5), ink, h * 0.12)
		rec.draw_line(Vector2(x0 + h * 0.45, y0), Vector2(x0, y0 + h * 0.5), ink, h * 0.12)
	SevenSeg.draw_text(rec, text, Vector2(x0 + lead, centre.y - h * 0.5), h, ink)


func _tag(p: Person) -> String:
	var leg := p.current_leg()
	return "%d>%s" % [p.id, Floors.label(leg.to_floor) if leg != null else "-"]


func _car_tag(car: LiftCar) -> String:
	var f := car.floor_index()
	var off := 0
	for pid: int in car.passengers:
		if car.people_dest_cache.get(pid, LiftCar.NO_FLOOR) == f:
			off += 1
	var waits: Array[String] = []
	var floors: Array[int] = []
	floors.assign(car.waiting.keys())
	floors.sort()
	for wf: int in floors:
		waits.append("%s:%d" % [Floors.label(wf), car.waiting[wf].size()])
	return "car %d %s %s %s  %d/%d  off %d  wait %d  [%s]" % [car.lift_id, Floors.label(f),
		["v", "-", "^"][car.dir + 1], LiftCar.Door.keys()[car.door], car.passengers.size(), car.capacity,
		off, car.waiting.get(f, []).size(), " ".join(waits)]


func _draw_diagnostics(zoom: float) -> void:
	var font := ThemeDB.fallback_font
	var size := maxi(8, roundi(11.0 / maxf(zoom, 0.01)))
	var tl := _view_rect().position + Vector2(12, 64) / maxf(zoom, 0.01) # below the HUD's top bar
	draw_string(font, tl + Vector2(0, size), "DIAGNOSTICS (QA overlay, not a game feature): F3 to hide",
		HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(1.0, 0.45, 0.35))
	# Tags of people standing close together are stacked upwards instead of printed on top of
	# each other.
	var line := float(size) * 1.05
	var placed: Array[Rect2] = []
	for tg: Array in _tags:
		var pos: Vector2 = tg[0]
		var box := Rect2(pos - Vector2(0, line), Vector2(font.get_string_size(tg[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x, line))
		var tries := 0
		while tries < 8 and placed.any(func(o: Rect2) -> bool: return o.intersects(box)):
			box.position.y -= line
			tries += 1
		placed.append(box)
		pos = box.position + Vector2(0, line)
		draw_string(font, pos + Vector2(1, 1), tg[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.8))
		draw_string(font, pos, tg[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(1.0, 0.95, 0.6))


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
			var wx := x_to_world(x)
			var next := p.leg_index + 1
			if next < p.legs.size() and p.legs[next].kind == TransportNetwork.LegKind.LIFT and dx != 0:
				wx = _lift_approach(wx, x_to_world(leg.x), queue_side(signi(p.legs[next].to_floor - p.legs[next].floor)))
			if leg.kind == TransportNetwork.LegKind.STREET:
				return Vector3(wx, lerpf(floor_surface_y(TransportNetwork.GROUND), PAVEMENT_Y, street_out(p, x)), 1.0 if dx >= 0 else -1.0)
			return Vector3(wx, floor_surface_y(p.floor), 1.0 if dx >= 0 else -1.0)
		Person.State.ON_STAIRS:
			if leg == null:
				return null
			var w := stairs_walk_view(p)
			var at: Vector2 = w[0]
			return Vector3(at.x, at.y, w[1])
		Person.State.WAITING:
			# Their place in the queue (see queue_places), on the side for their direction.
			return _queue_view(p, float(queue_slot))
	return null


## How far out from the lift centre the easing towards the doors starts (three queue places).
const APPROACH_PX := 3.0 * QUEUE_START


## Someone walking to a lift (the simulation ends their walk at the lift centre) is drawn arriving
## at the door edge on their own queue side instead (review 7980106966): over the last
## APPROACH_PX their drawn position is mapped linearly onto the door edge, crossing in front of
## the doors if they come from the other side. Continuous, and exact further out.
static func _lift_approach(wx: float, lift_wx: float, side: float) -> float:
	var u := wx - lift_wx
	if absf(u) >= APPROACH_PX:
		return wx
	var a := signf(u) if u != 0.0 else side
	var target := side * QUEUE_START
	return lift_wx + a * APPROACH_PX + (u - a * APPROACH_PX) * (1.0 - target / (a * APPROACH_PX))


## People going up queue left of the doors, people going down right of them (P2 review
## 7980106966: a stable side per person, so nobody swaps sides when the queue moves on).
static func queue_side(direction: int) -> float:
	return -1.0 if direction >= 0 else 1.0


## World pixels a person walks per tick.
## ST2: where someone is drawn on a stair flight, `up` of the way (0..1) from the lower floor to
## the upper one. The simulation's landing points lie a little inside the drawn flight, so the path
## runs from the lower landing point (lower_x, lo_y) to the foot of the flight, up the treads to
## its top, and on to the upper landing point (upper_x, hi_y), at an even pace along its length:
## both ends meet the floor exactly. Without a drawn flight (flight.y <= flight.x): a straight line.
static func stairs_path_point(lower_x: float, upper_x: float, flight: Vector2, lo_y: float, hi_y: float, up: float) -> Vector2:
	var a := Vector2(lower_x, lo_y)
	var d := Vector2(upper_x, hi_y)
	up = clampf(up, 0.0, 1.0)
	if flight.y <= flight.x:
		return a.lerp(d, up)
	var pts: Array[Vector2] = [a, Vector2(flight.x, lo_y), Vector2(flight.y, hi_y), d]
	var lens: Array[float] = []
	var total := 0.0
	for i in 3:
		lens.append(pts[i].distance_to(pts[i + 1]))
		total += lens[i]
	var want := up * total
	for i in 3:
		if want <= lens[i] or i == 2:
			return pts[i].lerp(pts[i + 1], clampf(want / lens[i], 0.0, 1.0) if lens[i] > 0.0 else 1.0)
		want -= lens[i]
	return d


## Stair walking (31 December 2026): someone on the stairs, `k` (0..1) of the way through their
## climb, going up or down: [feet (world), facing (+1 right / -1 left), walk-cycle distance]. The
## feet follow stairs_path_point. Each part of the path is walked facing the way the feet go (the
## path first runs back from the landing point to the foot of the flight, or ends that way going
## down). The cycle distance is what the ordinary walk reads as x * facing: it advances by the
## length walked along the path, in every direction and below ground, so feet never slide; it is
## lined up (by at most half a stride, spread along the climb) with the floor walk at both ends,
## so stepping on and off the stairs keeps the step.
static func stairs_walk(lower_x: float, upper_x: float, flight: Vector2, lo_y: float, hi_y: float, k: float,
		going_up: bool, stride: float) -> Array:
	var pts: Array[Vector2] = [Vector2(lower_x, lo_y)]
	if flight.y > flight.x:
		pts.append(Vector2(flight.x, lo_y))
		pts.append(Vector2(flight.y, hi_y))
	pts.append(Vector2(upper_x, hi_y))
	if not going_up:
		pts.reverse()
	var lens: Array[float] = []
	var dirs: Array[float] = []
	var total := 0.0
	for i in pts.size() - 1:
		lens.append(pts[i].distance_to(pts[i + 1]))
		dirs.append(signf(pts[i + 1].x - pts[i].x) if lens[i] > 0.0 else 0.0)
		total += lens[i]
	var overall := signf(pts[-1].x - pts[0].x)
	# Facing per part: the way the feet go. A part shorter than half a stride (a step back between a
	# landing point and the end of the flight) or with no sideways movement keeps the facing of the
	# nearest longer part, so nobody turns round for a frame or two.
	var face: Array[float] = []
	for i in dirs.size():
		face.append(dirs[i] if lens[i] >= stride / 2.0 else 0.0)
	var fixed := face.duplicate()
	for i in face.size():
		if fixed[i] != 0.0:
			continue
		for d in range(1, face.size()):
			if i - d >= 0 and fixed[i - d] != 0.0:
				face[i] = fixed[i - d]
				break
			if i + d < face.size() and fixed[i + d] != 0.0:
				face[i] = fixed[i + d]
				break
		if face[i] == 0.0:
			face[i] = overall if overall != 0.0 else 1.0
	# Cycle change per part: its length when walked the way they face (and on the flight), minus it
	# on a flat step back (feet planted, a small step backwards).
	var sgn: Array[float] = []
	var net := 0.0
	for i in lens.size():
		var flat := absf(pts[i + 1].y - pts[i].y) < 1e-6
		sgn.append(-1.0 if flat and dirs[i] != 0.0 and dirs[i] != face[i] else 1.0)
		net += sgn[i] * lens[i]
	var want := clampf(k, 0.0, 1.0) * total
	var seg := lens.size() - 1
	var into := lens[seg]
	var acc := 0.0
	var walked := 0.0
	for i in lens.size():
		if want <= acc + lens[i] or i == lens.size() - 1:
			seg = i
			into = want - acc
			break
		acc += lens[i]
		walked += sgn[i] * lens[i]
	walked += sgn[seg] * into
	var at := pts[seg].lerp(pts[seg + 1], clampf(into / lens[seg], 0.0, 1.0) if lens[seg] > 0.0 else 1.0)
	var start := pts[0].x * face[0]
	if total <= 0.0 or stride <= 0.0:
		return [at, face[seg], start]
	var finish := pts[-1].x * face[-1]
	var gap := fposmod(finish - start - net + stride / 2.0, stride) - stride / 2.0
	return [at, face[seg], start + walked + gap * want / total]


## stairs_walk for a person on the stairs now (at the paint's alpha); the stride of their figure
## lines the cycle up with the ordinary walk (the Classic figure uses the same distance).
func stairs_walk_view(p: Person) -> Array:
	var leg := p.current_leg()
	var k := 1.0 - clampf((p.timer - alpha) / TransportNetwork.STAIR_TICKS_PER_FLOOR, 0.0, 1.0)
	var lo := mini(p.floor, leg.to_floor)
	var going_up := leg.to_floor > p.floor
	var flight := TransportArt.stairs_flight_x(state.get_room(leg.link_id))
	var lower_x := x_to_world(p.x if going_up else leg.x)
	var upper_x := x_to_world(leg.x if going_up else p.x)
	var sheet := founder_sprites if p.kind == Person.Kind.FOUNDER and founder_sprites != null else sprites
	var stride := sheet.stride_px(look(p).height) if sheet != null else STAIR_CLASSIC_STRIDE
	return stairs_walk(lower_x, upper_x, flight, floor_surface_y(lo), floor_surface_y(lo + 1), k, going_up, stride)


## The Classic figure's leg swing repeats every 2π / 0.33 px of walking (its phase is x * 0.33).
const STAIR_CLASSIC_STRIDE := TAU / 0.33


## ST2: the feet of someone out on the street: on the pavement, a little in front of the building
## line (the ground is at y 0; a lobby floor, where they step out from, at floor_surface_y(0)).
const PAVEMENT_Y := 3.0
## ST2: how far from an entrance (x units) they take to step down onto the pavement, or up into the
## lobby at the other end.
const STREET_STEP_UNITS := 8.0
## ST2: the start entrance of each person on a street leg, remembered while they are out there, so a
## re-plan from the pavement (any tower change re-plans everyone on the move) keeps the picture.
var _street_from: Dictionary[int, int] = {}
## ST2: the sky's daylight now (0 night .. 1 day), set by TowerView with the rest of the lighting.
var sky_daylight: float = 1.0


## ST2: out on the street people take the sky's light: as bright as anyone by day, dimmer at night.
static func street_shade(daylight: float) -> float:
	return lerpf(0.62, 1.0, clampf(daylight, 0.0, 1.0))


## ST2: how far out of the buildings someone on a street leg is, at x (units, between ticks): 0 at an
## entrance (on the lobby floor), 1 on the pavement, in between over STREET_STEP_UNITS. The start
## entrance is where their last leg ended; after a re-plan from the pavement, the remembered one, or
## (a freshly loaded game) the nearest entrance behind them on the stretch of ground floor they are
## in front of. Over open ground: 1.
func street_out(p: Person, x: float) -> float:
	var leg := p.current_leg()
	var to_end := absf(float(leg.x) - x)
	var from_start := INF
	if p.leg_index > 0:
		_street_from[p.id] = p.legs[p.leg_index - 1].x
	if _street_from.has(p.id):
		from_start = absf(x - float(_street_from[p.id]))
	elif sim.network.is_walkable(TransportNetwork.GROUND, roundi(x)):
		var seg := sim.network.segment_of(TransportNetwork.GROUND, roundi(x))
		var dir := signf(float(leg.x) - x)
		for d: int in sim.network.door_xs():
			if (float(d) - x) * dir <= 0.0 and sim.network.segment_of(TransportNetwork.GROUND, d) == seg:
				from_start = minf(from_start, absf(x - float(d)))
	return clampf(minf(to_end, from_start) / STREET_STEP_UNITS, 0.0, 1.0)


const WALK_PX_PER_TICK := WorldGrid.BAY_W * TransportNetwork.WALK_UNITS_PER_TICK / TransportNetwork.X_UNITS_PER_BAY


## Transfer progress 0..1 of a car's current crossing (frozen while paused).
func crossing_progress(car: LiftCar) -> float:
	return clampf((LiftCar.TRANSFER_TICKS - car.step + alpha) / LiftCar.TRANSFER_TICKS, 0.0, 1.0)


## Continuous queue places (review 7980106966, finding 3), person id -> place (a float, 0 = the
## front of their side). Each direction keeps its own line in queue order; while a boarder is
## crossing, the people behind them on that side move up one place over the transfer instead of
## jumping. Only queues of cars that match their shaft (not mid-edit).
func queue_places() -> Dictionary:
	var out: Dictionary = {}
	var caps: Dictionary[Vector3i, int] = {}
	_cap_of.clear()
	_queue_of.clear()
	for lid: int in sim.cars:
		var car := sim.cars[lid]
		var r := state.get_room(lid)
		if r == null or car.bottom != r.floor_index or car.top != r.top_floor():
			continue
		var shuffling := 0 # direction of a boarder crossing now (their side moves up), else 0
		if car.step > 0 and car.crossing > 0 and car.passengers.has(car.crossing):
			var b: Person = sim.people.get(car.crossing)
			if b != null:
				shuffling = 1 if car.stop_dir >= 0 else -1
		var k := crossing_progress(car)
		for f: int in car.waiting:
			var n_up := 0
			var n_down := 0
			for pid: int in car.waiting[f]:
				var p: Person = sim.people.get(pid)
				if p == null:
					continue
				var d := p.lift_direction()
				var i := n_up if d >= 0 else n_down
				if d >= 0:
					n_up += 1
				else:
					n_down += 1
				var place := float(i)
				if shuffling != 0 and f == car.floor_index() and (d >= 0) == (shuffling > 0):
					place += 1.0 - k
				out[pid] = place
				var side := queue_side(d)
				var key := Vector3i(lid, f, int(side))
				if not caps.has(key):
					caps[key] = queue_cap(r, f, side)
				_cap_of[pid] = caps[key]
				_queue_of[pid] = key
	return out


## Kept clear between the last queue place and the cap's limit (half a figure).
const QUEUE_EDGE_MARGIN := 4.0
## Each waiting person's cap and queue (lift id, floor, side), from the last queue_places().
var _cap_of: Dictionary[int, int] = {}
var _queue_of: Dictionary[int, Vector3i] = {}
var _last_places: Dictionary = {}


## U4 §7: how many places the queue on `side` (-1: left, people going up; 1: right, going down)
## of lift `r` on floor `f` may draw: up to half the way to the nearest other core serving that
## floor on that side, and no further than what is built on the floor. Places start QUEUE_START
## from the lift centre, QUEUE_GAP apart.
func queue_cap(r: RoomInstance, f: int, side: float) -> int:
	var cx := x_to_world(TransportNetwork.lift_x(r))
	var limit := INF
	for o: RoomInstance in state.rooms():
		if o.id == r.id or o.floor_index > f or o.top_floor() < f:
			continue
		var t := state.rules.get_type(o.type_id)
		if t == null or not t.is_lift():
			continue
		var d := (x_to_world(TransportNetwork.lift_x(o)) - cx) * side
		if d > 0.0:
			limit = minf(limit, d * 0.5)
	var b := r.bay if side < 0.0 else r.end_bay() - 1
	var step := -1 if side < 0.0 else 1
	while true:
		var nb := b + step
		if nb < 0 or nb >= state.rules.plot_width or (state.base_at(nb, f) == null and state.shaft_at(nb, f) == null):
			break
		b = nb
	var edge := float(b if side < 0.0 else b + 1) * WorldGrid.BAY_W
	limit = minf(limit, absf(edge - cx))
	return maxi(0, floori((limit - QUEUE_EDGE_MARGIN - QUEUE_START) / QUEUE_GAP) + 1)


## People beyond their queue's cap, counted per queue: Vector3i(lift id, floor, side) -> N. Each
## is shown as "+N" at the end of that line.
func queue_overflow() -> Dictionary:
	return _overflow_of(queue_places())


func _overflow_of(places: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for pid: int in places:
		if (places[pid] as float) >= _cap_of.get(pid, 1 << 30):
			var key: Vector3i = _queue_of[pid]
			out[key] = int(out.get(key, 0)) + 1
	return out


## Painters (P2-DESIGN 7.2), exactly one per person: queue (back lane, drawn first), crossing
## (a boarder between the queue and their car slot), walkers and climbers (front lane). Riders
## are drawn by the car painter; people in rooms or away are not drawn.
func _paint_people(rec: ArtMesh, view: Rect2, detail: bool) -> void:
	for e: Array in _layout_entries(view):
		var p: Person = sim.people[e[0]]
		var sit: float = e[5] if e.size() > 5 else 0.0
		var seat_h: float = e[6] if e.size() > 6 else 0.0
		var lying: Variant = e[7] if e.size() > 7 else null
		var typing: bool = e[8] if e.size() > 8 else false
		var depth: Array = e.slice(9) if e.size() > 9 else []
		var target := rec
		if not depth.is_empty() and int(depth[0]) < InteriorDepth.SLICE_WALK and _slice_recs.size() == 2:
			target = _slice_recs[int(depth[0])]
		if _paint_one(target, view, p, e[1], e[2], e[3], detail, e[4], sit, seat_h, lying, typing, depth) and p.state == Person.State.IN_ROOM:
			drawn_in_rooms += 1


## "+N" over the end of every capped queue: the people waiting there who are not drawn (U4 §7).
var overflow_total: int = 0


func _paint_queue_counts(rec: ArtMesh, view: Rect2, zoom: float) -> void:
	overflow_total = 0
	var over := _overflow_of(_last_places) # the places the people painter just used
	for key: Vector3i in over:
		var r := state.get_room(key.x)
		if r == null:
			continue
		var cap: int = queue_cap(r, key.y, float(key.z))
		var off := QUEUE_START + maxf(cap - 1, 0) * QUEUE_GAP
		var at := Vector2(x_to_world(TransportNetwork.lift_x(r)) + key.z * off, floor_surface_y(key.y) - 52.0) # clears the tallest head
		if not view.has_point(at):
			continue
		overflow_total += int(over[key])
		_paint_count(rec, at, int(over[key]), zoom, false, true)


## Below DETAIL_ZOOM (figures are simple shapes, or not drawn): an exact "N inside" count on every
## room with anyone in it (the P2 car badge rule), the
## same number as the inspector's "Inside now" (TowerSim.inside_count).
func _paint_inside_badges(rec: ArtMesh, view: Rect2, zoom: float) -> void:
	var rooms: Array = sim.spot_holders().keys()
	if sim.founder_standing_in() > 0 and not rooms.has(sim.founder_standing_in()):
		rooms.append(sim.founder_standing_in()) # M1: he is inside, though he holds no spot
	for rid: int in rooms:
		var n := sim.inside_count(rid)
		var r := state.get_room(rid)
		if r == null or n <= 0:
			continue
		var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width)
		if not rect.intersects(view):
			continue
		inside_badge_total += n
		_paint_count(rec, rect.get_center() + Vector2(0, WorldGrid.FLOOR_H * 0.12), n, zoom, false)


# --- in rooms (P3.1) --------------------------------------------------------------------------

## Seconds (ticks) to sit down or stand up once at the spot.
const SIT_TICKS := 1.0
## 2.5D interiors: how a resting person is drawn (room_view's depth entry).
const POSE_MODE_NORMAL := 0
const POSE_MODE_BACK := 1 # a café counter customer, seen from behind on their stool
const POSE_MODE_REST := 2 # hands resting on a café table


## Where someone in their room is drawn: [feet, facing, moving, shade, sit, seat height, lying,
## typing], or null. `lying` is null or [head (world), length, cover colour] once they lie down;
## `typing` is true while seated at work.
## P3.1: they walk between the room's door point (where trips start and end) and their place,
## timed from `room_since` (coming in) and `next_tick` (setting off), so arriving and leaving are
## continuous with walking in the corridor; `room_since` -1 means already in place.
## RL1: in a flat or office their place follows RoomActivity; when one activity ends they stand
## up, walk to the next place (starting exactly at the activity's start) and settle there, so the
## picture is continuous at any speed and the same after reloading.
func room_view(p: Person) -> Variant:
	if p.state == Person.State.IN_ROOM and p.spot < 0 and p.kind == Person.Kind.FOUNDER:
		return _founder_standing(p)
	if p.state != Person.State.IN_ROOM or p.spot < 0:
		return null
	if room_view_probe.is_valid():
		room_view_probe.call()
	# L1: a worker at lunch is in the café (a guest's spot there), not at their own desk.
	var place_id := sim.place_of(p)
	var room := state.get_room(place_id)
	if room == null:
		return null
	var seg: RoomActivity.Segment = _segment_at(p, sim.now(), room) if _has_activity(p, room) else null
	var act := seg.act if seg != null else -1
	var place := _place_world(place_id, act, p.spot)
	if place.is_empty():
		return null
	var now := float(sim.now()) + alpha
	var door := Vector2(x_to_world(p.x), floor_surface_y(p.floor))
	var target: Vector2 = place[0]
	# Where the walk to this place starts, and when.
	var origin := door
	var origin_shade := 1.0
	var origin_z := 0.0
	var target_z: float = place[8] if place.size() > 8 else 0.0
	# TI1: true when the walk to this place began from standing at a previous place.
	var from_place := false
	var t0 := -INF if p.room_since < 0 else float(p.room_since)
	# Once the walk from the previous place is surely over (longer ago than crossing the room and
	# sitting or lying down, or than the settle plus two TI3 turns), where it began no longer changes
	# anything drawn: skip looking it up.
	var walked := seg != null and now - float(seg.start) > float(room.width * WorldGrid.BAY_W) / WALK_PX_PER_TICK \
			+ maxf(SIT_TICKS + LIE_TICKS, _turn_hold_ticks(p)) + 4.0
	if walked and (p.room_since < 0 or p.room_since <= seg.start):
		origin = target
		origin_shade = float(place[3])
		origin_z = target_z
		t0 = float(seg.start)
	elif seg != null and (p.room_since < 0 or p.room_since <= seg.start):
		var prev: RoomActivity.Segment = _segment_at(p, seg.start - 1, room)
		var pp := _place_world(place_id, prev.act if prev != null else act, p.spot)
		if not pp.is_empty():
			origin = pp[0]
			origin_shade = pp[3]
			origin_z = pp[8] if pp.size() > 8 else 0.0
			t0 = float(seg.start)
			from_place = true
			# Came in only just before this activity began: start from where they then were.
			if p.room_since >= 0 and float(seg.start - p.room_since) < door.distance_to(origin) / WALK_PX_PER_TICK + 2.0:
				origin = door.lerp(origin, clampf(float(seg.start - p.room_since) * WALK_PX_PER_TICK / maxf(door.distance_to(origin), 0.001), 0.0, 1.0))
				origin_shade = lerpf(1.0, origin_shade, 0.5)
				origin_z = 0.0
				from_place = false
	var full := origin.distance_to(target)
	var k_in := clampf((now - t0) * WALK_PX_PER_TICK / full, 0.0, 1.0) if full > 0.0 else 1.0
	var at := origin.lerp(target, k_in)
	var shade := lerpf(origin_shade, float(place[3]), k_in)
	# Settled time: since arriving, until standing up for the next place or for leaving.
	var rest := now - (t0 + full / WALK_PX_PER_TICK)
	if seg != null and float(seg.stop) - now < SIT_TICKS + LIE_TICKS + 2.0:
		var nxt: RoomActivity.Segment = _segment_at(p, seg.stop, room)
		if nxt != null and nxt.act != act:
			var np := _place_world(place_id, nxt.act, p.spot)
			if np.is_empty() or (np[0] as Vector2) != target or int(np[4]) != int(place[4]):
				rest = minf(rest, float(seg.stop) - now)
	# L1: a wake-up that keeps them here (a lunch decision, a desk lunch ending) is no departure.
	var until_out := INF if p.next_tick < 0 or sim.stays_at_wake(p) else float(p.next_tick) - now
	if until_out < INF:
		rest = minf(rest, until_out - door.distance_to(target) / WALK_PX_PER_TICK)
	# Setting off: from where they are to the door.
	var out_d := door.distance_to(at)
	var k_out := clampf(until_out * WALK_PX_PER_TICK / out_d, 0.0, 1.0) if out_d > 0.0 and until_out < INF else 1.0
	var foot := door.lerp(at, k_out)
	shade = lerpf(1.0, shade, k_out)
	var moving := k_in < 1.0 or k_out < 1.0
	if k_out < 1.0:
		# Setting off towards the door, then walking on into the corridor in the ordinary step.
		_motion[p.id] = [(1.0 - k_out) * out_d, k_out * out_d, k_in >= 1.0, false, INF]
	elif k_in < 1.0:
		# Arriving at their place: from standing at a previous place, or walking in from the door.
		_motion[p.id] = [k_in * full if from_place else INF, (1.0 - k_in) * full, from_place, true, full]
	var facing: float = place[1]
	if k_out < 1.0:
		facing = 1.0 if door.x >= at.x else -1.0
	elif k_in < 1.0 and full > 0.0:
		facing = 1.0 if target.x >= origin.x else -1.0
	elif full > 0.0 and rest >= 0.0 and float(place[2]) <= 0.0 and _sheet_of(p) != null and _sheet_of(p).has_settle():
		# Just arrived on foot at a standing place: settle into standing, still facing the way they walked.
		var walk_facing := 1.0 if target.x >= origin.x else -1.0
		var sc := _settle_cell(p, foot, walk_facing, rest * WALK_PX_PER_TICK, full, from_place, _sheet_of(p))
		if sc >= 0:
			_settle[p.id] = sc
			facing = walk_facing
	if not moving and float(place[2]) <= 0.0 and int(place[4]) != RoomActivity.POSE_LIE:
		var tf: Variant = _room_turn(p, room, seg, act, place, door, at, origin, target, full, from_place, now, t0, until_out)
		if tf != null:
			facing = tf
	var seat_h: float = place[2]
	var sit := clampf(rest / SIT_TICKS, 0.0, 1.0) if seat_h > 0.0 and not moving else 0.0
	var lying: Variant = null
	if int(place[4]) == RoomActivity.POSE_LIE and not moving and rest >= SIT_TICKS + LIE_TICKS:
		lying = [place[5], place[6], place[7]]
	var typing := act == RoomActivity.DESK and sit >= 1.0
	if place.size() <= 8:
		return [foot, facing, moving, shade, sit, seat_h, lying, typing]
	# 2.5D interiors: step into (or out of) the row at the ends of the walk, drawn from the row's depth; seated and
	# lying people go in their row's slice, everyone moving stays on the walk line's (frontmost) band.
	var z := target_z
	if moving:
		z = _z_along(origin_z, target_z, k_in * full, full)
		if k_out < 1.0:
			z *= clampf(1.0 - (1.0 - k_out) * out_d / InteriorDepth.STEP_PX, 0.0, 1.0)
	var off := Vector2(depth_shear * z, -InteriorDepth.RISE * z)
	if lying != null:
		var lie: Array = lying
		lying = [(lie[0] as Vector2) + off, lie[1], lie[2]]
	var sl := InteriorDepth.SLICE_WALK if moving else InteriorDepth.slice_of(room.type_id, z)
	return [foot + off, facing, moving, shade, sit, seat_h, lying, typing, sl, place[9], place[10], z, place[11]]


## TI3: how long after arriving the room drawing still needs where the walk began: the settle and the turn
## after walking in, plus one more turn, so a turn before setting off never appears part-way through (0 without
## a turn).
func _turn_hold_ticks(p: Person) -> float:
	var sheet := _sheet_of(p)
	if sheet == null or not sheet.has_turn():
		return 0.0
	var settle := sheet.settle_px(look(p).height) / WALK_PX_PER_TICK if sheet.has_settle() else 0.0
	return settle + 2.0 * sheet.turn_seconds() * PIVOT_TICKS_PER_SECOND


## TI3 (look approved by Shano, 1 January 2027; docs/B4-TI3-SOURCE-REVIEW.md §6): a standing person at their
## place turns round on the spot with their set's authored 180-degree turn, played at its real pace at 1x
## (PIVOT_TICKS_PER_SECOND), instead of flipping in one frame:
##   (a) before setting off the other way: for the door, or for their next place; the turn ends the moment their
##       walk begins (the set-off is known in advance: next_tick, or the activity's end);
##   (b) after walking in when their place faces the other way: once the settle is over (only when their walk
##       ended standing: the stop and settle played).
## Only when the whole turn fits in the time they stand there (else today's instant change); only their own set's
## turn (the founder's set has none yet, so he never turns with the generic one). Drawing only: reads the
## simulation. Fills `_turn` and returns the facing to draw during the turn (the way they faced before it), or null.
func _room_turn(p: Person, room: RoomInstance, seg: RoomActivity.Segment, act: int, place: Array, door: Vector2,
		at: Vector2, origin: Vector2, target: Vector2, full: float, from_place: bool, now: float, t0: float,
		until_out: float) -> Variant:
	var sheet := _sheet_of(p)
	if sheet == null or not sheet.has_turn():
		return null
	var T := sheet.turn_seconds() * PIVOT_TICKS_PER_SECOND
	var stand_facing: float = place[1]
	# When their next walk begins, and which way (the earlier of leaving for the door and moving to the next place).
	var next_in := INF
	var next_dir := 0.0
	if until_out < INF and absf(door.x - at.x) > 0.01:
		next_in = until_out - door.distance_to(at) / WALK_PX_PER_TICK
		next_dir = signf(door.x - at.x)
	if seg != null and float(seg.stop) - now <= 2.0 * T + 1.0 and float(seg.stop) - now < next_in:
		var nxt: RoomActivity.Segment = _segment_at(p, seg.stop, room)
		if nxt != null and nxt.act != act:
			var np := _place_world(sim.place_of(p), nxt.act, p.spot)
			if not np.is_empty() and absf((np[0] as Vector2).x - target.x) > 0.01:
				next_in = float(seg.stop) - now
				next_dir = signf((np[0] as Vector2).x - target.x)
	# How long they have stood here, and how long the settle after walking in lasts (only when it played).
	var arr_rest := INF if t0 == -INF else now - (t0 + full / WALK_PX_PER_TICK)
	var walked_in := full > 0.0 and arr_rest < INF
	var walk_facing := 1.0 if target.x >= origin.x else -1.0
	var settle_t := 0.0
	if walked_in and sheet.has_settle() and _settle_cell(p, at, walk_facing, 0.0, full, from_place, sheet) >= 0:
		settle_t = sheet.settle_px(look(p).height) / WALK_PX_PER_TICK
	# (b) only after a walk that ended standing (its stop and settle played); else today's instant change
	var b_turn := walked_in and settle_t > 0.0 and walk_facing != stand_facing and settle_t + T - arr_rest <= next_in + 1e-6 \
			and arr_rest - settle_t + next_in >= T - 1e-6
	# (b) after walking in
	if b_turn and arr_rest >= settle_t and arr_rest < settle_t + T:
		var cb := sheet.turn_cell((arr_rest - settle_t) / PIVOT_TICKS_PER_SECOND)
		if cb >= 0:
			_turn[p.id] = cb
			return walk_facing
	# (a) before setting off the other way
	if next_dir != 0.0 and next_dir != stand_facing and next_in > 0.0 and next_in <= T:
		var begun := arr_rest - (T - next_in) # how long they had stood when the turn began
		var after := settle_t + (T if b_turn else 0.0) if walked_in else 0.0
		if begun >= after - 1e-6:
			var ca := sheet.turn_cell((T - next_in) / PIVOT_TICKS_PER_SECOND)
			if ca >= 0:
				_turn[p.id] = ca
				return stand_facing
	return null


## M1: the founder in an office, flat or lobby (no spot): standing at his point (where his trip
## ended), facing into the room, in the same frame he walks in with.
## M3: at his desk in his Manager's Office (his trip ends at the chair) he sits down and types in
## the Classic style; with his own sprite set he stands at the desk (no seated pose yet, B4).
func _founder_standing(p: Person) -> Variant:
	var room := state.get_room(p.room_id)
	if room == null:
		return null
	var foot := Vector2(x_to_world(p.x), floor_surface_y(p.floor))
	_founder_walk["standing"] = true
	_founder_walk["stand_x"] = foot.x
	var settle := _founder_settle(p, foot)
	var o := sim.founder_outing()
	if o != null and o.task == Outing.Task.OFFICE and o.room_id == room.id and room.type_id == "manager_office" \
			and p.x == FounderDay.manager_desk_x(room):
		var seat: Array = RoomArt.manager_seat(Vector2(room.width * WorldGrid.BAY_W, WorldGrid.FLOOR_H))
		if founder_uses_sprites():
			return [foot, settle[1] if not settle.is_empty() else seat[1], false, 1.0, 0.0, 0.0, null, false]
		var since := float(p.room_since) if p.room_since >= 0 else -INF
		var rest := float(sim.now()) + alpha - since
		var until_out := INF if p.next_tick < 0 else float(p.next_tick) - (float(sim.now()) + alpha)
		var sit := clampf(minf(rest, until_out) / SIT_TICKS, 0.0, 1.0)
		if depth_on():
			# 2.5D interiors: behind his desk, in his row, hands on the desk top.
			var z := InteriorDepth.MANAGER_Z * sit
			return [foot + Vector2(depth_shear * z, -InteriorDepth.RISE * z), seat[1], false, 1.0 - 0.004 * z, sit, RoomArt.OFFICE_SEAT_H, null,
					sit >= 1.0, InteriorDepth.slice_of("manager_office", z), FurnitureAnchors.MANAGER_DESK_TOP, POSE_MODE_NORMAL, z, {}]
		return [foot, seat[1], false, 1.0, sit, RoomArt.OFFICE_SEAT_H, null, sit >= 1.0]
	var centre := WorldGrid.room_rect(room.bay, room.floor_index, room.width).get_center().x
	var facing := 1.0 if centre >= foot.x else -1.0
	if not settle.is_empty():
		facing = settle[1] # settling into standing, still facing the way he walked
	return [foot, facing, false, 1.0, 0.0, 0.0, null, false]


## TI1-F: [settle cell, facing] while the founder settles into standing at his point after a walk
## that played his stop take, else []. From his own set only, and only when it has a settle.
func _founder_settle(p: Person, foot: Vector2) -> Array:
	var arr: Array = _founder_walk.get("arrive", [])
	if arr.is_empty() or founder_sprites == null or not founder_sprites.has_settle() or p.room_since < 0 \
			or p.room_since < int(arr[3]):
		return []
	var rest := float(sim.now()) + alpha - float(p.room_since)
	if rest < 0.0:
		return []
	var sc := _settle_cell(p, foot, float(arr[0]), rest * WALK_PX_PER_TICK, float(arr[1]), bool(arr[2]), founder_sprites)
	if sc < 0:
		return []
	_settle[p.id] = sc
	return [sc, float(arr[0])]


## The sprite set a person is drawn with: the founder's own set (null without one), else the generic.
## TI2: advances every queue head's and boarder's turn to time `t` (ticks) and fills `_pivot`. The turn
## to the doors starts once a head has stood at the front for the settle's time. With the set's real
## duration (TI2 timing, Shano's beta 9 playtest) it plays at the motion's real pace at 1x
## (PIVOT_TICKS_PER_SECOND), else at walking pace. The turn back starts as their car arrives: when the
## car's own state shows it will open at their floor within the time the turn back needs
## (_doors_open_eta), or at the latest when its doors begin to open, and it is paced to be round by the
## time the doors are open (never longer than the real pace). If the car leaves without them they turn
## to the doors again from where they were (no jump). Only sets with a pivot. Reads the simulation only.
const PIVOT_TICKS_PER_SECOND := 30.0 # = SimClock.GAME_SECONDS_PER_REAL_SECOND at 1x


func _update_pivots(heads: Dictionary, boarders: Dictionary, t: float) -> void:
	if _pivot_sim != sim:
		_pivot_sim = sim
		_pivot_turn.clear()
		_pivot_still.clear()
	for pid: int in _pivot_still.keys():
		if not heads.has(pid):
			_pivot_still.erase(pid)
	for pid: int in _pivot_turn.keys():
		if not heads.has(pid) and not boarders.has(pid):
			_pivot_turn.erase(pid)
	for pid: int in heads:
		if not _pivot_still.has(pid):
			_pivot_still[pid] = t
	for pid: int in heads.keys() + boarders.keys():
		var p: Person = sim.people[pid]
		var sheet := _sheet_of(p)
		if sheet == null or not sheet.has_pivot():
			continue
		var h := look(p).height
		var t_fwd := maxf(1.0, sheet.pivot_px(h) / WALK_PX_PER_TICK)
		if sheet.pivot_seconds() > 0.0:
			t_fwd = maxf(1.0, sheet.pivot_seconds() * PIVOT_TICKS_PER_SECOND)
		# (doors are first seen opening one tick after they start; finish a tick before the step ends)
		var t_late := minf(t_fwd, float(LiftCar.DOOR_TICKS + LiftCar.TRANSFER_TICKS - 2))
		var m: Array = _pivot_turn.get(pid, [])
		var a_now := _pivot_angle(m, t) if not m.is_empty() else 0.0
		var eta := INF
		var opening := boarders.has(pid) or _doors_opening_for(p)
		if not opening:
			# (a turning-back head keeps turning back while its car is still on its way: no flicker)
			var horizon := t_fwd * (2.0 if not m.is_empty() and float(m[2]) < 0.0 else 1.0)
			eta = _doors_open_eta(p, horizon)
		var want := 1.0
		if opening:
			want = -1.0
		elif eta <= a_now * t_fwd + 0.5 or (not m.is_empty() and float(m[2]) < 0.0 and eta < INF):
			want = -1.0
		if m.is_empty():
			if want < 0.0 or eta < t_fwd:
				continue # (never turned, or no time to turn and wait: nothing to turn back)
			m = [0.0, float(_pivot_still[pid]) + sheet.settle_px(h) / WALK_PX_PER_TICK, 1.0, t_fwd]
		elif float(m[2]) != want:
			var a := a_now
			var dur := t_fwd
			if want < 0.0:
				# round by the time the doors are open: at the real pace if there is time, else faster
				var left := eta if eta < INF else t_late
				dur = minf(t_fwd, maxf(1.0, left) / maxf(a, 1e-3))
			m = [a, t, want, dur]
		_pivot_turn[pid] = m
		var ang := _pivot_angle(m, t)
		if ang > 0.0:
			_pivot[pid] = sheet.pivot_cell(ang * sheet.pivot_px(h), h)


## TI2: the turn's angle (0 profile .. 1 facing the doors) at `t` for a remembered turn
## [angle at t0, t0, +1 to the doors / -1 back, ticks a full turn takes in that direction].
static func _pivot_angle(m: Array, t: float) -> float:
	var d := maxf(t - float(m[1]), 0.0)
	if float(m[2]) > 0.0:
		return clampf(float(m[0]) + d / float(m[3]), 0.0, 1.0)
	return clampf(float(m[0]) - d / float(m[3]), 0.0, 1.0)


## TI2 timing: ticks until the car of `p`'s queue has its doors open at their floor for their
## direction, predicted by the car's own rules (LiftCar.ticks_until_open_for), or INF when that is not
## certain within `horizon` ticks.
func _doors_open_eta(p: Person, horizon: float) -> float:
	if not _queue_of.has(p.id):
		return INF
	var key: Vector3i = _queue_of[p.id]
	var car: LiftCar = sim.cars.get(key.x)
	if car == null:
		return INF
	var eta := car.ticks_until_open_for(sim.people, key.y, p.lift_direction(), int(ceil(horizon)))
	return float(eta) if eta >= 0 else INF


## TI2: whether the car of the queue `p` stands in is opening its doors at their floor, or has them open
## and is going their way (they will step in): the moment to turn back to the doors' side.
func _doors_opening_for(p: Person) -> bool:
	if not _queue_of.has(p.id):
		return false
	var key: Vector3i = _queue_of[p.id]
	var car: LiftCar = sim.cars.get(key.x)
	if car == null or not car.at_floor() or car.floor_index() != key.y:
		return false
	if car.door == LiftCar.Door.OPENING:
		return true
	return car.door == LiftCar.Door.OPEN and car.stop_dir == p.lift_direction()


func _sheet_of(p: Person) -> SpritePeople:
	return founder_sprites if p.kind == Person.Kind.FOUNDER else sprites


## M3: whether Shano is drawn with his own sprite set (otherwise the Classic figure).
func founder_uses_sprites() -> bool:
	return sprites != null and founder_sprites != null


## Seconds to lie down once seated on the bed (and to sit up before getting up).
const LIE_TICKS := 2.0


## Whether RoomActivity schedules this person here (residents at home, staff at work).
static func _has_activity(p: Person, r: RoomInstance) -> bool:
	return (r.type_id == "apartment" and p.kind == Person.Kind.RESIDENT) or (r.type_id == "office" and p.kind == Person.Kind.WORKER)


func _segment_at(p: Person, tick: int, r: RoomInstance = null) -> RoomActivity.Segment:
	if r == null:
		r = state.get_room(p.room_id)
	if r == null:
		return null
	if r.type_id == "office":
		return RoomActivity.worker(p.id, p.spot, tick)
	return RoomActivity.resident(p.id, p.spot, tick, RoomActivity.is_studio(state, r))

## Queue figures stand in a back lane: this much higher on screen and slightly shaded.
const QUEUE_LANE_RISE := 2.0
const QUEUE_SHADE := 0.86


## `depth` (2.5D interiors, from room_view): [slice, hand surface, pose mode, depth, bed cover]; empty in Classic.
func _paint_one(rec: ArtMesh, view: Rect2, p: Person, foot: Vector2, facing: float, moving: bool,
		detail: bool, shade: float, sit: float = 0.0, seat_h: float = 0.0, lying: Variant = null, typing: bool = false,
		depth: Array = []) -> bool:
	if not view.has_point(foot):
		return false
	var in_slice := not depth.is_empty() and int(depth[0]) < InteriorDepth.SLICE_WALK
	var mode := int(depth[2]) if not depth.is_empty() else POSE_MODE_NORMAL
	if lying != null:
		var lie: Array = lying
		PeopleArt.draw_lying(rec, lie[0], lie[1], look(p), shade, detail, lie[2])
		var cover: Dictionary = depth[4] if depth.size() > 4 and depth[4] is Dictionary else {}
		if detail and not cover.is_empty():
			# Their half of the shared duvet, up to the shoulders (part of the sleeper, in their slice).
			var r := look(p).height * 0.092
			var head: Vector2 = lie[0]
			var z: float = depth[3]
			DepthRoomArt.draw_cover(rec, float(cover["floor_y"]), head.x - depth_shear * z + r * 1.6, float(cover["x1"]), cover["lane"],
					float(cover["top"]), (lie[2] as Color).darkened(1.0 - shade), depth_shear)
		drawn_lying += 1
	elif mode == POSE_MODE_BACK and sit > 0.0:
		# A counter customer seen from behind on their stool (2.5D interiors only).
		PeopleArt.draw_back_sitter(rec, foot, look(p), seat_h, FurnitureAnchors.COUNTER_TOP, shade)
	else:
		# (on the stairs: the length walked along the flight, so the legs keep pace up and down)
		var phase := foot.x * 0.33
		if p.state == Person.State.ON_STAIRS and p.current_leg() != null:
			phase = float(stairs_walk_view(p)[2]) * facing * 0.33
		var type_phase := anim_time * 9.0 + float(p.id % 97) if typing else -1.0
		var hand_lift := 0.0
		var surface := float(depth[1]) if depth.size() > 1 else 0.0
		if surface > 0.0 and sit >= 1.0 and (typing or mode == POSE_MODE_REST):
			# Hands on the desk or table top: typing at a desk, still beside the cup at a café table.
			hand_lift = InteriorDepth.typing_hand_lift(look(p), seat_h, surface)
			if not typing:
				type_phase = 0.0
		var founder := p.kind == Person.Kind.FOUNDER
		var as_sprite := _batch != null and sit <= 0.0 and not typing and not in_slice
		if as_sprite and founder and _founder_batch != null:
			_add_sprite(p, foot, facing, moving, shade, founder_sprites, _founder_batch)
			drawn_founder_sprites += 1
		elif as_sprite and not founder:
			_add_sprite(p, foot, facing, moving, shade)
		else:
			# Classic figure: Classic style, sitting/typing, or Shano without his own set (he is
			# never drawn with the generic sprite).
			PeopleArt.draw_person(rec, foot, facing, look(p), phase, moving, detail, shade, sit, seat_h, type_phase, hand_lift)
			if founder:
				drawn_founder_classic += 1
		if typing:
			drawn_typing += 1
	drawn_people += 1
	drawn_ids.append(p.id)
	if p.id == selected_person_id or p.id == highlight_id:
		_marks.append([p.id, foot])
	if diagnostics and detail:
		_tags.append([foot + Vector2(-8, -30), _tag(p)])
	return true


## B1: one sprite person. The distance used for the walk frame matches the Classic phase (x,
## plus the climb on stairs), so pause/1x/3x/10x behave the same in both styles.
func _add_sprite(p: Person, foot: Vector2, facing: float, moving: bool, shade: float,
		sheet: SpritePeople = null, batch: SpriteBatch = null) -> void:
	if sheet == null:
		sheet = sprites
		batch = _batch
	var h := look(p).height
	var cm := _sprite_cell(p, foot, facing, moving, sheet)
	transition_modes[cm.y] = int(transition_modes.get(cm.y, 0)) + 1
	var q := sheet.quad(foot, facing, h, cm.x, _zoom_now)
	var tex := sheet.textures[q.tier]
	batch.add(q, shade, Vector2(tex.get_width(), tex.get_height()))
	drawn_sprites += 1
	sprite_tiers[q.tier] = sprite_tiers.get(q.tier, 0) + 1
	max_sprite_magnification = maxf(max_sprite_magnification, sheet.magnification(h * _zoom_now))


## TI1: the atlas cell and mode (Vector2i) for a sprite person: the start or stop take where their
## walk has a known standstill (SpritePeople.plan_walk), else the loop exactly as before. Standing:
## the set's standing cell (-1 mode). Mode -2: walking with a standstill known but nothing fitting.
func _sprite_cell(p: Person, foot: Vector2, facing: float, moving: bool, sheet: SpritePeople) -> Vector2i:
	var h := look(p).height
	if _pivot.has(p.id) and sheet == _sheet_of(p):
		return Vector2i(int(_pivot[p.id]), SpritePeople.MODE_PIVOT)
	if _turn.has(p.id) and sheet == _sheet_of(p) and not moving:
		return Vector2i(int(_turn[p.id]), SpritePeople.MODE_TURN)
	if not moving:
		# (settle cells come from the person's own set: _sheet_of)
		if _settle.has(p.id):
			return Vector2i(int(_settle[p.id]), SpritePeople.MODE_SETTLE)
		return Vector2i(sheet.stand_cell(), -1)
	var dist := foot.x
	if p.state == Person.State.ON_STAIRS and p.current_leg() != null:
		dist = float(stairs_walk_view(p)[2]) * facing # (frame_for reads x * facing: the stair cycle)
	var idp := SpritePeople.phase_for_id(p.id)
	var mo: Variant = _motion.get(p.id)
	if mo == null or not sheet.has_transitions():
		return Vector2i(sheet.frame_for(dist, facing, h, true, idp), SpritePeople.MODE_LOOP)
	var m: Array = mo
	var known: float = m[4]
	var region := known - sheet.stop_len_px(h) if known < INF else INF
	var plan := sheet.plan_walk(sheet.abs_phase(dist, facing, h, idp), h, m[0], m[1], m[2], m[3], region)
	if plan.y == SpritePeople.MODE_LOOP and (bool(m[2]) or bool(m[3])):
		transition_misses += 1
	return plan


## TI1 refinement: the settle cell `rest_px` (px of walking time) after arriving at the end of a room walk
## of length `full`, or -1. Only when that walk played the stop take at its end (asked of plan_walk with
## the same arguments as the walk's last moment), so the settle never follows today's walk.
func _settle_cell(p: Person, foot: Vector2, walk_facing: float, rest_px: float, full: float, from_place: bool,
		sheet: SpritePeople) -> int:
	var h := look(p).height
	var c := sheet.settle_cell(rest_px, h)
	if c < 0:
		return -1
	var region := full - sheet.stop_len_px(h)
	var arrive := sheet.plan_walk(sheet.abs_phase(foot.x, walk_facing, h, SpritePeople.phase_for_id(p.id)), h,
			full if from_place else INF, 0.001, from_place, true, region)
	return c if arrive.y == SpritePeople.MODE_STOP else -1


## TI1: someone walking to a lift is drawn arriving at the door edge on their queue side
## (_lift_approach); that is where they stop. The approach for lining up the step is bounded by how
## far from the doors they were first seen on this leg (remembered per person, presentation only).
func _note_lift_approach(p: Person, feet: Vector2) -> void:
	if p.state != Person.State.WALKING:
		return
	var leg := p.current_leg()
	var next := p.leg_index + 1
	if leg == null or next >= p.legs.size() or p.legs[next].kind != TransportNetwork.LegKind.LIFT or leg.x == p.x:
		return
	var edge := x_to_world(leg.x) + queue_side(signi(p.legs[next].to_floor - p.legs[next].floor)) * QUEUE_START
	var remain := absf(feet.x - edge)
	var key := "%d:%d:%d" % [p.leg_index, leg.x, p.floor]
	var first: Array = _approach_first.get(p.id, [])
	if first.is_empty() or first[0] != key:
		first = [key, remain]
		_approach_first[p.id] = first
	_motion[p.id] = [INF, remain, false, true, maxf(float(first[1]), remain)]


## TI1-F: the founder's corridor walks with his own takes. He stands at his point in a room (no
## spot outside cafés), so the walk itself starts and ends there: a walk that began from standing
## (seen standing at the last layout, first leg) plays his start; the last walk into a room where
## he stands plays his stop. Everything else (cafés, lifts) as for everyone. Presentation only.
func _note_founder_walk(p: Person, feet: Vector2, facing: float) -> void:
	var w := _founder_walk
	var was_standing: bool = w.get("standing", false)
	w["standing"] = false
	if founder_sprites == null or not founder_sprites.has_transitions() or p.state != Person.State.WALKING:
		return
	var leg := p.current_leg()
	if leg == null or leg.kind != TransportNetwork.LegKind.WALK:
		return
	if int(w.get("trip", -2)) != p.trip_since:
		w["trip"] = p.trip_since
		w["from_stand"] = was_standing and p.leg_index == 0
		w["start_x"] = float(w.get("stand_x", feet.x))
		w["arrive"] = []
		w["leg"] = -1
	var end_x := x_to_world(leg.x)
	var remain := absf(end_x - feet.x)
	if int(w["leg"]) != p.leg_index:
		w["leg"] = p.leg_index
		w["first_remain"] = remain
	var from_stand: bool = w["from_stand"] and p.leg_index == 0
	var walked := absf(feet.x - float(w["start_x"])) if from_stand else INF
	var room := state.get_room(p.room_id)
	var to_stand := not p.leaving and p.leg_index == p.legs.size() - 1 and room != null \
			and not RoomSpots.shares_spots(state.rules.get_type(room.type_id))
	var known := absf(end_x - float(w["start_x"])) if from_stand else maxf(float(w["first_remain"]), remain)
	if to_stand:
		_motion[p.id] = [walked, remain, from_stand, true, known]
		w["arrive"] = [facing, known, from_stand, p.trip_since]
	elif from_stand:
		var mo: Variant = _motion.get(p.id)
		if mo != null:
			var m: Array = mo # walking to a lift (_note_lift_approach): the start as well
			m[0] = walked
			m[2] = true
		else:
			_motion[p.id] = [walked, INF, true, false, INF]


## TI1 diagnostics: cells per mode for every sprite person laid out now (no drawing).
func transition_census() -> Dictionary:
	var out: Dictionary = {}
	for c: Vector2i in transition_cells().values():
		out[c.y] = int(out.get(c.y, 0)) + 1
	return out


## TI1-F diagnostics: the founder's Vector2i(cell, mode) from his own set as laid out now, or
## Vector2i(-1, -3) when he is not drawn with his own sprites (absent, seated, Classic, no set).
func founder_cell() -> Vector2i:
	if sprites == null or founder_sprites == null:
		return Vector2i(-1, -3)
	for e: Array in _layout_entries():
		var p: Person = sim.people[e[0]]
		if p.kind != Person.Kind.FOUNDER:
			continue
		var sit: float = e[5] if e.size() > 5 else 0.0
		if sit > 0.0 or (e.size() > 7 and e[7] != null):
			return Vector2i(-1, -3)
		return _sprite_cell(p, e[1], e[2], e[3], founder_sprites)
	return Vector2i(-1, -3)


## TI1: person id -> Vector2i(cell, mode) for every ordinary person laid out now (sprite style).
func transition_cells() -> Dictionary:
	var out: Dictionary = {}
	if sprites == null:
		return out
	for e: Array in _layout_entries():
		var p: Person = sim.people[e[0]]
		if p.kind == Person.Kind.FOUNDER:
			continue
		var sit: float = e[5] if e.size() > 5 else 0.0
		if sit > 0.0 or (e.size() > 7 and e[7] != null):
			continue
		out[p.id] = _sprite_cell(p, e[1], e[2], e[3], sprites)
	return out


## Where a boarder crossing the doors is drawn: Vector3(world x, feet y, facing). They move from
## the head of the queue (left of the doors) to their slot in the car over their transfer,
## progress (TRANSFER_TICKS - step + alpha) / TRANSFER_TICKS (frozen while paused).
func crossing_view(car: LiftCar, r: RoomInstance) -> Vector3:
	var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height)
	var k := crossing_progress(car)
	var f := car.floor_index()
	# They start exactly where they stood: the front place of their side (where a late arrival
	# also reaches the doors).
	var side := queue_side(car.stop_dir)
	var start_x := x_to_world(TransportNetwork.lift_x(r)) + side * QUEUE_START
	var start := Vector2(start_x, floor_surface_y(f) - QUEUE_LANE_RISE)
	var car_rect := TransportArt.car_rect(rect.size, float(r.top_floor() - f))
	var slot := car.slots.find(car.crossing)
	var sf := TransportArt.rider_slot_foot(car_rect, maxi(slot, 0))
	var end := rect.position + Vector2(sf.x, sf.y)
	var at := start.lerp(end, k)
	return Vector3(at.x, at.y, 1.0 if end.x >= start.x else -1.0)


## Where someone getting off is drawn while crossing: from their slot in the car (kept until the
## transfer ends) to where they are walking, so they step out instead of appearing at the doors.
func exit_view(car: LiftCar, r: RoomInstance, p: Person) -> Variant:
	var walk: Variant = person_view(p)
	if walk == null:
		return null
	var w: Vector3 = walk
	var slot := car.slots.find(p.id)
	if slot < 0:
		return w # (older saves free the slot at once)
	var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height)
	var car_rect := TransportArt.car_rect(rect.size, float(r.top_floor() - car.floor_index()))
	var sf := TransportArt.rider_slot_foot(car_rect, slot)
	var start := rect.position + Vector2(sf.x, sf.y)
	var at := start.lerp(Vector2(w.x, w.y), crossing_progress(car))
	return Vector3(at.x, at.y, w.z)


## Feet of someone getting off car `lid` who is already where they stand (`to`): from their slot
## in the car to `to` over the transfer, as exit_view does for walkers.
func _stepping_out(lid: int, pid: int, to: Vector2) -> Vector2:
	var car := sim.cars[lid]
	var r := state.get_room(lid)
	var slot := car.slots.find(pid)
	if r == null or slot < 0 or car.bottom != r.floor_index or car.top != r.top_floor():
		return to
	var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height)
	var car_rect := TransportArt.car_rect(rect.size, float(r.top_floor() - car.floor_index()))
	var sf := TransportArt.rider_slot_foot(car_rect, slot)
	return (rect.position + Vector2(sf.x, sf.y)).lerp(to, crossing_progress(car))


## Every person drawn now and their feet in world space (person id -> Vector2): queue, crossing,
## walkers and climbers, and riders in their slots. The painters draw exactly these; tests check
## them (one entry per person, and continuity from frame to frame).
func people_layout() -> Dictionary:
	var out: Dictionary = {}
	for e: Array in _layout_entries():
		out[e[0]] = e[1]
	for lid: int in sim.cars:
		var car := sim.cars[lid]
		var r := state.get_room(lid)
		if r == null or car.bottom != r.floor_index or car.top != r.top_floor():
			continue
		var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height)
		var car_rect := TransportArt.car_rect(rect.size, float(r.top_floor()) - car_view(car).x)
		for i in car.slots.size():
			var pid := car.slots[i]
			if pid == 0 or (pid == car.crossing and car.step > 0) or not sim.people.has(pid):
				continue
			var f := TransportArt.rider_slot_foot(car_rect, i)
			out[pid] = rect.position + Vector2(f.x, f.y)
	return out


## Room, queue, crossing and walker entries: [person id, feet, facing, moving, shade] (room
## entries add sit and seat height), in draw order: people in rooms first (back row first), then
## the queue lane, then people crossing doors and walking.
func _layout_entries(view: Rect2 = Rect2()) -> Array:
	_motion.clear()
	_settle.clear()
	_pivot.clear()
	_turn.clear()
	var heads: Dictionary = {} # queue heads standing at the doors (TI2)
	var boarders: Dictionary = {}
	var out: Array = []
	var front: Array = []
	var exiting: Dictionary = {} # person id -> car id, for people crossing out of a car
	for lid: int in sim.cars:
		var car := sim.cars[lid]
		if car.step > 0 and car.crossing > 0 and not car.passengers.has(car.crossing):
			exiting[car.crossing] = lid
	for pid: int in _sorted_room_people(view):
		var v: Variant = room_view(sim.people[pid])
		if v == null:
			continue
		var rv: Array = v
		if exiting.has(pid):
			# Arrived the moment they stepped off (the founder looking into a queue at that very
			# landing): they still step out of their slot to where they stand.
			rv[0] = _stepping_out(exiting[pid], pid, rv[0])
		var entry := [pid, rv[0], rv[1], rv[2], rv[3], rv[4], rv[5], rv[6], rv[7]]
		if rv.size() > 8:
			entry.append_array(rv.slice(8))
			front.append(entry) # 2.5D interiors: ordered by depth below
		elif rv[3] < 1.0:
			out.append(entry)
		else:
			front.append(entry)
	if depth_on():
		# Back to front within each slice (their depth), the Classic order otherwise.
		front.sort_custom(func(a: Array, b: Array) -> bool:
			return (float(a[12]) if a.size() > 12 else 0.0) > (float(b[12]) if b.size() > 12 else 0.0))
	out.append_array(front)
	var places := queue_places()
	_last_places = places
	var ids: Array[int] = []
	ids.assign(sim.people.keys())
	ids.sort() # stable draw order
	if _queue_memory_sim != sim:
		_queue_memory_sim = sim
		_queued_at.clear()
		_leaving_queue.clear()
		_queue_shift.clear()
	var queued_now: Dictionary = {}
	var t_now := float(sim.now()) + alpha
	# Queue: the back lane, slightly higher and shaded, so people walking out pass in front.
	for pid: int in ids:
		var p: Person = sim.people[pid]
		if p.state != Person.State.WAITING:
			continue
		var place: float = places.get(pid, -1.0)
		if place >= 0.0 and place >= _cap_of.get(pid, 1 << 30):
			continue # beyond the cap: counted in the queue's "+N" (U4 §7)
		var v: Variant = person_view(p, 0) if place < 0.0 else _queue_view(p, place)
		if v != null:
			var pv: Vector3 = v
			var walking := absf(pv.z - queue_side(p.lift_direction())) < 0.01
			if walking and place >= 0.0:
				# TI1: walking out from the doors to their place (they stopped at the doors).
				var off := QUEUE_START + place * QUEUE_GAP
				var d := QUEUE_START + (sim.now() - p.wait_since + alpha) * WALK_PX_PER_TICK
				_motion[pid] = [d - QUEUE_START, maxf(off - d, 0.0), true, true, off - QUEUE_START]
			var feet := Vector2(pv.x, pv.y - QUEUE_LANE_RISE)
			var facing := pv.z
			if _queued_at.has(pid) and not _queue_shift.has(pid):
				var was: Vector2 = _queued_at[pid]
				if absf(was.y - feet.y) < 0.5 and absf(was.x - feet.x) > QUEUE_STEP_PX:
					_queue_shift[pid] = [was, t_now, maxf(1.0, was.distance_to(feet) / WALK_PX_PER_TICK)]
			if _queue_shift.has(pid):
				var qs: Array = _queue_shift[pid]
				var k := (t_now - float(qs[1])) / float(qs[2])
				if k >= 1.0 or k < 0.0:
					_queue_shift.erase(pid)
				else:
					var at := (qs[0] as Vector2).lerp(feet, k)
					if absf(feet.x - at.x) > 0.01:
						facing = signf(feet.x - at.x)
					var len := (qs[0] as Vector2).distance_to(feet)
					_motion[pid] = [k * len, (1.0 - k) * len, true, true, len]
					feet = at
					walking = true
			out.append([pid, feet, facing, walking, QUEUE_SHADE])
			queued_now[pid] = feet
			if not walking and place >= 0.0 and place < 0.001:
				heads[pid] = true
	# Boarders crossing the doors: from their place in the queue to their slot in the car.
	for lid: int in sim.cars:
		var car := sim.cars[lid]
		if car.step <= 0 or not car.passengers.has(car.crossing):
			continue
		var p: Person = sim.people.get(car.crossing)
		var r := state.get_room(lid)
		if p == null or r == null or car.bottom != r.floor_index or car.top != r.top_floor():
			continue
		var v := crossing_view(car, r)
		out.append([p.id, Vector2(v.x, v.y), v.z, true, 1.0])
		boarders[p.id] = true
	_update_pivots(heads, boarders, t_now)
	# Walkers and climbers: the front lane (people just off a car step out of their slot).
	var street_now: Dictionary = {}
	for pid: int in ids:
		var p: Person = sim.people[pid]
		if not p.state in [Person.State.WALKING, Person.State.ON_STAIRS]:
			continue
		var v: Variant = null
		if exiting.has(pid):
			var lid: int = exiting[pid]
			var r := state.get_room(lid)
			var car := sim.cars[lid]
			if r != null and car.bottom == r.floor_index and car.top == r.top_floor():
				v = exit_view(car, r, p)
		if v == null:
			v = person_view(p)
		if v == null:
			continue
		var pv: Vector3 = v
		var feet := Vector2(pv.x, pv.y)
		var facing := pv.z
		if not exiting.has(pid):
			if _queued_at.has(pid) and not _leaving_queue.has(pid):
				var from: Vector2 = _queued_at[pid]
				# Same floor and near where they queued (at high speed several ticks pass between
				# layouts, and someone may have ridden elsewhere in between: then no walk-out).
				if absf(from.y - feet.y) <= QUEUE_LANE_RISE + 1.0 and absf(from.x - feet.x) <= QUEUE_START + 40.0 * QUEUE_GAP:
					_leaving_queue[pid] = [from, t_now, maxf(1.0, from.distance_to(feet) / WALK_PX_PER_TICK)]
			if _leaving_queue.has(pid):
				var lq: Array = _leaving_queue[pid]
				var k := (t_now - float(lq[1])) / float(lq[2])
				if k >= 1.0 or k < 0.0:
					_leaving_queue.erase(pid)
				else:
					var at := (lq[0] as Vector2).lerp(feet, k)
					if absf(feet.x - at.x) > 0.01:
						facing = signf(feet.x - at.x)
					feet = at
		if not exiting.has(pid) and not _leaving_queue.has(pid):
			_note_lift_approach(p, feet)
		if p.kind == Person.Kind.FOUNDER:
			_note_founder_walk(p, feet, facing)
		var shade := 1.0
		if p.state == Person.State.WALKING and p.current_leg() != null and p.current_leg().kind == TransportNetwork.LegKind.STREET:
			# ST2: stepping out into the sky's light (and back into the lobby's).
			var walked := float(p.x) + clampf(float(p.current_leg().x - p.x), -1.0, 1.0) * alpha
			shade = lerpf(1.0, street_shade(sky_daylight), street_out(p, walked))
			street_now[pid] = true
		out.append([pid, feet, facing, true, shade])
	for pid: int in _street_from.keys():
		if not street_now.has(pid):
			_street_from.erase(pid)
	for pid: int in _approach_first.keys():
		if not _motion.has(pid):
			_approach_first.erase(pid)
	for pid: int in _leaving_queue.keys():
		var lp: Person = sim.people.get(pid)
		if lp == null or lp.state != Person.State.WALKING:
			_leaving_queue.erase(pid)
	for pid: int in _queue_shift.keys():
		if not queued_now.has(pid):
			_queue_shift.erase(pid)
	_queued_at = queued_now
	return out


## People in rooms, by id; with a view, only rooms that intersect it.
func _sorted_room_people(view: Rect2 = Rect2()) -> Array[int]:
	var ids: Array[int] = []
	var holders := sim.spot_holders()
	for rid: int in holders:
		if view.has_area():
			var r := state.get_room(rid)
			if r == null or not WorldGrid.room_rect(r.bay, r.floor_index, r.width).intersects(view):
				continue
		for pid: int in (holders[rid] as Dictionary).values():
			ids.append(pid)
	# M1: outside cafés the founder holds no spot; he is drawn standing where his task puts him.
	var f := sim.founder()
	if f != null and f.state == Person.State.IN_ROOM and f.spot < 0:
		if not view.has_area() or view.has_point(Vector2(x_to_world(f.x), floor_surface_y(f.floor))):
			ids.append(f.id)
	ids.sort()
	return ids


## Spot positions in world space: [feet, facing, seat height, shade] (RoomArt.spot_place), cached
## per room and spot; each entry remembers the room it was made for, so a room id reused after an
## undo never serves a stale position.
var _spot_cache: Dictionary = {}
## Bumped whenever shafts change which rooms they cross (U4b), so cached spots are re-read.
var _layout_rev: int = 0


## The re-laid rooms changed (TowerView, after a shaft or room came or went).
func layouts_changed() -> void:
	_layout_rev += 1
	queue_redraw()


## RL1: where activity `act` (-1: the spot itself) of the person at `spot` is drawn, in world
## space: RoomActivity.place with feet and head moved to the world; cached like _spot_world.
var _place_cache: Dictionary = {}


func _place_world(room_id: int, act: int, spot: int) -> Array:
	var r := state.get_room(room_id)
	if r == null:
		return []
	var key := Vector3i(room_id, spot, act)
	var hit: Variant = _place_cache.get(key)
	if hit != null:
		var h := hit as Array
		if h[4] == _layout_rev and h[1] == r.bay and h[2] == r.floor_index and h[3] == r.width and h[0] == r.type_id:
			return h[5]
	if _place_cache.size() > 32768:
		_place_cache.clear()
	var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width)
	var seed_value := TowerView.seed_for(r)
	var lay := RoomLayout.for_room(state, r)
	var pl: Array = RoomActivity.place(act, spot, r.type_id, rect.size, seed_value, lay) if act >= 0 \
			else _with_pose(RoomArt.spot_place(r.type_id, rect.size, seed_value, spot, lay))
	var cover := Color.TRANSPARENT
	if int(pl[4]) == RoomActivity.POSE_LIE:
		cover = RoomArt.apartment_duvet(seed_value, lay) if not bool(pl[7]) else _blanket(r.id, spot)
	var out := [rect.position + (pl[0] as Vector2), pl[1], pl[2], pl[3], pl[4], rect.position + (pl[5] as Vector2), pl[6], cover]
	if depth_on():
		out.append_array(_depth_place(r, act, spot, pl, lay, rect, seed_value, out))
	_place_cache[key] = [r.type_id, r.bay, r.floor_index, r.width, _layout_rev, out]
	return out


## 2.5D interiors: a place's depth, appended to _place_world's entry as [depth, hand surface, pose mode, bed cover].
## A seated or lying place is drawn from the floor line at its row (the Classic back-row rise is replaced by real
## depth), a little shaded with depth; standing places keep their Classic drawing on the walk line.
func _depth_place(r: RoomInstance, act: int, spot: int, pl: Array, lay: RoomLayout, rect: Rect2, seed_value: int, out: Array) -> Array:
	var z := InteriorDepth.place_z(r.type_id, act, spot, pl, lay, rect.size)
	if z <= 0.0:
		return [0.0, 0.0, POSE_MODE_NORMAL, {}]
	out[0] = Vector2((out[0] as Vector2).x, rect.position.y + RoomArt.FLOOR_Y)
	out[3] = 1.0 - 0.004 * z
	var surface := 0.0
	var mode := POSE_MODE_NORMAL
	var cover: Dictionary = {}
	match r.type_id:
		"office":
			surface = FurnitureAnchors.OFFICE_DESK_TOP * float(pl[2]) / RoomArt.OFFICE_SEAT_H
		"cafe":
			if is_equal_approx(z, InteriorDepth.STOOL_Z):
				mode = POSE_MODE_BACK
			else:
				mode = POSE_MODE_REST
				surface = FurnitureAnchors.CAFE_TABLE_TOP * float(pl[2]) / RoomArt.CAFE_SEAT_H
		"apartment":
			if int(pl[4]) == RoomActivity.POSE_LIE:
				var d := DepthRoomArt.duvet(rect.size, lay, spot)
				if not d.is_empty():
					cover = {"floor_y": rect.position.y + RoomArt.FLOOR_Y, "x1": rect.position.x + float(d["x1"]), "lane": d["lane"], "top": d["top"]}
	return [z, surface, mode, cover]


## The depth along a walk of `full` px from a place at depth `zo` to one at `zt`, `d` px along it: out of the first
## place's row to the walk line over the first STEP_PX, along it, and into the next row over the last STEP_PX.
static func _z_along(zo: float, zt: float, d: float, full: float) -> float:
	if full <= 0.0:
		return zt
	var step := minf(InteriorDepth.STEP_PX, full * 0.5)
	if d >= full - step:
		return zt * clampf(1.0 - (full - d) / step, 0.0, 1.0)
	if d <= step:
		return zo * clampf(1.0 - d / step, 0.0, 1.0)
	return 0.0


static func _with_pose(sp: Array) -> Array:
	return [sp[0], sp[1], sp[2], sp[3], RoomActivity.POSE_SIT if float(sp[2]) > 0.0 else RoomActivity.POSE_STAND, Vector2.ZERO, 0.0, false]


## A sofa-bed sleeper's own blanket: a soft colour fixed per flat and place.
static func _blanket(room_id: int, spot: int) -> Color:
	const BLANKETS: Array[Color] = [Color("c9b6d8"), Color("b8cfc0"), Color("d8c3a5"), Color("aec4d9"), Color("d9b3ae")]
	return BLANKETS[TowerSim.hash3(room_id, spot, 41) % BLANKETS.size()]


func _spot_world(room_id: int, spot: int) -> Array:
	var r := state.get_room(room_id)
	if r == null:
		return []
	var key := Vector2i(room_id, spot)
	var tag := [r.type_id, r.bay, r.floor_index, r.width, _layout_rev]
	var hit: Variant = _spot_cache.get(key)
	if hit != null and (hit as Array)[0] == tag:
		return (hit as Array)[1]
	if _spot_cache.size() > 16384:
		_spot_cache.clear()
	var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width)
	var place := RoomArt.spot_place(r.type_id, rect.size, TowerView.seed_for(r), spot, RoomLayout.for_room(state, r))
	var out := [rect.position + (place[0] as Vector2), place[1], place[2], place[3]]
	_spot_cache[key] = [tag, out]
	return out


## A waiting person at a continuous queue place (see queue_places), walking out from the doors
## to it when they have just joined.
func _queue_view(p: Person, place: float) -> Vector3:
	var side := queue_side(p.lift_direction())
	var off := QUEUE_START + place * QUEUE_GAP
	# They arrive at the door edge (see _lift_approach) and walk out to their place.
	var d := QUEUE_START + (sim.now() - p.wait_since + alpha) * WALK_PX_PER_TICK
	return Vector3(x_to_world(p.x) + side * minf(d, off), floor_surface_y(p.floor), side if d < off else -side)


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


## Stage 3 integration: one of the two people slices (seated and lying people of the back or front rows), drawn
## in its own band between the rooms' depth layers (TowerView.people_back, people_front) from the mesh the People
## layer built this frame.
class PeopleSlice extends Node2D:
	var layer: SimLayer
	var index: int = InteriorDepth.SLICE_BACK

	func _draw() -> void:
		if layer == null or not is_instance_valid(layer):
			return
		var m := layer.slice_mesh(index)
		if m != null:
			draw_mesh(m, null)
