## Procedural, original artwork for each room type, drawn in room-local coordinates
## (origin = top-left of the storey, size = room width x WorldGrid.FLOOR_H).
##
## `draw_static` renders the cached interior; `draw_animated` renders the few moving details
## (redrawn only while the room is on screen). Per-room variation comes from a deterministic
## RNG so the same room always looks the same, including after loading a save.
class_name RoomArt
extends RefCounted

const H := WorldGrid.FLOOR_H
const SLAB := WorldGrid.SLAB
const FLOOR_Y := H - SLAB # top of the floor slab (where furniture stands)
const CEIL := 6.0

const SLAB_COLOR := Color("4a4f57")
const SLAB_EDGE := Color("6b717a")
const CEILING_COLOR := Color("2d3138")
const FRAME := Color("1d232b")
## Lobby sections joined to a neighbouring section of the same connected lobby (slice L): the
## joined side gets no end wall, so the lobby reads as one continuous room.
const JOIN_LEFT := 1
const JOIN_RIGHT := 2


## U3: how a lobby section with a lift shaft in its connected lobby is drawn (null = the classic
## drawing). Positions are local pixels from the section's left edge.
class LobbyLayout:
	## Shaft spans across the section (x from, x to): no furniture is drawn there.
	var cover: Array[Vector2] = []
	## Where people really arrive and leave (the entrance point), or -1 when the section has none.
	var entry_x: float = -1.0
	## True on the group's first entrance: the revolving door; other entrances get an entry cue.
	var door: bool = false

	func equals(o: LobbyLayout) -> bool:
		return o != null and cover == o.cover and entry_x == o.entry_x and door == o.door

const ACCENTS: Array[Color] = [Color("e8a33d"), Color("3cb4a4"), Color("d9654f"), Color("6c8ed8"), Color("9fbf5a"), Color("c77dba")]


## `room_layout` (U4b): the re-laid furniture of a room crossed by lift shafts (RoomLayout), or
## null for the classic drawing. `bottom_floor`: the lowest floor of a lift shaft (its numbers).
static func draw_static(ci: Object, type_id: String, size: Vector2, rng: RandomNumberGenerator, joins: int = 0,
		layout: LobbyLayout = null, room_layout: RoomLayout = null, bottom_floor: int = 0,
		skipped: PackedInt32Array = PackedInt32Array()) -> void:
	# Transport structures span several storeys and have their own artwork (no glass shell).
	match type_id:
		"lift":
			TransportArt.draw_lift(ci, size, rng, bottom_floor, skipped)
			return
		"stairs":
			TransportArt.draw_stairs(ci, size, rng)
			return
	if room_layout != null:
		_covered(ci, size, rng, room_layout)
		_shell(ci, size, joins)
		return
	match type_id:
		"lobby":
			if layout != null:
				_lobby_shared(ci, size, rng, layout)
			else:
				_lobby(ci, size, rng, joins)
		"cafe":
			_cafe(ci, size, rng)
		"office":
			_office(ci, size, rng)
		"apartment":
			_apartment(ci, size, rng)
		"manager_office":
			_manager_office(ci, size, rng, true) # M3: approved with the plaque (8178713835)
		_:
			Paint.vgrad(ci, Rect2(Vector2.ZERO, size), Color("777777"), Color("555555"))
	_shell(ci, size, joins)


## `light` (P3.2): the room's lighting from RoomLighting; null draws it fully lit and active (the
## placement ghost and other previews).
static func draw_animated(ci: Object, type_id: String, size: Vector2, seed_value: int, t: float, joins: int = 0,
		layout: LobbyLayout = null, light: RoomLighting.LightState = null, room_layout: RoomLayout = null) -> void:
	if room_layout != null:
		_covered_anim(ci, size, seed_value, t, light, room_layout)
		return
	match type_id:
		"lobby":
			if layout != null:
				_lobby_shared_anim(ci, size, seed_value, t, joins, layout)
			else:
				_lobby_anim(ci, size, seed_value, t, joins)
		"cafe":
			_cafe_anim(ci, size, seed_value, t, light)
		"office":
			_office_anim(ci, size, seed_value, t, light)
		"apartment":
			_apartment_anim(ci, size, seed_value, t, light)
		"manager_office":
			_manager_office_anim(ci, size, seed_value, t, light == null or (light.screens & 1) != 0, light == null or light.lit)


# --- shared structure -------------------------------------------------------------------------

## Slab, ceiling, glazing and frame common to every room. `joins` (lobbies only): sides joined to
## another section of the same connected lobby get no end wall; a joined right edge gets the
## glazing mullion the continuous facade would have there.
static func _shell(ci: Object, s: Vector2, joins: int = 0) -> void:
	# Ceiling band.
	Paint.vgrad(ci, Rect2(0, 0, s.x, CEIL), CEILING_COLOR, CEILING_COLOR.lightened(0.08))
	# Floor slab with a lit top edge.
	Paint.vgrad(ci, Rect2(0, FLOOR_Y, s.x, SLAB), SLAB_COLOR, SLAB_COLOR.darkened(0.35))
	ci.draw_line(Vector2(0, FLOOR_Y + 0.5), Vector2(s.x, FLOOR_Y + 0.5), SLAB_EDGE, 1.0)
	# Glass curtain wall: faint tint plus diagonal reflections, mullions every two bays.
	ci.draw_rect(Rect2(0, CEIL, s.x, FLOOR_Y - CEIL), Color(0.62, 0.82, 0.95, 0.05))
	var step := 150.0
	var x := -40.0
	var glass := PackedVector2Array([Vector2(0, CEIL), Vector2(s.x, CEIL), Vector2(s.x, FLOOR_Y), Vector2(0, FLOOR_Y)])
	while x < s.x:
		# Reflections are clipped to this room's glazing so they never bleed into neighbours.
		_clipped(ci, PackedVector2Array([Vector2(x + 30, CEIL), Vector2(x + 52, CEIL),
			Vector2(x + 22, FLOOR_Y), Vector2(x + 0, FLOOR_Y)]), glass, Color(1, 1, 1, 0.045))
		_clipped(ci, PackedVector2Array([Vector2(x + 60, CEIL), Vector2(x + 66, CEIL),
			Vector2(x + 36, FLOOR_Y), Vector2(x + 30, FLOOR_Y)]), glass, Color(1, 1, 1, 0.035))
		x += step
	var bx := WorldGrid.BAY_W * 2.0
	while bx < s.x - 1.0:
		ci.draw_line(Vector2(bx, CEIL), Vector2(bx, FLOOR_Y), Color(0.85, 0.92, 1.0, 0.13), 1.0)
		bx += WorldGrid.BAY_W * 2.0
	ci.draw_line(Vector2(0, CEIL + 0.5), Vector2(s.x, CEIL + 0.5), Color(0.9, 0.95, 1.0, 0.18), 1.0)
	# Party walls at both ends (none where a lobby continues into the next section).
	if joins & JOIN_LEFT == 0:
		ci.draw_rect(Rect2(0, 0, 2, FLOOR_Y), FRAME)
	if joins & JOIN_RIGHT == 0:
		ci.draw_rect(Rect2(s.x - 2, 0, 2, FLOOR_Y), FRAME)
	else:
		ci.draw_line(Vector2(s.x - 0.5, CEIL), Vector2(s.x - 0.5, FLOOR_Y), Color(0.85, 0.92, 1.0, 0.13), 1.0)


static func _clipped(ci: Object, poly: PackedVector2Array, clip: PackedVector2Array, color: Color) -> void:
	for piece: PackedVector2Array in Geometry2D.intersect_polygons(poly, clip):
		Paint.colored_polygon(ci, piece, color)


## Ceiling fittings; with `beams` also their glow and light cones. Rooms whose lights follow
## occupancy (P3.2) draw the fittings in their static picture and the beams in the animated layer,
## only while lit (_ceiling_beams).
static func _ceiling_lights(ci: Object, s: Vector2, spacing: float, color: Color, cone_alpha: float, pendant: bool, beams: bool = true) -> void:
	var count := maxi(1, int(s.x / spacing))
	var gap := s.x / count
	for i in count:
		var cx := gap * (i + 0.5)
		if pendant:
			ci.draw_line(Vector2(cx, CEIL), Vector2(cx, CEIL + 12), Color("1b1b1b"), 1.0)
			Paint.colored_polygon(ci, PackedVector2Array([Vector2(cx - 5, CEIL + 18), Vector2(cx + 5, CEIL + 18), Vector2(cx + 3, CEIL + 12), Vector2(cx - 3, CEIL + 12)]), Color("22262b"))
		else:
			ci.draw_rect(Rect2(cx - 10, CEIL, 20, 2), color.lightened(0.4) if beams else Color("c9ced3"))
	if beams:
		_ceiling_beams(ci, s, spacing, color, cone_alpha, pendant)


## The glow and light cones of _ceiling_lights' fittings (lights on).
static func _ceiling_beams(ci: Object, s: Vector2, spacing: float, color: Color, cone_alpha: float, pendant: bool) -> void:
	var count := maxi(1, int(s.x / spacing))
	var gap := s.x / count
	for i in count:
		var cx := gap * (i + 0.5)
		if pendant:
			Paint.glow(ci, Vector2(cx, CEIL + 19), Vector2(9, 4), Color(color, 0.55), 12)
			Paint.light_cone(ci, Vector2(cx, CEIL + 18), 10, 46, FLOOR_Y - CEIL - 18, Color(color, cone_alpha))
		else:
			ci.draw_rect(Rect2(cx - 10, CEIL, 20, 2), color.lightened(0.4))
			Paint.light_cone(ci, Vector2(cx, CEIL + 2), 20, 56, FLOOR_Y - CEIL - 2, Color(color, cone_alpha))


static func _plant(ci: Object, base: Vector2, height: float, rng: RandomNumberGenerator, pot: Color = Color("e6e1d8")) -> void:
	var pot_w := height * 0.32
	Paint.colored_polygon(ci, PackedVector2Array([base + Vector2(-pot_w * 0.5, -height * 0.28), base + Vector2(pot_w * 0.5, -height * 0.28),
		base + Vector2(pot_w * 0.38, 0), base + Vector2(-pot_w * 0.38, 0)]), pot)
	ci.draw_line(base + Vector2(-pot_w * 0.5, -height * 0.28), base + Vector2(pot_w * 0.5, -height * 0.28), pot.darkened(0.2), 1.0)
	var green := Color("3f7d4a").lerp(Color("5b9a3c"), rng.randf())
	ci.draw_line(base + Vector2(0, -height * 0.28), base + Vector2(0, -height * 0.6), Color("4a3a28"), 1.5)
	Paint.leaf_cluster(ci, base + Vector2(0, -height * 0.45), height * 0.4, green, rng)


static func _chair_side(ci: Object, base: Vector2, facing: float, color: Color) -> void:
	# Simple side-view chair; facing = 1 (back on the left) or -1.
	var back_x := base.x - 6 * facing
	ci.draw_line(Vector2(back_x, base.y - 26), Vector2(back_x, base.y), color.darkened(0.3), 2.0)
	ci.draw_rect(Rect2(minf(back_x, back_x + 12 * facing), base.y - FurnitureAnchors.SIDE_CHAIR_TOP, 12, 3), color)
	ci.draw_line(Vector2(back_x + 11 * facing, base.y - 11), Vector2(back_x + 11 * facing, base.y), color.darkened(0.3), 1.5)


# --- lobby ------------------------------------------------------------------------------------

## A lobby section. The first section of a connected lobby (no JOIN_LEFT) is the entrance, with
## the revolving door, feature wall and reception; the sections after it continue the same hall
## as a waiting lounge, with no end walls between sections, so the lobby reads as one room.
static func _lobby(ci: Object, s: Vector2, rng: RandomNumberGenerator, joins: int = 0) -> void:
	# Warm stone back wall with fine coursing (continuous across joined sections).
	Paint.vgrad(ci, Rect2(0, CEIL, s.x, FLOOR_Y - CEIL), Color("e2d6c1"), Color("c9b89b"))
	var x0 := 0.0 if joins & JOIN_LEFT else 2.0
	var x1 := s.x if joins & JOIN_RIGHT else s.x - 2.0
	var y := CEIL + 14.0
	while y < FLOOR_Y - 4:
		ci.draw_line(Vector2(x0, y), Vector2(x1, y), Color(0.55, 0.45, 0.32, 0.12), 1.0)
		y += 14.0
	if joins & JOIN_LEFT:
		_lobby_lounge(ci, s, rng)
		return
	# Timber feature wall with vertical slats behind the reception.
	var feature := Rect2(s.x * 0.42, CEIL + 8, s.x * 0.36, FLOOR_Y - CEIL - 8)
	Paint.vgrad(ci, feature, Color("9a6a43"), Color("7a5133"))
	var sx := feature.position.x + 3
	while sx < feature.end.x - 2:
		ci.draw_line(Vector2(sx, feature.position.y + 2), Vector2(sx, feature.end.y), Color(0, 0, 0, 0.18), 1.0)
		sx += 5
	# Abstract tower emblem (original mark).
	var ec := Vector2(feature.get_center().x, feature.position.y + 22)
	ci.draw_rect(Rect2(ec.x - 9, ec.y - 12, 6, 22), Color("f3e7cf"))
	ci.draw_rect(Rect2(ec.x - 2, ec.y - 18, 6, 28), Color("f3c66b"))
	ci.draw_rect(Rect2(ec.x + 5, ec.y - 7, 6, 17), Color("f3e7cf"))
	# Polished stone floor band with reflections.
	Paint.vgrad(ci, Rect2(0, FLOOR_Y - 3, s.x, 3), Color("50555e"), Color("3a3e45"))
	# Entrance: glazed revolving door (drum, canopy and floor ring). Wings animate.
	var dc := Vector2(30, FLOOR_Y)
	var drum := Rect2(dc.x - 20, FLOOR_Y - 60, 40, 60)
	ci.draw_rect(drum, Color(0.7, 0.86, 0.95, 0.28))
	ci.draw_line(Vector2(drum.position.x, drum.position.y), Vector2(drum.position.x, FLOOR_Y), Color("8a939d"), 2.0)
	ci.draw_line(Vector2(drum.end.x, drum.position.y), Vector2(drum.end.x, FLOOR_Y), Color("8a939d"), 2.0)
	Paint.box(ci, Rect2(drum.position.x - 5, drum.position.y - 7, drum.size.x + 10, 8), Color("2a3038"), 3)
	ci.draw_rect(Rect2(drum.position.x - 3, drum.position.y - 3, drum.size.x + 6, 1), Color("d8a24a"))
	ci.draw_rect(Rect2(drum.position.x - 4, FLOOR_Y - 2, drum.size.x + 8, 2), Color("8a939d"))
	ci.draw_line(Vector2(dc.x, drum.position.y), Vector2(dc.x, FLOOR_Y), Color("5b636c"), 1.5)
	# Entrance mat.
	ci.draw_rect(Rect2(drum.end.x + 4, FLOOR_Y - 1.5, 26, 1.5), Color("2f3338"))
	# Reception desk.
	var desk := Rect2(feature.get_center().x - 34, FLOOR_Y - 24, 68, 24)
	Paint.box(ci, desk, Color("f2efe9"), 2)
	ci.draw_rect(Rect2(desk.position.x - 2, desk.position.y - 3, desk.size.x + 4, 3), Color("2f3338"))
	ci.draw_rect(Rect2(desk.position.x + 6, desk.position.y + 9, desk.size.x - 12, 2), Color("d8a24a"))
	ci.draw_rect(Rect2(desk.position.x + 40, desk.position.y - 13, 14, 10), Color("1f2329"))
	# Waiting bench and planters.
	var bench_x := s.x * 0.82
	ci.draw_rect(Rect2(bench_x - 18, FLOOR_Y - 13, 36, 5), Color("2f3338"))
	ci.draw_rect(Rect2(bench_x - 16, FLOOR_Y - 8, 2, 8), Color("2f3338"))
	ci.draw_rect(Rect2(bench_x + 14, FLOOR_Y - 8, 2, 8), Color("2f3338"))
	_plant(ci, Vector2(s.x * 0.31, FLOOR_Y), 44, rng, Color("3b3f46"))
	_plant(ci, Vector2(s.x - 12, FLOOR_Y), 36, rng, Color("3b3f46"))
	_ceiling_lights(ci, s, 64, Color("ffe2a8"), 0.16, true)


## Continuation of a connected lobby: polished floor, a pair of benches, planters, a framed
## original abstract print and a wall-washer, all on the same stone wall as the entrance.
static func _lobby_lounge(ci: Object, s: Vector2, rng: RandomNumberGenerator) -> void:
	Paint.vgrad(ci, Rect2(0, FLOOR_Y - 3, s.x, 3), Color("50555e"), Color("3a3e45"))
	# Framed print: three offset blocks in the lobby's palette (original artwork).
	var frame := Rect2(s.x * 0.36, CEIL + 16, s.x * 0.28, 30)
	Paint.box(ci, frame, Color("2f3338"), 2)
	var inner := frame.grow(-3)
	ci.draw_rect(inner, Color("f3e7cf"))
	var palette := [Color("d8a24a"), Color("9a6a43"), Color("6c8ed8")]
	for i in 3:
		var w := inner.size.x * (0.22 + rng.randf() * 0.12)
		var bx := inner.position.x + 4 + i * (inner.size.x - 8) / 3.0
		ci.draw_rect(Rect2(bx, inner.position.y + 4 + rng.randf() * 6, w, inner.size.y - 12), palette[i])
	# Two benches facing the hall, with planters between and at the end.
	for bx: float in [s.x * 0.22, s.x * 0.66]:
		ci.draw_rect(Rect2(bx - 18, FLOOR_Y - 13, 36, 5), Color("2f3338"))
		ci.draw_rect(Rect2(bx - 16, FLOOR_Y - 8, 2, 8), Color("2f3338"))
		ci.draw_rect(Rect2(bx + 14, FLOOR_Y - 8, 2, 8), Color("2f3338"))
		ci.draw_rect(Rect2(bx - 18, FLOOR_Y - 14, 36, 1), Color("d8a24a"))
	_plant(ci, Vector2(s.x * 0.44, FLOOR_Y), 40, rng, Color("3b3f46"))
	_plant(ci, Vector2(s.x * 0.9, FLOOR_Y), 44, rng, Color("3b3f46"))
	_ceiling_lights(ci, s, 64, Color("ffe2a8"), 0.16, true)


## A lobby section of a connected lobby that has a lift shaft standing in it (U3). The same stone
## hall, but furnished only outside the shaft spans (the shaft is drawn in front of them), with
## the way in marked where people really arrive and leave: the revolving door on the group's
## first entrance, and a glazed entry with a sign on every other one. Original artwork.
static func _lobby_shared(ci: Object, s: Vector2, rng: RandomNumberGenerator, l: LobbyLayout) -> void:
	Paint.vgrad(ci, Rect2(0, CEIL, s.x, FLOOR_Y - CEIL), Color("e2d6c1"), Color("c9b89b"))
	var y := CEIL + 14.0
	while y < FLOOR_Y - 4:
		ci.draw_line(Vector2(0, y), Vector2(s.x, y), Color(0.55, 0.45, 0.32, 0.12), 1.0)
		y += 14.0
	Paint.vgrad(ci, Rect2(0, FLOOR_Y - 3, s.x, 3), Color("50555e"), Color("3a3e45"))
	_ceiling_lights(ci, s, 64, Color("ffe2a8"), 0.16, true)
	if l.entry_x >= 0.0:
		if l.door:
			_revolving_door(ci, l.entry_x)
		else:
			_entry_cue(ci, l.entry_x)
	# Furniture in the free stretches, clear of the shaft spans and of the entrance.
	for span: Vector2 in _free_spans(s, l):
		var a := span.x + 6.0
		var b := span.y - 6.0
		if b - a < 22.0:
			continue
		_plant(ci, Vector2(a + 8.0, FLOOR_Y), 36.0, rng, Color("3b3f46"))
		if b - a >= 70.0:
			var bx := (a + b) * 0.5 + 6.0
			ci.draw_rect(Rect2(bx - 16, FLOOR_Y - 13, 32, 5), Color("2f3338"))
			ci.draw_rect(Rect2(bx - 14, FLOOR_Y - 8, 2, 8), Color("2f3338"))
			ci.draw_rect(Rect2(bx + 12, FLOOR_Y - 8, 2, 8), Color("2f3338"))
			ci.draw_rect(Rect2(bx - 16, FLOOR_Y - 14, 32, 1), Color("d8a24a"))


## Stretches of the section with no shaft and no entrance (local x from, x to).
static func _free_spans(s: Vector2, l: LobbyLayout) -> Array[Vector2]:
	var blocked: Array[Vector2] = l.cover.duplicate()
	if l.entry_x >= 0.0:
		blocked.append(Vector2(l.entry_x - 26.0, l.entry_x + 26.0))
	blocked.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var out: Array[Vector2] = []
	var x := 0.0
	for blk: Vector2 in blocked:
		if blk.x > x:
			out.append(Vector2(x, blk.x))
		x = maxf(x, blk.y)
	if x < s.x:
		out.append(Vector2(x, s.x))
	return out


## Glazed revolving door (drum, canopy, floor ring) centred at x; wings are animated.
static func _revolving_door(ci: Object, cx: float) -> void:
	var drum := Rect2(cx - 20, FLOOR_Y - 60, 40, 60)
	ci.draw_rect(drum, Color(0.7, 0.86, 0.95, 0.28))
	ci.draw_line(Vector2(drum.position.x, drum.position.y), Vector2(drum.position.x, FLOOR_Y), Color("8a939d"), 2.0)
	ci.draw_line(Vector2(drum.end.x, drum.position.y), Vector2(drum.end.x, FLOOR_Y), Color("8a939d"), 2.0)
	Paint.box(ci, Rect2(drum.position.x - 5, drum.position.y - 7, drum.size.x + 10, 8), Color("2a3038"), 3)
	ci.draw_rect(Rect2(drum.position.x - 3, drum.position.y - 3, drum.size.x + 6, 1), Color("d8a24a"))
	ci.draw_rect(Rect2(drum.position.x - 4, FLOOR_Y - 2, drum.size.x + 8, 2), Color("8a939d"))
	ci.draw_line(Vector2(cx, drum.position.y), Vector2(cx, FLOOR_Y), Color("5b636c"), 1.5)
	ci.draw_rect(Rect2(cx - 13, FLOOR_Y - 1.5, 26, 1.5), Color("2f3338"))


## A second way in: a framed glazed doorway with a lit sign above it (an arrow through a door
## outline, original pictogram) and an entrance mat, centred at x.
static func _entry_cue(ci: Object, cx: float) -> void:
	var door := Rect2(cx - 14, FLOOR_Y - 52, 28, 52)
	Paint.box(ci, door.grow(2), Color("2f3338"), 1)
	ci.draw_rect(door, Color(0.72, 0.87, 0.96, 0.55))
	ci.draw_line(Vector2(cx, door.position.y), Vector2(cx, FLOOR_Y), Color("5b636c"), 1.5)
	ci.draw_rect(Rect2(cx - 5, FLOOR_Y - 28, 2, 6), Color("8a939d"))
	ci.draw_rect(Rect2(cx + 3, FLOOR_Y - 28, 2, 6), Color("8a939d"))
	var sign := Rect2(cx - 11, door.position.y - 14, 22, 10)
	Paint.box(ci, sign, Color("2f8f5b"), 2)
	ci.draw_line(Vector2(sign.position.x + 4, sign.get_center().y), Vector2(sign.end.x - 6, sign.get_center().y), Color("f3f7f2"), 1.5)
	ci.draw_line(Vector2(sign.end.x - 9, sign.position.y + 2.5), Vector2(sign.end.x - 5, sign.get_center().y), Color("f3f7f2"), 1.5)
	ci.draw_line(Vector2(sign.end.x - 9, sign.end.y - 2.5), Vector2(sign.end.x - 5, sign.get_center().y), Color("f3f7f2"), 1.5)
	ci.draw_rect(Rect2(cx - 16, FLOOR_Y - 1.5, 32, 1.5), Color("2f3338"))


static func _lobby_shared_anim(ci: Object, s: Vector2, seed_value: int, t: float, joins: int, l: LobbyLayout) -> void:
	if l.door and l.entry_x >= 0.0:
		_door_wings(ci, l.entry_x, t, seed_value)
	var phase := fposmod(t * 0.12 + (seed_value % 97) / 97.0, 1.0)
	floor_sheen(ci, s, -60.0 + phase * (s.x + 120.0), joins)


## Revolving door wings seen from the side: four panels at 90 degrees projected onto x.
static func _door_wings(ci: Object, cx: float, t: float, seed_value: int) -> void:
	var angle := t * 0.9 + seed_value * 0.01
	for k in 4:
		var a := angle + k * PI * 0.5
		var x := cx + cos(a) * 18.0
		var depth := sin(a) # > 0: front half
		var col := Color(0.92, 0.97, 1.0, 0.55) if depth > 0.0 else Color(0.55, 0.65, 0.72, 0.35)
		ci.draw_line(Vector2(x, FLOOR_Y - 58), Vector2(x, FLOOR_Y - 2), col, 2.0 if depth > 0.0 else 1.2)
		if depth > 0.0:
			ci.draw_rect(Rect2(minf(x, cx), FLOOR_Y - 58, absf(x - cx), 56), Color(1, 1, 1, 0.05))


static func _lobby_anim(ci: Object, s: Vector2, seed_value: int, t: float, joins: int = 0) -> void:
	if joins & JOIN_LEFT:
		# A lounge section: only the floor sheen, running on into its neighbours.
		var lphase := fposmod(t * 0.12 + (seed_value % 97) / 97.0, 1.0)
		floor_sheen(ci, s, -60.0 + lphase * (s.x + 120.0), joins)
		return
	# Revolving door wings seen from the side: four panels at 90 degrees projected onto x.
	var dc := Vector2(30, FLOOR_Y)
	var angle := t * 0.9 + seed_value * 0.01
	for k in 4:
		var a := angle + k * PI * 0.5
		var x := dc.x + cos(a) * 18.0
		var depth := sin(a) # > 0: front half
		var col := Color(0.92, 0.97, 1.0, 0.55) if depth > 0.0 else Color(0.55, 0.65, 0.72, 0.35)
		ci.draw_line(Vector2(x, FLOOR_Y - 58), Vector2(x, FLOOR_Y - 2), col, 2.0 if depth > 0.0 else 1.2)
		if depth > 0.0:
			ci.draw_rect(Rect2(minf(x, dc.x), FLOOR_Y - 58, absf(x - dc.x), 56), Color(1, 1, 1, 0.05))
	# Slow sheen travelling across the polished floor.
	var phase := fposmod(t * 0.12 + (seed_value % 97) / 97.0, 1.0)
	floor_sheen(ci, s, -60.0 + phase * (s.x + 120.0), joins)
	# Reception screen glow.
	var desk_cx := s.x * 0.42 + s.x * 0.18
	var g := 0.5 + 0.2 * sin(t * 1.7 + seed_value)
	ci.draw_rect(Rect2(desk_cx + 7, FLOOR_Y - 36, 12, 8), Color(0.45, 0.8, 1.0, g))


## The lobby's moving floor highlight at horizontal position `sx`, clipped to the room (to its
## full width on a side joined to the next section).
static func floor_sheen(ci: Object, s: Vector2, sx: float, joins: int = 0) -> void:
	var x0 := 0.0 if joins & JOIN_LEFT else 2.0
	var x1 := s.x if joins & JOIN_RIGHT else s.x - 2.0
	_clipped(ci, PackedVector2Array([Vector2(sx, FLOOR_Y - 3), Vector2(sx + 26, FLOOR_Y - 3),
		Vector2(sx + 18, FLOOR_Y), Vector2(sx - 8, FLOOR_Y)]),
		PackedVector2Array([Vector2(x0, FLOOR_Y - 3), Vector2(x1, FLOOR_Y - 3), Vector2(x1, FLOOR_Y), Vector2(x0, FLOOR_Y)]),
		Color(1, 1, 1, 0.22))


# --- café -------------------------------------------------------------------------------------

static func _cafe(ci: Object, s: Vector2, rng: RandomNumberGenerator) -> void:
	var wall_top := Color("efe2cc")
	Paint.vgrad(ci, Rect2(0, CEIL, s.x, FLOOR_Y - CEIL), wall_top, Color("e3d1b3"))
	# Timber wainscot.
	var wain := Rect2(0, FLOOR_Y - 30, s.x, 30)
	Paint.vgrad(ci, wain, Color("8d5b3a"), Color("6f442a"))
	var px := 6.0
	while px < s.x:
		ci.draw_line(Vector2(px, wain.position.y), Vector2(px, wain.end.y), Color(0, 0, 0, 0.15), 1.0)
		px += 12.0
	ci.draw_rect(Rect2(0, wain.position.y - 2, s.x, 2), Color("5a3622"))
	# Menu board.
	var board := Rect2(s.x * 0.55, CEIL + 10, s.x * 0.34, 30)
	Paint.box(ci, board, Color("2f3a34"), 2, Color("6f442a"), 2)
	for i in 4:
		var lw := board.size.x * rng.randf_range(0.35, 0.7)
		ci.draw_line(board.position + Vector2(6, 8 + i * 6), board.position + Vector2(6 + lw, 8 + i * 6), Color(0.95, 0.93, 0.85, 0.7), 1.0)
		ci.draw_line(board.position + Vector2(board.size.x - 14, 8 + i * 6), board.position + Vector2(board.size.x - 6, 8 + i * 6), Color("f3c66b"), 1.0)
	# Counter with marble top, espresso machine and pastry case.
	var counter := Rect2(s.x * 0.52, FLOOR_Y - 26, s.x * 0.44, 26)
	Paint.vgrad(ci, counter, Color("4a3021"), Color("38241a"))
	ci.draw_rect(Rect2(counter.position.x - 2, counter.position.y - 3, counter.size.x + 4, 3), Color("ece9e4"))
	var machine := Rect2(counter.position.x + 6, counter.position.y - 17, 18, 14)
	Paint.box(ci, machine, Color("b9c0c7"), 2)
	ci.draw_rect(Rect2(machine.position.x + 3, machine.position.y + 3, 12, 3), Color("2a2f35"))
	ci.draw_rect(Rect2(machine.position.x + 6, machine.end.y, 2, 3), Color("2a2f35"))
	var case_r := Rect2(counter.end.x - 30, counter.position.y - 14, 26, 11)
	ci.draw_rect(case_r, Color(0.8, 0.92, 1.0, 0.35))
	ci.draw_rect(case_r, Color("d9dde2"), false, 1.0)
	for i in 5:
		ci.draw_circle(Vector2(case_r.position.x + 4 + i * 4.5, case_r.end.y - 3), 1.8, ACCENTS[rng.randi() % ACCENTS.size()].lightened(0.2), true, -1.0, true)
	# Tables and chairs.
	var tables := maxi(1, int((s.x * 0.5) / 44.0))
	for i in tables:
		var tx := 22.0 + i * 44.0
		ci.draw_line(Vector2(tx, FLOOR_Y - 18), Vector2(tx, FLOOR_Y), Color("2b2b2b"), 1.5)
		ci.draw_rect(Rect2(tx - 9, FLOOR_Y - FurnitureAnchors.CAFE_TABLE_TOP, 18, 2.5), Color("d8cfc2"))
		ci.draw_rect(Rect2(tx - 4, FLOOR_Y - 1, 8, 1), Color("2b2b2b"))
		_chair_side(ci, Vector2(tx - 14, FLOOR_Y), 1.0, Color("355e5a"))
		_chair_side(ci, Vector2(tx + 14, FLOOR_Y), -1.0, Color("355e5a"))
		ci.draw_rect(Rect2(tx - 3, FLOOR_Y - 24, 5, 4), Color("f4f1ec"))
	# Stools along the counter (seats beyond the tables; see cafe_seats).
	var seats := cafe_seats(s)
	for i in range(2 * tables, seats.size()):
		var sx: float = seats[i][0]
		ci.draw_rect(Rect2(sx - 5, FLOOR_Y - STOOL_SEAT_H - 1, 10, 3), Color("355e5a"))
		ci.draw_line(Vector2(sx, FLOOR_Y - STOOL_SEAT_H + 2), Vector2(sx, FLOOR_Y), Color("2b2b2b"), 1.5)
		ci.draw_line(Vector2(sx - 4, FLOOR_Y - 6), Vector2(sx + 4, FLOOR_Y - 6), Color("2b2b2b"), 1.0)
		ci.draw_rect(Rect2(sx - 4, FLOOR_Y - 1, 8, 1), Color("2b2b2b"))
	_plant(ci, Vector2(s.x * 0.47, FLOOR_Y - 30), 22, rng, Color("c9734f"))
	_ceiling_lights(ci, s, 46, Color("ffc982"), 0.2, true, false)


## P3.2: lights and the machine's steam while open or occupied; a table's cup steams only while a
## customer sits at it.
static func _cafe_anim(ci: Object, s: Vector2, seed_value: int, t: float, light: RoomLighting.LightState = null) -> void:
	if light == null or light.lit:
		_ceiling_beams(ci, s, 46, Color("ffc982"), 0.2, true)
	var machine_x := s.x * 0.52 + 13.0
	var top_y := FLOOR_Y - 26 - 18
	if light == null or (light.steam & 1) != 0:
		_steam(ci, Vector2(machine_x, top_y), t, seed_value, 16.0)
	var tables := maxi(1, int((s.x * 0.5) / 44.0))
	for i in tables:
		if light == null or (light.steam & (1 << (1 + i))) != 0:
			_steam(ci, Vector2(22.0 + i * 44.0 - 0.5, FLOOR_Y - 25), t + i * 0.7, seed_value + i, 10.0)


static func _steam(ci: Object, origin: Vector2, t: float, seed_value: int, height: float) -> void:
	for k in 2:
		var pts := PackedVector2Array()
		var phase := t * 1.6 + k * 2.1 + seed_value * 0.37
		for j in 7:
			var f := j / 6.0
			pts.append(origin + Vector2(sin(phase + f * 5.0) * 2.0 + k * 2.0 - 1.0, -f * height))
		ci.draw_polyline(pts, Color(1, 1, 1, 0.28 + 0.12 * sin(phase)), 1.2, true)


# --- office -----------------------------------------------------------------------------------

static func _office(ci: Object, s: Vector2, rng: RandomNumberGenerator) -> void:
	Paint.vgrad(ci, Rect2(0, CEIL, s.x, FLOOR_Y - CEIL), Color("e3e8ec"), Color("cdd5dc"))
	var accent := ACCENTS[rng.randi() % ACCENTS.size()]
	# Accent wall stripe with company-neutral graphic.
	ci.draw_rect(Rect2(0, CEIL + 18, s.x * 0.62, 3), Color(accent, 0.65))
	# Carpet.
	Paint.vgrad(ci, Rect2(0, FLOOR_Y - 3, s.x, 3), Color("5f6c78"), Color("4c5761"))
	# Glass meeting room at one end (side chosen per room).
	var meet_w := WorldGrid.BAY_W * 2.6
	var left_meeting := rng.randf() < 0.5
	var meet := Rect2(4 if left_meeting else s.x - meet_w - 4, CEIL + 6, meet_w, FLOOR_Y - CEIL - 6)
	ci.draw_rect(meet, Color(0.78, 0.9, 0.98, 0.25))
	ci.draw_rect(Rect2(meet.position, Vector2(meet.size.x, 2)), Color("3a424c"))
	ci.draw_line(Vector2(meet.position.x if not left_meeting else meet.end.x, meet.position.y), Vector2(meet.position.x if not left_meeting else meet.end.x, FLOOR_Y), Color("3a424c"), 2.0)
	var wb := Rect2(meet.position.x + 10, meet.position.y + 12, meet.size.x - 20, 22)
	Paint.box(ci, wb, Color("fbfbfb"), 1, Color("9aa3ad"), 1)
	ci.draw_polyline(PackedVector2Array([wb.position + Vector2(4, 16), wb.position + Vector2(14, 10), wb.position + Vector2(24, 13), wb.position + Vector2(36, 5)]), Color(accent, 0.9), 1.2, true)
	ci.draw_rect(Rect2(meet.get_center().x - 22, FLOOR_Y - 18, 44, 3), Color("f2f2f2"))
	ci.draw_line(Vector2(meet.get_center().x, FLOOR_Y - 15), Vector2(meet.get_center().x, FLOOR_Y), Color("50565e"), 2.0)
	_chair_side(ci, Vector2(meet.get_center().x - 26, FLOOR_Y), 1.0, Color("3d4a57"))
	_chair_side(ci, Vector2(meet.get_center().x + 26, FLOOR_Y), -1.0, Color("3d4a57"))
	# Six desks with monitors in the open-plan area, in two staggered rows of three (the back
	# row a little higher and darker); desk i is worker spot i (spot_place).
	var open_start := meet.end.x + 10 if left_meeting else 10.0
	var open_end := s.x - 10 if left_meeting else meet.position.x - 8
	for d: Array in office_desks(open_start, open_end):
		_desk(ci, d[0], d[1], d[2], accent)
	_plant(ci, Vector2(open_end - 4 if left_meeting else open_start - 2, FLOOR_Y), 30, rng)
	_ceiling_lights(ci, s, 54, Color("e9f3ff"), 0.12, false, false)


## P3.2: ceiling lights while anyone is in; a desk's monitor only while its worker holds the desk
## (off: a dark screen with a faint reflection).
static func _office_anim(ci: Object, s: Vector2, seed_value: int, t: float, light: RoomLighting.LightState = null) -> void:
	if light == null or light.lit:
		_ceiling_beams(ci, s, 54, Color("e9f3ff"), 0.12, false)
	var span := _office_open_span(s, seed_value)
	var desks := office_desks(span.x, span.y)
	for i in desks.size():
		var dx: float = desks[i][0]
		var lift: float = desks[i][1]
		_office_screen(ci, Rect2(dx - 9, FLOOR_Y - lift - 33, 14, 9), i, seed_value, t, light == null or (light.screens & (1 << i)) != 0)


## One desk monitor (`on`: showing work; off: dark with a faint reflection). The screen may be
## smaller than the classic 14 x 9 (a compact desk, U4b); its contents keep inside it.
static func _office_screen(ci: Object, screen: Rect2, i: int, seed_value: int, t: float, on: bool) -> void:
	if not on:
		ci.draw_rect(screen, Color("1b2026"))
		ci.draw_line(screen.position + Vector2(2, 7) * screen.size.y / 9.0, screen.position + Vector2(6, 2) * screen.size.y / 9.0, Color(1, 1, 1, 0.08), 1.0)
		return
	var hue := 0.52 + 0.05 * sin(seed_value + i)
	ci.draw_rect(screen, Color.from_hsv(hue, 0.55, 0.55))
	var k := screen.size.y / 9.0
	var scroll := fposmod(t * 3.0 + i * 1.3 + seed_value, 4.0)
	for line in 4:
		var ly := screen.position.y + (1.5 + fposmod(line * 2.5 - scroll, 9.0)) * k
		var lw := minf((4.0 + float((line * 7 + i * 3 + seed_value) % 9)) * k, screen.size.x - 2.0 * k)
		ci.draw_line(Vector2(screen.position.x + 1.5 * k, ly), Vector2(screen.position.x + 1.5 * k + lw, ly), Color(1, 1, 1, 0.55), 0.8)
	if fposmod(t * 2.0 + i * 0.5, 1.0) < 0.5:
		ci.draw_rect(Rect2(screen.end.x - 3 * k, screen.end.y - 3 * k, 1.5 * k, 2 * k), Color.WHITE)
	Paint.glow(ci, screen.get_center() + Vector2(0, 2 * k), Vector2(14, 8) * k, Color(0.55, 0.85, 1.0, 0.12), 10)


## The open-plan span (x from, x to) of an office, matching _office's random meeting-room side.
static func _office_open_span(s: Vector2, seed_value: int) -> Vector2:
	var rng := Paint.rng_for(seed_value)
	var meet_w := WorldGrid.BAY_W * 2.6
	rng.randi() # accent (keep sequence in sync with _office)
	var left_meeting := rng.randf() < 0.5
	var meet_x := 4.0 if left_meeting else s.x - meet_w - 4
	return Vector2(meet_x + meet_w + 10, s.x - 10) if left_meeting else Vector2(10.0, meet_x - 8)


## Office desks: [centre x, rise above the floor line, shade], front row (spots 0-2) then the
## back row (spots 3-5), staggered by half a desk pitch.
static func office_desks(open_start: float, open_end: float) -> Array:
	var pitch := (open_end - open_start) / 3.0
	var out: Array = []
	for i in 3:
		out.append([open_start + pitch * (i + 0.72), 0.0, 1.0])
	for i in 3:
		out.append([open_start + pitch * (i + 0.28), OFFICE_BACK_RISE, OFFICE_BACK_SHADE])
	return out


const OFFICE_BACK_RISE := 5.0
const OFFICE_BACK_SHADE := 0.82
## Seat heights above the floor line, for the seated pose.
## Stage 2: derived from the furniture surfaces in FurnitureAnchors (the hips rest on, or just into, the seat).
const OFFICE_SEAT_H := FurnitureAnchors.OFFICE_CHAIR_TOP
const SOFA_SEAT_H := FurnitureAnchors.SOFA_SEAT_TOP - 1.0 # a cushion gives a little
const CAFE_SEAT_H := FurnitureAnchors.SIDE_CHAIR_TOP - 1.0
const STOOL_SEAT_H := FurnitureAnchors.STOOL_TOP - 1.0


static func _desk(ci: Object, dx: float, lift: float, shade: float, accent: Color) -> void:
	var fy := FLOOR_Y - lift
	var k := 1.0 - shade
	ci.draw_rect(Rect2(dx - 15, fy - FurnitureAnchors.OFFICE_DESK_TOP, 30, 2.5), Color("f4f4f2").darkened(k))
	ci.draw_line(Vector2(dx - 13, fy - 19), Vector2(dx - 13, fy), Color("4b5158").darkened(k), 1.5)
	ci.draw_line(Vector2(dx + 13, fy - 19), Vector2(dx + 13, fy), Color("4b5158").darkened(k), 1.5)
	ci.draw_rect(Rect2(dx - 10, fy - 34, 16, 11), Color("22272e"))
	ci.draw_rect(Rect2(dx - 3, fy - 23, 2, 2), Color("22272e"))
	ci.draw_rect(Rect2(dx + 8, fy - 24, 5, 3), Color(accent, 0.9).darkened(k))
	# Task chair on the right of the desk; its sitter faces the screen (spot_place).
	var cx := dx + 9
	ci.draw_rect(Rect2(cx - 5, fy - FurnitureAnchors.OFFICE_CHAIR_TOP, 10, 3), Color("2e3640").darkened(k))
	ci.draw_line(Vector2(cx + 5, fy - 24), Vector2(cx + 5, fy - 11), Color("2e3640").darkened(k), 2.5)
	ci.draw_line(Vector2(cx, fy - 9), Vector2(cx, fy - 2), Color("6b737c").darkened(k), 1.2)
	ci.draw_line(Vector2(cx - 5, fy - 1), Vector2(cx + 5, fy - 1), Color("6b737c").darkened(k), 1.2)


# --- M3 Manager's Office (look approved 8178713835: preview B, with the plaque) ------------------

## The desk chair's seat: [x, facing], for the founder's seated pose.
static func manager_seat(s: Vector2) -> Array:
	return [s.x - FounderDay.MANAGER_DESK_FROM_RIGHT * WorldGrid.BAY_W / TransportNetwork.X_UNITS_PER_BAY, -1.0]


## Shano's office (docs/M1T-M3-PROPOSAL.md §3): warm panelled walls, storage, a small meeting
## table with two chairs, and an executive desk with a computer and a name plate. `plaque`: the
## original "RBSB-TOWER" name plaque on the back wall (approved; drawn here, not any workplace
## logo); false draws the framed print of the preview's option A (tools/m3_preview.gd).
static func _manager_office(ci: Object, s: Vector2, rng: RandomNumberGenerator, plaque: bool = false) -> void:
	Paint.vgrad(ci, Rect2(0, CEIL, s.x, FLOOR_Y - CEIL), Color("ece5d8"), Color("dcd2c2"))
	# Wood wainscot with a picture rail.
	Paint.vgrad(ci, Rect2(0, FLOOR_Y - 28, s.x, 28), Color("8a6a4e"), Color("6f533c"))
	ci.draw_line(Vector2(0, FLOOR_Y - 28.5), Vector2(s.x, FLOOR_Y - 28.5), Color("b38f66"), 1.0)
	var px := 12.0
	while px + 18.0 <= s.x - 4.0:
		ci.draw_rect(Rect2(px, FLOOR_Y - 24, 18, 18), Color(0, 0, 0, 0.07))
		px += 24.0
	# Rug and floor.
	Paint.vgrad(ci, Rect2(0, FLOOR_Y - 3, s.x, 3), Color("6b4f3a"), Color("573f2e"))
	ci.draw_rect(Rect2(40, FLOOR_Y - 2, 64, 2), Color("9b3b34"))
	# Storage: a tall cabinet with shelves of binders and a closed lower cupboard.
	var cab := Rect2(8, CEIL + 16, 30, FLOOR_Y - CEIL - 16)
	Paint.box(ci, cab, Color("5d4634"), 1, Color("3e2e22"), 1)
	for i in 3:
		var sy := cab.position.y + 6 + i * 13
		ci.draw_rect(Rect2(cab.position.x + 2, sy + 10, cab.size.x - 4, 1.5), Color("3e2e22"))
		var bx := cab.position.x + 3
		while bx < cab.end.x - 5:
			var bw := 3.0 + float(rng.randi() % 3)
			ci.draw_rect(Rect2(bx, sy + 1 + float(rng.randi() % 2), bw, 9), ACCENTS[rng.randi() % ACCENTS.size()].darkened(0.25))
			bx += bw + 1
	ci.draw_rect(Rect2(cab.position.x + 2, FLOOR_Y - 26, cab.size.x - 4, 24), Color("6e5440"))
	ci.draw_line(Vector2(cab.get_center().x, FLOOR_Y - 25), Vector2(cab.get_center().x, FLOOR_Y - 3), Color("3e2e22"), 1.0)
	# Meeting table with two chairs facing in.
	var mx := 72.0
	ci.draw_rect(Rect2(mx - 20, FLOOR_Y - 19, 40, 3), Color("7a5a40"))
	ci.draw_line(Vector2(mx, FLOOR_Y - 16), Vector2(mx, FLOOR_Y - 1), Color("4b3a2c"), 2.0)
	ci.draw_line(Vector2(mx - 7, FLOOR_Y - 1), Vector2(mx + 7, FLOOR_Y - 1), Color("4b3a2c"), 1.5)
	ci.draw_rect(Rect2(mx - 4, FLOOR_Y - 22, 7, 3), Color("f4f1ea")) # papers
	_chair_side(ci, Vector2(mx - 27, FLOOR_Y), 1.0, Color("6b2f2a"))
	_chair_side(ci, Vector2(mx + 27, FLOOR_Y), -1.0, Color("6b2f2a"))
	_plant(ci, Vector2(s.x - 16, FLOOR_Y), 30, rng, Color("c9b79c"))
	# Executive desk: wood top and modesty panel, a larger monitor, a lamp and a name plate.
	var dx := s.x - 58.0
	ci.draw_rect(Rect2(dx - 26, FLOOR_Y - FurnitureAnchors.MANAGER_DESK_TOP, 52, 3), Color("8c6a4c"))
	Paint.vgrad(ci, Rect2(dx - 24, FLOOR_Y - 20, 48, 18), Color("6f533c"), Color("5a4331"))
	ci.draw_rect(Rect2(dx - 24, FLOOR_Y - 2, 48, 2), Color("3e2e22"))
	ci.draw_rect(Rect2(dx - 12, FLOOR_Y - 38, 22, 13), Color("22272e"))
	ci.draw_rect(Rect2(dx - 2, FLOOR_Y - 25, 2, 2), Color("22272e"))
	ci.draw_line(Vector2(dx - 21, FLOOR_Y - 23), Vector2(dx - 19, FLOOR_Y - 33), Color("2b2b2b"), 1.2)
	ci.draw_line(Vector2(dx - 19, FLOOR_Y - 33), Vector2(dx - 15, FLOOR_Y - 35), Color("2b2b2b"), 1.2)
	ci.draw_rect(Rect2(dx - 17, FLOOR_Y - 37, 5, 3), Color("d9b64a"))
	var plate := Rect2(dx - 13, FLOOR_Y - 15, 26, 6)
	Paint.box(ci, plate, Color("1f2329"), 1, Color("c9a447"), 1)
	var name_h := 3.5
	Paint.block_text(ci, Vector2(plate.get_center().x - Paint.block_text_width("SHANO", name_h) * 0.5, plate.position.y + 1.25), "SHANO", name_h, Color("e2c160"))
	# His chair behind the desk, facing the screen (manager_seat).
	var seat: Array = manager_seat(s)
	var cx: float = seat[0]
	ci.draw_rect(Rect2(cx - 6, FLOOR_Y - FurnitureAnchors.MANAGER_CHAIR_TOP, 12, 3), Color("2a2420"))
	ci.draw_line(Vector2(cx + 6, FLOOR_Y - 30), Vector2(cx + 6, FLOOR_Y - 12), Color("2a2420"), 3.0)
	ci.draw_line(Vector2(cx, FLOOR_Y - 10), Vector2(cx, FLOOR_Y - 2), Color("6b737c"), 1.2)
	ci.draw_line(Vector2(cx - 6, FLOOR_Y - 1), Vector2(cx + 6, FLOOR_Y - 1), Color("6b737c"), 1.2)
	if plaque:
		var pq := Rect2(dx - 34, CEIL + 27, 64, 13)
		Paint.box(ci, pq, Color("2a2622"), 2, Color("d4af37"), 1)
		ci.draw_rect(Rect2(pq.position.x + 3, pq.position.y + 3, 2, pq.size.y - 6), Color("d4af37"))
		var sign_h := 6.0
		var tx := pq.position.x + 6 + (pq.size.x - 9 - Paint.block_text_width("RBSB-TOWER", sign_h)) * 0.5
		Paint.block_text(ci, Vector2(tx, pq.position.y + (pq.size.y - sign_h) * 0.5), "RBSB-TOWER", sign_h, Color("e8c766"))
	else:
		# A framed (abstract, original) tower print in the same place.
		var fr := Rect2(dx - 12, CEIL + 22, 24, 20)
		Paint.box(ci, fr, Color("f2eee6"), 1, Color("4a3a2c"), 1)
		for i in 4:
			ci.draw_rect(Rect2(fr.position.x + 5 + i * 4, fr.end.y - 4 - (6 + i * 3), 3, 6 + i * 3), Color("6c8ed8").darkened(0.1 * i))
	_ceiling_lights(ci, s, 64, Color("fff1d8"), 0.12, true, false)


## P3.2-style: ceiling light while he is in; his screen only while he is at the desk.
static func _manager_office_anim(ci: Object, s: Vector2, seed_value: int, t: float, at_desk: bool, lit: bool) -> void:
	if lit:
		_ceiling_beams(ci, s, 64, Color("fff1d8"), 0.12, true)
	var dx := s.x - 58.0
	_office_screen(ci, Rect2(dx - 11, FLOOR_Y - 37, 20, 11), 0, seed_value, t, at_desk)


## Café seats: [x, facing, seat height]: two per table, then stools along the counter.
static func cafe_seats(s: Vector2) -> Array:
	var out: Array = []
	var tables := maxi(1, int((s.x * 0.5) / 44.0))
	for i in tables:
		var tx := 22.0 + i * 44.0
		out.append([tx - 14.0, 1.0, CAFE_SEAT_H])
		out.append([tx + 14.0, -1.0, CAFE_SEAT_H])
	var c0 := s.x * 0.52
	var cw := s.x * 0.44
	var stools := maxi(0, RoomSpots.CAFE_SEATS - out.size())
	for i in stools:
		out.append([c0 + cw * (i + 0.5) / stools, -1.0 if i % 2 == 0 else 1.0, STOOL_SEAT_H])
	return out


## Where spot `spot` of a room is, in room-local coordinates:
## [feet Vector2, facing, seat height (0 = standing), shade]. The same numbering as RoomSpots;
## positions match the furniture drawn for the room (the same seed). Café spots past the seats
## are standing places along the counter, a little further back, repeating if very crowded.
static func spot_place(type_id: String, s: Vector2, seed_value: int, spot: int, room_layout: RoomLayout = null) -> Array:
	if room_layout != null:
		return room_layout.spot(spot)
	match type_id:
		"office":
			var span := _office_open_span(s, seed_value)
			var desks := office_desks(span.x, span.y)
			var d: Array = desks[clampi(spot, 0, desks.size() - 1)]
			return [Vector2(d[0] + 9.0, FLOOR_Y - d[1]), -1.0, OFFICE_SEAT_H, d[2]]
		"apartment":
			var bay := WorldGrid.BAY_W
			match spot:
				0:
					return [Vector2(bay * 0.5 + 18.0, FLOOR_Y), 1.0, SOFA_SEAT_H, 1.0]
				1:
					return [Vector2(bay * 0.5 + 44.0, FLOOR_Y), 1.0, SOFA_SEAT_H, 1.0]
				_:
					return [Vector2(bay * 5.0 + 4.0 + 26.0, FLOOR_Y), -1.0, 0.0, 1.0]
		"cafe":
			var seats := cafe_seats(s)
			if spot < seats.size():
				var c: Array = seats[spot]
				return [Vector2(c[0], FLOOR_Y), c[1], c[2], 1.0]
			var k := spot - seats.size()
			var c0 := s.x * 0.52
			var row := (k / 9) % 2
			return [Vector2(c0 + 6.0 + (k % 9) * 9.0 + row * 4.5, FLOOR_Y - 4.0 - row * 2.0), -1.0, 0.0, 0.88 - row * 0.06]
	return [Vector2(s.x * 0.5, FLOOR_Y), 1.0, 0.0, 1.0]


# --- apartment --------------------------------------------------------------------------------

## Stage 2: a sofa's seat (its cushion's top is FurnitureAnchors.SOFA_SEAT_TOP above the floor, 4 px of legs
## below it) and its back, which stands behind the seat up to SOFA_BACK_TOP.
static func _sofa_seat(x: float, w: float) -> Rect2:
	return Rect2(x, FLOOR_Y - FurnitureAnchors.SOFA_SEAT_TOP, w, FurnitureAnchors.SOFA_SEAT_TOP - 4.0)


static func _sofa_back(seat: Rect2) -> Rect2:
	var top := FLOOR_Y - FurnitureAnchors.SOFA_BACK_TOP
	return Rect2(seat.position.x, top, seat.size.x, seat.position.y + 6.0 - top)


## A flat's colours: [wall top, wall bottom, sofa]. Which one a flat has is its seed's first draw
## (apartment_palette_index), so the 2.5D interiors give each flat the same colours as Classic.
const APARTMENT_PALETTES: Array[Array] = [
	[Color("ede6da"), Color("dcd2c1"), Color("8a6a55")],
	[Color("e4e9e1"), Color("d0d9cd"), Color("5b6f8a")],
	[Color("efe0dc"), Color("dfcac4"), Color("6a7d5c")],
]


static func apartment_palette_index(seed_value: int) -> int:
	return Paint.rng_for(seed_value).randi() % APARTMENT_PALETTES.size()


static func _apartment(ci: Object, s: Vector2, rng: RandomNumberGenerator) -> void:
	var pal: Array = APARTMENT_PALETTES[rng.randi() % APARTMENT_PALETTES.size()]
	var wall_a: Color = pal[0]
	var wall_b: Color = pal[1]
	var sofa_c: Color = pal[2]
	Paint.vgrad(ci, Rect2(0, CEIL, s.x, FLOOR_Y - CEIL), wall_a, wall_b)
	# Timber floor.
	Paint.vgrad(ci, Rect2(0, FLOOR_Y - 3, s.x, 3), Color("a47d56"), Color("85613f"))
	var bay := WorldGrid.BAY_W
	var living_end := bay * 5.0
	var kitchen_end := bay * 8.0
	# Interior partitions with door openings.
	for wx: float in [living_end, kitchen_end]:
		ci.draw_rect(Rect2(wx - 2, CEIL, 4, FLOOR_Y - CEIL - 62), Color("bfb6a8"))
		ci.draw_rect(Rect2(wx - 2, FLOOR_Y - 62, 4, 2), Color("a69c8c"))
	# Living room: rear window, sofa, rug, coffee table, TV unit, floor lamp, shelves.
	_window(ci, apartment_windows()[0])
	ci.draw_rect(Rect2(bay * 0.6, FLOOR_Y - 3, bay * 3.6, 2), Color(sofa_c.lightened(0.45), 0.9))
	var sofa := _sofa_seat(bay * 0.5, 62)
	Paint.box(ci, _sofa_back(sofa), sofa_c.darkened(0.1), 4)
	Paint.box(ci, sofa, sofa_c, 4)
	ci.draw_rect(Rect2(sofa.position.x + 3, sofa.end.y, 3, 4), Color("3a2e24"))
	ci.draw_rect(Rect2(sofa.end.x - 6, sofa.end.y, 3, 4), Color("3a2e24"))
	ci.draw_circle(Vector2(sofa.position.x + 12, sofa.position.y - 2), 4, ACCENTS[rng.randi() % ACCENTS.size()], true, -1.0, true)
	ci.draw_rect(Rect2(sofa.end.x + 10, FLOOR_Y - 11, 26, 3), Color("6b4a33"))
	ci.draw_rect(Rect2(sofa.end.x + 12, FLOOR_Y - 8, 2, 8), Color("6b4a33"))
	ci.draw_rect(Rect2(sofa.end.x + 32, FLOOR_Y - 8, 2, 8), Color("6b4a33"))
	# TV unit and screen on the partition side.
	ci.draw_rect(Rect2(living_end - 46, FLOOR_Y - 12, 40, 12), Color("3a3f46"))
	ci.draw_rect(Rect2(living_end - 42, FLOOR_Y - 42, 32, 20), Color("15181c"))
	# Floor lamp (glow kept inside the room).
	var lamp_x := 12.0
	ci.draw_line(Vector2(lamp_x, FLOOR_Y), Vector2(lamp_x, FLOOR_Y - 46), Color("2d2d2d"), 1.5)
	Paint.colored_polygon(ci, PackedVector2Array([Vector2(lamp_x - 7, FLOOR_Y - 46), Vector2(lamp_x + 7, FLOOR_Y - 46), Vector2(lamp_x + 4, FLOOR_Y - 56), Vector2(lamp_x - 4, FLOOR_Y - 56)]), Color("f1e3c6"))
	# (its glow is drawn by _apartment_anim while the flat is lit, P3.2)
	# Kitchen: base and wall cabinets, hob, fridge.
	var k0 := living_end + 4
	var kw := kitchen_end - living_end - 8
	ci.draw_rect(Rect2(k0, FLOOR_Y - 24, kw - 22, 24), Color("f3f1ec"))
	ci.draw_rect(Rect2(k0 - 1, FLOOR_Y - 26, kw - 20, 2), Color("3b3f45"))
	for i in 3:
		ci.draw_line(Vector2(k0 + (kw - 22) * (i + 1) / 3.0, FLOOR_Y - 23), Vector2(k0 + (kw - 22) * (i + 1) / 3.0, FLOOR_Y - 1), Color(0, 0, 0, 0.12), 1.0)
	ci.draw_rect(Rect2(k0, CEIL + 12, kw - 22, 18), Color("f3f1ec"))
	ci.draw_rect(Rect2(k0, CEIL + 30, kw - 22, 1), Color(0, 0, 0, 0.12))
	ci.draw_rect(Rect2(k0 + 8, FLOOR_Y - 28, 14, 2), Color("1e2226"))
	ci.draw_rect(Rect2(k0 + 30, FLOOR_Y - 34, 8, 8), Color(sofa_c, 0.85))
	var fridge := Rect2(kitchen_end - 24, FLOOR_Y - 60, 18, 60)
	Paint.box(ci, fridge, Color("dfe3e7"), 2, Color("b7bec6"), 1)
	ci.draw_line(Vector2(fridge.position.x, fridge.position.y + 22), Vector2(fridge.end.x, fridge.position.y + 22), Color("b7bec6"), 1.0)
	ci.draw_line(Vector2(fridge.position.x + 3, fridge.position.y + 8), Vector2(fridge.position.x + 3, fridge.position.y + 16), Color("8a929b"), 1.5)
	# Bedroom: bed, headboard, side table with lamp, wardrobe, rear window.
	var b0 := kitchen_end + 4
	_window(ci, apartment_windows()[1])
	var bed := Rect2(b0 + 8, FLOOR_Y - FurnitureAnchors.BED_TOP, 66, FurnitureAnchors.BED_TOP - 4.0)
	ci.draw_rect(Rect2(bed.position.x - 4, FLOOR_Y - 34, 5, 34), Color("6b4a33"))
	Paint.box(ci, bed, Color("f5f2ec"), 3)
	Paint.box(ci, Rect2(bed.position.x + 22, bed.position.y - 2, bed.size.x - 22, 9), ACCENTS[rng.randi() % ACCENTS.size()].lightened(0.25), 3)
	Paint.box(ci, Rect2(bed.position.x + 2, bed.position.y - 6, 16, 7), Color("ffffff"), 3)
	ci.draw_rect(Rect2(bed.position.x, FLOOR_Y - 4, 66, 4), Color("6b4a33"))
	var nx := bed.end.x + 6
	ci.draw_rect(Rect2(nx, FLOOR_Y - 14, 12, 14), Color("8a6447"))
	ci.draw_line(Vector2(nx + 6, FLOOR_Y - 14), Vector2(nx + 6, FLOOR_Y - 21), Color("2d2d2d"), 1.0)
	Paint.colored_polygon(ci, PackedVector2Array([Vector2(nx + 1, FLOOR_Y - 21), Vector2(nx + 11, FLOOR_Y - 21), Vector2(nx + 9, FLOOR_Y - 28), Vector2(nx + 3, FLOOR_Y - 28)]), Color("f1e3c6"))
	var wardrobe := Rect2(s.x - 30, FLOOR_Y - 64, 24, 64)
	Paint.box(ci, wardrobe, Color("cbb79c"), 1, Color("a8916f"), 1)
	ci.draw_line(Vector2(wardrobe.get_center().x, wardrobe.position.y + 2), Vector2(wardrobe.get_center().x, wardrobe.end.y - 2), Color("a8916f"), 1.0)
	_ceiling_lights(ci, s, 70, Color("ffe3b3"), 0.1, false, false)


## RL1: the colour of a flat's duvet (the same random sequence as _apartment and
## _apartment_covered), so a sleeper's covers match the bed they lie in.
static func apartment_duvet(seed_value: int, room_layout: RoomLayout = null) -> Color:
	var rng := Paint.rng_for(seed_value)
	rng.randi() # palette
	if room_layout == null:
		rng.randi() # sofa cushion
		return ACCENTS[rng.randi() % ACCENTS.size()].lightened(0.25)
	if room_layout.compact:
		return Color("e8e2d6")
	for it: RoomLayout.Item in room_layout.items: # in drawing order; the kitchen draws nothing random
		if it.kind == "living":
			rng.randi()
		elif it.kind == "bedroom":
			return ACCENTS[rng.randi() % ACCENTS.size()].lightened(0.25)
	return Color("e8e2d6")


## The glass of a flat's living-room and bedroom windows, relative to the room (P3.2 darkens them
## after dusk, LightingLayer).
static func apartment_windows() -> Array[Rect2]:
	var bay := WorldGrid.BAY_W
	return [Rect2(bay * 1.2, CEIL + 10, bay * 2.2, 40), Rect2(bay * 8.0 + 4 + bay * 1.6, CEIL + 10, bay * 1.6, 36)]


static func _window(ci: Object, r: Rect2) -> void:
	Paint.vgrad(ci, r, Color("8fc3e8"), Color("d9ecf5"))
	Paint.colored_polygon(ci, PackedVector2Array([r.position + Vector2(r.size.x * 0.1, r.size.y), r.position + Vector2(r.size.x * 0.3, r.size.y * 0.55),
		r.position + Vector2(r.size.x * 0.55, r.size.y * 0.8), r.position + Vector2(r.size.x * 0.8, r.size.y * 0.5), r.end]), Color(0.42, 0.55, 0.68, 0.55))
	ci.draw_rect(r, Color("f4f1ea"), false, 2.0)
	ci.draw_line(Vector2(r.get_center().x, r.position.y), Vector2(r.get_center().x, r.end.y), Color("f4f1ea"), 1.5)
	ci.draw_rect(Rect2(r.position.x - 3, r.end.y, r.size.x + 6, 2), Color("f4f1ea"))


## P3.2: ceiling lights and lamps while a resident is home and awake; the TV only while an awake
## resident sits on the sofa; the curtains move only while someone is home and awake.
static func _apartment_anim(ci: Object, s: Vector2, seed_value: int, t: float, light: RoomLighting.LightState = null) -> void:
	var bay := WorldGrid.BAY_W
	var living_end := bay * 5.0
	if light == null or light.lit:
		_ceiling_beams(ci, s, 70, Color("ffe3b3"), 0.1, false)
	# RL1: the floor lamp while the living room is lit, the bedside lamp while someone is up in
	# the bedroom (RoomLighting.lamps).
	if light == null or (light.lamps & RoomLighting.LAMP_FLOOR) != 0:
		Paint.glow(ci, Vector2(12.0, FLOOR_Y - 46), Vector2(10, 12), Color(1.0, 0.85, 0.55, 0.35), 14)
	if light == null or (light.lamps & RoomLighting.LAMP_BEDSIDE) != 0:
		var nx := bay * 8.0 + 4 + 8 + 66 + 6
		Paint.glow(ci, Vector2(nx + 6, FLOOR_Y - 22), Vector2(14, 9), Color(1.0, 0.85, 0.55, 0.3), 12)
	_curtains(ci, seed_value, t, light == null or light.animated)
	if light != null and (light.screens & 1) == 0:
		return # TV off: the static picture shows its dark screen
	# Television: shifting colours and a soft spill of light.
	var tv := Rect2(living_end - 41, FLOOR_Y - 41, 30, 18)
	var hue := fposmod(t * 0.05 + seed_value * 0.13, 1.0)
	var flicker := 0.75 + 0.15 * sin(t * 7.3 + seed_value) + 0.1 * sin(t * 13.1)
	ci.draw_rect(tv, Color.from_hsv(hue, 0.45, flicker * 0.85))
	ci.draw_rect(Rect2(tv.position.x + 2, tv.position.y + 10, 26 * (0.5 + 0.5 * sin(t * 0.9)), 3), Color(1, 1, 1, 0.25))
	Paint.glow(ci, tv.get_center() + Vector2(0, 8), Vector2(42, 20), Color.from_hsv(hue, 0.4, 1.0, 0.12 * flicker), 14)


## Curtains at the living-room window: drifting while `moving`, still otherwise.
static func _curtains(ci: Object, seed_value: int, t: float, moving: bool) -> void:
	var bay := WorldGrid.BAY_W
	var wx := bay * 1.2
	var sway := sin(t * 0.8 + seed_value) * 1.5 if moving else 0.0
	for side in 2:
		var x0 := wx - 4 if side == 0 else wx + bay * 2.2 - 6
		Paint.colored_polygon(ci, PackedVector2Array([Vector2(x0, CEIL + 8), Vector2(x0 + 10, CEIL + 8),
			Vector2(x0 + 10 + sway, CEIL + 52), Vector2(x0 + sway, CEIL + 52)]), Color(0.96, 0.94, 0.9, 0.9))
		ci.draw_line(Vector2(x0 + 5, CEIL + 9), Vector2(x0 + 5 + sway, CEIL + 51), Color(0, 0, 0, 0.07), 1.0)
	ci.draw_line(Vector2(wx - 6, CEIL + 8), Vector2(wx + bay * 2.2 + 6, CEIL + 8), Color("5a5048"), 1.5)


# --- U4b: rooms crossed by lift shafts ----------------------------------------------------------
# The shaft is drawn in front of the room (TowerView.shafts_root), so walls, floor and ceiling run
# the full width as usual; only the furniture is re-laid, unit by unit, in the uncovered
# stretches (RoomLayout). Each unit is drawn at x = 0 in its own coordinates and mapped onto its
# place and scale by _Scaled. Original artwork.

## Forwards drawing calls, mapping a unit's own coordinates onto its RoomLayout.Item (scaled
## about the unit's centre and the floor line).
class _Scaled:
	var ci: Object
	var it: RoomLayout.Item

	func _init(p_ci: Object, p_it: RoomLayout.Item) -> void:
		ci = p_ci
		it = p_it

	func _p(v: Vector2) -> Vector2:
		return RoomLayout.map(it, v)

	func _w(width: float) -> float:
		return maxf(width * it.scale, 1.0) if width > 0.0 else width

	func draw_rect(r: Rect2, color: Color, filled: bool = true, width: float = -1.0, aa: bool = false) -> void:
		var a := _p(r.position)
		ci.draw_rect(Rect2(a, _p(r.end) - a).abs(), color, filled, _w(width), aa)

	func draw_line(a: Vector2, b: Vector2, color: Color, width: float = -1.0, aa: bool = false) -> void:
		ci.draw_line(_p(a), _p(b), color, _w(width), aa)

	func draw_circle(c: Vector2, radius: float, color: Color, filled: bool = true, width: float = -1.0, aa: bool = false) -> void:
		ci.draw_circle(_p(c), radius * it.scale, color, filled, _w(width), aa)

	func draw_polyline(pts: PackedVector2Array, color: Color, width: float = -1.0, aa: bool = false) -> void:
		ci.draw_polyline(_map(pts), color, _w(width), aa)

	func add_triangles(indices: PackedInt32Array, pts: PackedVector2Array, colors: PackedColorArray) -> void:
		if ci is CanvasItem:
			RenderingServer.canvas_item_add_triangle_array((ci as CanvasItem).get_canvas_item(), indices, _map(pts), colors)
		else:
			ci.call("add_triangles", indices, _map(pts), colors)

	func draw_style_box(sb: StyleBox, r: Rect2) -> void:
		var a := _p(r.position)
		ci.draw_style_box(sb, Rect2(a, _p(r.end) - a))

	func _map(pts: PackedVector2Array) -> PackedVector2Array:
		var out := PackedVector2Array()
		out.resize(pts.size())
		for i in pts.size():
			out[i] = _p(pts[i])
		return out


static func _covered(ci: Object, s: Vector2, rng: RandomNumberGenerator, l: RoomLayout) -> void:
	match l.type_id:
		"office":
			_office_covered(ci, s, rng, l)
		"cafe":
			_cafe_covered(ci, s, rng, l)
		"apartment":
			_apartment_covered(ci, s, rng, l)
	for n: Vector2 in l.niches:
		var w := n.y - n.x - 2.0 * RoomLayout.MARGIN
		if w >= RoomLayout.NICHE_MIN:
			_plant(ci, Vector2((n.x + n.y) * 0.5, FLOOR_Y), clampf(w * 1.1, 20.0, 40.0), rng, Color("6f6a62"))
	if l.entry_x >= 0.0:
		_room_entry_sign(ci, l.entry_x)


## The way in of a crossed room, where people really arrive and leave (U4 §15.1): a small lit sign
## under the ceiling (a door outline with an arrow, original pictogram) and a mat on the floor.
static func _room_entry_sign(ci: Object, cx: float) -> void:
	var sign := Rect2(cx - 8, CEIL + 1, 16, 8)
	Paint.box(ci, sign, Color("2f8f5b"), 2)
	ci.draw_rect(Rect2(sign.position.x + 3, sign.position.y + 2, 4, 5), Color("f3f7f2"), false, 1.0)
	ci.draw_line(Vector2(cx, sign.get_center().y), Vector2(sign.end.x - 3, sign.get_center().y), Color("f3f7f2"), 1.0)
	ci.draw_rect(Rect2(cx - 9, FLOOR_Y - 1.2, 18, 1.2), Color(0.18, 0.2, 0.22, 0.8))


static func _office_covered(ci: Object, s: Vector2, rng: RandomNumberGenerator, l: RoomLayout) -> void:
	Paint.vgrad(ci, Rect2(0, CEIL, s.x, FLOOR_Y - CEIL), Color("e3e8ec"), Color("cdd5dc"))
	var accent := ACCENTS[rng.randi() % ACCENTS.size()]
	ci.draw_rect(Rect2(0, CEIL + 18, s.x, 3), Color(accent, 0.65))
	Paint.vgrad(ci, Rect2(0, FLOOR_Y - 3, s.x, 3), Color("5f6c78"), Color("4c5761"))
	if l.compact:
		# The bench row: one long shared desk, a laptop and a stool at every place.
		var u := l.usable(l.compact_stretch)
		ci.draw_rect(Rect2(u.x, FLOOR_Y - FurnitureAnchors.OFFICE_DESK_TOP, u.y - u.x, 2.5), Color("f4f4f2"))
		ci.draw_line(Vector2(u.x + 1, FLOOR_Y - 19), Vector2(u.x + 1, FLOOR_Y), Color("4b5158"), 1.5)
		ci.draw_line(Vector2(u.y - 1, FLOOR_Y - 19), Vector2(u.y - 1, FLOOR_Y), Color("4b5158"), 1.5)
		for i in 6:
			var x: float = (l.spot(i)[0] as Vector2).x
			ci.draw_rect(Rect2(x - 3, FLOOR_Y - 27, 6, 5), Color("22272e"))
			ci.draw_rect(Rect2(x - 2.5, FLOOR_Y - OFFICE_SEAT_H, 5, 2), Color("2e3640"))
			ci.draw_line(Vector2(x, FLOOR_Y - OFFICE_SEAT_H + 2), Vector2(x, FLOOR_Y), Color("6b737c"), 1.0)
	else:
		for back in [false, true]:
			for it: RoomLayout.Item in l.items:
				var sc := _Scaled.new(ci, it)
				_desk(sc, -10.5 if back else 10.5, OFFICE_BACK_RISE if back else 0.0, OFFICE_BACK_SHADE if back else 1.0, accent)
	_ceiling_lights(ci, s, 54, Color("e9f3ff"), 0.12, false, false)


static func _cafe_covered(ci: Object, s: Vector2, rng: RandomNumberGenerator, l: RoomLayout) -> void:
	Paint.vgrad(ci, Rect2(0, CEIL, s.x, FLOOR_Y - CEIL), Color("efe2cc"), Color("e3d1b3"))
	var wain := Rect2(0, FLOOR_Y - 30, s.x, 30)
	Paint.vgrad(ci, wain, Color("8d5b3a"), Color("6f442a"))
	var px := 6.0
	while px < s.x:
		ci.draw_line(Vector2(px, wain.position.y), Vector2(px, wain.end.y), Color(0, 0, 0, 0.15), 1.0)
		px += 12.0
	ci.draw_rect(Rect2(0, wain.position.y - 2, s.x, 2), Color("5a3622"))
	# Menu board over the widest stretch.
	var widest := l.usable(0)
	for i in l.stretches.size():
		var u := l.usable(i)
		if u.y - u.x > widest.y - widest.x:
			widest = u
	if widest.y - widest.x >= 40.0:
		var bw := minf((widest.y - widest.x) * 0.6, 66.0)
		var board := Rect2((widest.x + widest.y - bw) * 0.5, CEIL + 10, bw, 30)
		Paint.box(ci, board, Color("2f3a34"), 2, Color("6f442a"), 2)
		for i in 4:
			var lw := (board.size.x - 22.0) * rng.randf_range(0.45, 0.9)
			ci.draw_line(board.position + Vector2(6, 8 + i * 6), board.position + Vector2(6 + lw, 8 + i * 6), Color(0.95, 0.93, 0.85, 0.7), 1.0)
			ci.draw_line(board.position + Vector2(board.size.x - 12, 8 + i * 6), board.position + Vector2(board.size.x - 6, 8 + i * 6), Color("f3c66b"), 1.0)
	if l.compact:
		# A standing ledge along the wall for every guest, with a small machine at its end.
		var u := l.usable(l.compact_stretch)
		ci.draw_rect(Rect2(u.x, FLOOR_Y - 34, u.y - u.x, 3), Color("ece9e4"))
		ci.draw_rect(Rect2(u.x, FLOOR_Y - 31, u.y - u.x, 1), Color("5a3622"))
	else:
		var runs := l.counter_runs()
		for r: Vector2 in runs:
			var counter := Rect2(r.x, FLOOR_Y - 26, r.y - r.x, 26)
			Paint.vgrad(ci, counter, Color("4a3021"), Color("38241a"))
			ci.draw_rect(Rect2(counter.position.x - 1, counter.position.y - 3, counter.size.x + 2, 3), Color("ece9e4"))
		var m := _cafe_machine(l)
		if m.x >= 0.0:
			var machine := Rect2(m.x - 9, FLOOR_Y - 26 - 17, 18, 14)
			Paint.box(ci, machine, Color("b9c0c7"), 2)
			ci.draw_rect(Rect2(machine.position.x + 3, machine.position.y + 3, 12, 3), Color("2a2f35"))
			ci.draw_rect(Rect2(machine.position.x + 6, machine.end.y, 2, 3), Color("2a2f35"))
		if not runs.is_empty() and runs[0].y - runs[0].x >= 64.0:
			var case_r := Rect2(runs[0].y - 30, FLOOR_Y - 26 - 14, 26, 11)
			ci.draw_rect(case_r, Color(0.8, 0.92, 1.0, 0.35))
			ci.draw_rect(case_r, Color("d9dde2"), false, 1.0)
			for i in 5:
				ci.draw_circle(Vector2(case_r.position.x + 4 + i * 4.5, case_r.end.y - 3), 1.8, ACCENTS[rng.randi() % ACCENTS.size()].lightened(0.2), true, -1.0, true)
		for it: RoomLayout.Item in l.items:
			var sc := _Scaled.new(ci, it)
			if it.kind == "table":
				sc.draw_line(Vector2(0, FLOOR_Y - 18), Vector2(0, FLOOR_Y), Color("2b2b2b"), 1.5)
				sc.draw_rect(Rect2(-9, FLOOR_Y - FurnitureAnchors.CAFE_TABLE_TOP, 18, 2.5), Color("d8cfc2"))
				sc.draw_rect(Rect2(-4, FLOOR_Y - 1, 8, 1), Color("2b2b2b"))
				_chair_side(sc, Vector2(-14, FLOOR_Y), 1.0, Color("355e5a"))
				_chair_side(sc, Vector2(14, FLOOR_Y), -1.0, Color("355e5a"))
				sc.draw_rect(Rect2(-3, FLOOR_Y - 24, 5, 4), Color("f4f1ec"))
			else:
				sc.draw_rect(Rect2(-5, FLOOR_Y - STOOL_SEAT_H - 1, 10, 3), Color("355e5a"))
				sc.draw_line(Vector2(0, FLOOR_Y - STOOL_SEAT_H + 2), Vector2(0, FLOOR_Y), Color("2b2b2b"), 1.5)
				sc.draw_line(Vector2(-4, FLOOR_Y - 6), Vector2(4, FLOOR_Y - 6), Color("2b2b2b"), 1.0)
				sc.draw_rect(Rect2(-4, FLOOR_Y - 1, 8, 1), Color("2b2b2b"))
	_ceiling_lights(ci, s, 46, Color("ffc982"), 0.2, true, false)


## The espresso machine's centre on the longest counter (x -1 when there is no room for it).
static func _cafe_machine(l: RoomLayout) -> Vector2:
	if l.compact:
		var u := l.usable(l.compact_stretch)
		return Vector2(-1, 0) if u.y - u.x < 24.0 else Vector2(u.x + 9.0, FLOOR_Y - 34 - 1)
	var runs := l.counter_runs()
	if runs.is_empty() or runs[0].y - runs[0].x < 20.0:
		return Vector2(-1, 0)
	return Vector2(runs[0].x + 10.0, FLOOR_Y - 26 - 18)


static func _apartment_covered(ci: Object, s: Vector2, rng: RandomNumberGenerator, l: RoomLayout) -> void:
	var palettes: Array[Array] = [
		[Color("ede6da"), Color("dcd2c1"), Color("8a6a55")],
		[Color("e4e9e1"), Color("d0d9cd"), Color("5b6f8a")],
		[Color("efe0dc"), Color("dfcac4"), Color("6a7d5c")],
	]
	var pal: Array = palettes[rng.randi() % palettes.size()]
	var sofa_c: Color = pal[2]
	Paint.vgrad(ci, Rect2(0, CEIL, s.x, FLOOR_Y - CEIL), pal[0], pal[1])
	Paint.vgrad(ci, Rect2(0, FLOOR_Y - 3, s.x, 3), Color("a47d56"), Color("85613f"))
	if l.compact:
		# A studio: one sofa bed holding every resident's place.
		var u := l.usable(l.compact_stretch)
		var sofa := _sofa_seat(u.x + 1, maxf(u.y - u.x - 2, 8.0))
		Paint.box(ci, _sofa_back(sofa), sofa_c.darkened(0.1), 3)
		Paint.box(ci, sofa, sofa_c, 3)
		_ceiling_lights(ci, s, 70, Color("ffe3b3"), 0.1, false, false)
		return
	# Partitions between neighbouring units in one stretch, with a door opening below each.
	for i in range(1, l.items.size()):
		var a := l.items[i - 1]
		var b := l.items[i]
		if a.stretch != b.stretch:
			continue
		var wx := (a.x + a.nominal * a.scale * 0.5 + b.x - b.nominal * b.scale * 0.5) * 0.5
		ci.draw_rect(Rect2(wx - 1.5, CEIL, 3, FLOOR_Y - CEIL - 62), Color("bfb6a8"))
		ci.draw_rect(Rect2(wx - 1.5, FLOOR_Y - 62, 3, 2), Color("a69c8c"))
	for it: RoomLayout.Item in l.items:
		var sc := _Scaled.new(ci, it)
		match it.kind:
			"living":
				_window(sc, Rect2(-60, CEIL + 10, 70, 40))
				sc.draw_rect(Rect2(-64, FLOOR_Y - 3, 100, 2), Color(sofa_c.lightened(0.45), 0.9))
				var sofa := _sofa_seat(-66, 62)
				Paint.box(sc, _sofa_back(sofa), sofa_c.darkened(0.1), 4)
				Paint.box(sc, sofa, sofa_c, 4)
				sc.draw_rect(Rect2(sofa.position.x + 3, sofa.end.y, 3, 4), Color("3a2e24"))
				sc.draw_rect(Rect2(sofa.end.x - 6, sofa.end.y, 3, 4), Color("3a2e24"))
				sc.draw_circle(Vector2(sofa.position.x + 12, sofa.position.y - 2), 4, ACCENTS[rng.randi() % ACCENTS.size()], true, -1.0, true)
				sc.draw_rect(Rect2(2, FLOOR_Y - 11, 26, 3), Color("6b4a33"))
				sc.draw_rect(Rect2(4, FLOOR_Y - 8, 2, 8), Color("6b4a33"))
				sc.draw_rect(Rect2(24, FLOOR_Y - 8, 2, 8), Color("6b4a33"))
				sc.draw_rect(Rect2(30, FLOOR_Y - 12, 38, 12), Color("3a3f46"))
				sc.draw_rect(Rect2(33, FLOOR_Y - 42, 32, 20), Color("15181c"))
			"kitchen":
				sc.draw_rect(Rect2(-40, FLOOR_Y - 24, 58, 24), Color("f3f1ec"))
				sc.draw_rect(Rect2(-41, FLOOR_Y - 26, 60, 2), Color("3b3f45"))
				for i in 3:
					var dx := -40.0 + 58.0 * (i + 1) / 3.0
					sc.draw_line(Vector2(dx, FLOOR_Y - 23), Vector2(dx, FLOOR_Y - 1), Color(0, 0, 0, 0.12), 1.0)
				sc.draw_rect(Rect2(-40, CEIL + 12, 58, 18), Color("f3f1ec"))
				sc.draw_rect(Rect2(-40, CEIL + 30, 58, 1), Color(0, 0, 0, 0.12))
				sc.draw_rect(Rect2(-32, FLOOR_Y - 28, 14, 2), Color("1e2226"))
				sc.draw_rect(Rect2(-10, FLOOR_Y - 34, 8, 8), Color(sofa_c, 0.85))
				var fridge := Rect2(20, FLOOR_Y - 60, 18, 60)
				Paint.box(sc, fridge, Color("dfe3e7"), 2, Color("b7bec6"), 1)
				sc.draw_line(Vector2(fridge.position.x, fridge.position.y + 22), Vector2(fridge.end.x, fridge.position.y + 22), Color("b7bec6"), 1.0)
				sc.draw_line(Vector2(fridge.position.x + 3, fridge.position.y + 8), Vector2(fridge.position.x + 3, fridge.position.y + 16), Color("8a929b"), 1.5)
			"bedroom":
				_window(sc, Rect2(-30, CEIL + 10, 51, 36))
				var bed := Rect2(-47, FLOOR_Y - FurnitureAnchors.BED_TOP, 66, FurnitureAnchors.BED_TOP - 4.0)
				sc.draw_rect(Rect2(bed.position.x - 4, FLOOR_Y - 34, 5, 34), Color("6b4a33"))
				Paint.box(sc, bed, Color("f5f2ec"), 3)
				Paint.box(sc, Rect2(bed.position.x + 22, bed.position.y - 2, bed.size.x - 22, 9), ACCENTS[rng.randi() % ACCENTS.size()].lightened(0.25), 3)
				Paint.box(sc, Rect2(bed.position.x + 2, bed.position.y - 6, 16, 7), Color("ffffff"), 3)
				sc.draw_rect(Rect2(bed.position.x, FLOOR_Y - 4, 66, 4), Color("6b4a33"))
				sc.draw_rect(Rect2(25, FLOOR_Y - 14, 12, 14), Color("8a6447"))
				sc.draw_line(Vector2(31, FLOOR_Y - 14), Vector2(31, FLOOR_Y - 21), Color("2d2d2d"), 1.0)
				Paint.colored_polygon(sc, PackedVector2Array([Vector2(26, FLOOR_Y - 21), Vector2(36, FLOOR_Y - 21), Vector2(34, FLOOR_Y - 28), Vector2(28, FLOOR_Y - 28)]), Color("f1e3c6"))
				var wardrobe := Rect2(39, FLOOR_Y - 64, 14, 64)
				Paint.box(sc, wardrobe, Color("cbb79c"), 1, Color("a8916f"), 1)
				sc.draw_line(Vector2(wardrobe.get_center().x, wardrobe.position.y + 2), Vector2(wardrobe.get_center().x, wardrobe.end.y - 2), Color("a8916f"), 1.0)
	_ceiling_lights(ci, s, 70, Color("ffe3b3"), 0.1, false, false)


## The moving details of a crossed room, from the same layout and the same lighting rules as the
## classic drawing (P3.2).
static func _covered_anim(ci: Object, s: Vector2, seed_value: int, t: float, light: RoomLighting.LightState, l: RoomLayout) -> void:
	var lit := light == null or light.lit
	match l.type_id:
		"office":
			if lit:
				_ceiling_beams(ci, s, 54, Color("e9f3ff"), 0.12, false)
			for i in 6:
				var on := light == null or (light.screens & (1 << i)) != 0
				if l.compact:
					var x: float = (l.spot(i)[0] as Vector2).x
					_office_screen(ci, Rect2(x - 3, FLOOR_Y - 27, 6, 4), i, seed_value, t, on)
					continue
				var col := l.find("desk", i % 3)
				var back := i >= 3
				var dx := -10.5 if back else 10.5
				var lift := OFFICE_BACK_RISE if back else 0.0
				var a := RoomLayout.map(col, Vector2(dx - 9, FLOOR_Y - lift - 33))
				var b := RoomLayout.map(col, Vector2(dx + 5, FLOOR_Y - lift - 24))
				_office_screen(ci, Rect2(a, b - a), i, seed_value, t, on)
		"cafe":
			if lit:
				_ceiling_beams(ci, s, 46, Color("ffc982"), 0.2, true)
			var m := _cafe_machine(l)
			if m.x >= 0.0 and (light == null or (light.steam & 1) != 0):
				_steam(ci, m, t, seed_value, 16.0)
			for i in l.tables:
				if light == null or (light.steam & (1 << (1 + i))) != 0:
					var tb := l.find("table", i)
					_steam(ci, RoomLayout.map(tb, Vector2(-0.5, FLOOR_Y - 25)), t + i * 0.7, seed_value + i, 10.0 * tb.scale)
		"apartment":
			if lit:
				_ceiling_beams(ci, s, 70, Color("ffe3b3"), 0.1, false)
			if l.compact:
				return
			var bed := l.find("bedroom", 0)
			if bed != null and (light == null or (light.lamps & RoomLighting.LAMP_BEDSIDE) != 0):
				Paint.glow(ci, RoomLayout.map(bed, Vector2(31, FLOOR_Y - 22)), Vector2(14, 9) * bed.scale, Color(1.0, 0.85, 0.55, 0.3), 12)
			var lv := l.find("living", 0)
			if lv == null:
				return
			var moving := light == null or light.animated
			var w := l.windows()[0]
			var sway := sin(t * 0.8 + seed_value) * 1.5 if moving else 0.0
			for side in 2:
				var x0 := w.position.x - 4.0 if side == 0 else w.end.x - 6.0
				var top := w.position.y - 2.0
				var bottom := w.end.y + 2.0
				Paint.colored_polygon(ci, PackedVector2Array([Vector2(x0, top), Vector2(x0 + 10 * lv.scale, top),
					Vector2(x0 + 10 * lv.scale + sway, bottom), Vector2(x0 + sway, bottom)]), Color(0.96, 0.94, 0.9, 0.9))
			ci.draw_line(Vector2(w.position.x - 6, w.position.y - 2), Vector2(w.end.x + 6, w.position.y - 2), Color("5a5048"), 1.5)
			if light != null and (light.screens & 1) == 0:
				return
			var a := RoomLayout.map(lv, Vector2(34, FLOOR_Y - 41))
			var b := RoomLayout.map(lv, Vector2(64, FLOOR_Y - 23))
			var tv := Rect2(a, b - a)
			var hue := fposmod(t * 0.05 + seed_value * 0.13, 1.0)
			var flicker := 0.75 + 0.15 * sin(t * 7.3 + seed_value) + 0.1 * sin(t * 13.1)
			ci.draw_rect(tv, Color.from_hsv(hue, 0.45, flicker * 0.85))
			Paint.glow(ci, tv.get_center() + Vector2(0, 8 * lv.scale), Vector2(42, 20) * lv.scale, Color.from_hsv(hue, 0.4, 1.0, 0.12 * flicker), 14)
