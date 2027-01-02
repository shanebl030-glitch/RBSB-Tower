## Renders a TowerState. Listens to state signals and keeps room visuals in sync; it never
## modifies the simulation. Only rooms inside the camera view are animated.
class_name TowerView
extends Node2D

const ANIM_INTERVAL := 1.0 / 30.0

var state: TowerState
var camera: Camera2D
var effects_enabled: bool = true

var ground: GroundLayer
var rooms_root: Node2D
## Lift shaft visuals, drawn above the rooms (a shaft stands in front of a lobby's back wall, U3)
## and below the people layer (people walk in front of it).
var shafts_root: Node2D
var structure: StructureLayer
## People and lift cars from the simulation (drawn above rooms, below the building envelope).
var sim_layer: SimLayer
## Stage 3 integration (2.5D interiors): seated and lying people in the back and front rows, and the rooms' middle
## and front layers, drawn in bands between the night glass and the People band (DepthOrder). Empty in Classic.
var people_back: SimLayer.PeopleSlice
var rooms_mid: Node2D
var people_front: SimLayer.PeopleSlice
var rooms_front: Node2D
## InteriorDepth style the rooms are drawn in (Classic: today's drawing).
var interior_style: String = InteriorDepth.STYLE_CLASSIC
var marks: PeopleMarks
## P3.2: dims rooms with their lights off (above the people, below the building frame).
var lighting: LightingLayer
## The night through the flats' windows: over the rooms, behind the people (owner playtest fix).
var night_glass: NightGlassLayer
var effects: Effects
var preview: PlacementPreview
## Lift-shaft end handles and their resize preview (U2), above everything else in the world.
var shaft_handles: ShaftHandles
var _visuals: Dictionary[int, RoomVisual] = {}
var _anim_accum: float = 0.0
## P3.2: the simulation lighting is read from, and the tick it was last read at.
var _sim: TowerSim
var _lit_tick: int = -1

## How dark an unlit room is drawn by full day and at night (P3.2).
const DAY_DARKNESS := 0.12
const NIGHT_DARKNESS := 0.78
## The street and the building frame at night (multiplied; white by day).
const NIGHT_GROUND := Color(0.42, 0.47, 0.6)
const NIGHT_STRUCTURE := Color(0.55, 0.6, 0.72)


## The drawing order below is a written contract: see DepthOrder (and its test).
func _ready() -> void:
	ground = GroundLayer.new()
	ground.name = "Ground"
	add_child(ground)
	rooms_root = Node2D.new()
	rooms_root.name = "Rooms"
	add_child(rooms_root)
	shafts_root = Node2D.new()
	shafts_root.name = "Shafts"
	add_child(shafts_root)
	night_glass = NightGlassLayer.new()
	night_glass.name = "NightGlass"
	add_child(night_glass)
	sim_layer = SimLayer.new()
	sim_layer.name = "People"
	people_back = SimLayer.PeopleSlice.new()
	people_back.name = "PeopleBack"
	people_back.layer = sim_layer
	people_back.index = InteriorDepth.SLICE_BACK
	add_child(people_back)
	rooms_mid = Node2D.new()
	rooms_mid.name = "RoomsMid"
	add_child(rooms_mid)
	people_front = SimLayer.PeopleSlice.new()
	people_front.name = "PeopleFront"
	people_front.layer = sim_layer
	people_front.index = InteriorDepth.SLICE_FRONT
	add_child(people_front)
	rooms_front = Node2D.new()
	rooms_front.name = "RoomsFront"
	add_child(rooms_front)
	sim_layer.slice_nodes = [people_back, people_front]
	add_child(sim_layer)
	lighting = LightingLayer.new()
	lighting.name = "Lighting"
	add_child(lighting)
	structure = StructureLayer.new()
	structure.name = "Structure"
	add_child(structure)
	effects = Effects.new()
	effects.name = "Effects"
	add_child(effects)
	marks = PeopleMarks.new()
	marks.name = "PeopleMarks"
	marks.layer = sim_layer
	add_child(marks)
	preview = PlacementPreview.new()
	preview.name = "PlacementPreview"
	add_child(preview)
	shaft_handles = ShaftHandles.new()
	shaft_handles.name = "ShaftHandles"
	add_child(shaft_handles)


func bind(p_state: TowerState) -> void:
	if state != null:
		state.room_added.disconnect(_on_room_added)
		state.room_removed.disconnect(_on_room_removed)
		state.changed.disconnect(_on_changed)
	state = p_state
	for v: RoomVisual in _visuals.values():
		v.queue_free()
	_visuals.clear()
	sim_layer.state = state
	sim_layer.sim = null
	sim_layer.camera = camera
	ground.plot_width = state.rules.plot_width
	ground.floors = state.rules.floor_count
	ground.basements = state.rules.basement_floors
	ground.street = TransportNetwork.has_street(state)
	ground.queue_redraw()
	structure.state = state
	shaft_handles.state = state
	shaft_handles.camera = camera as CameraController
	shaft_handles.plan = null
	shaft_handles.hide_handles()
	for r: RoomInstance in state.rooms():
		_add_visual(r, false)
	state.room_added.connect(_on_room_added)
	state.room_removed.connect(_on_room_removed)
	state.changed.connect(_on_changed)
	structure.queue_redraw()


## Shows this simulation of the bound tower (null: lifts drawn idle at their lowest floor).
func bind_sim(p_sim: TowerSim) -> void:
	assert(p_sim == null or p_sim.state == state, "The simulation belongs to a different tower.")
	sim_layer.sim = p_sim
	_sim = p_sim
	refresh_lighting()


## The lobby join flags a room is drawn with (RoomArt.JOIN_*); 0 for other rooms.
func lobby_joins(room_id: int) -> int:
	var v: RoomVisual = _visuals.get(room_id, null)
	return v.joins if v != null else 0


## Join flags from the tower: a lobby section joins a neighbouring section of its connected lobby.
func _joins_for(r: RoomInstance) -> int:
	if r.type_id != TowerState.LOBBY_TYPE:
		return 0
	var flags := 0
	var left := state.base_at(r.bay - 1, r.floor_index) # through a shaft on the edge bay (U3)
	if left != null and left.type_id == TowerState.LOBBY_TYPE and left.end_bay() == r.bay and left.floor_index == r.floor_index:
		flags |= RoomArt.JOIN_LEFT
	var right := state.base_at(r.end_bay(), r.floor_index)
	if right != null and right.type_id == TowerState.LOBBY_TYPE and right.bay == r.end_bay() and right.floor_index == r.floor_index:
		flags |= RoomArt.JOIN_RIGHT
	return flags


## After `r` was added or removed: redraw the lobby sections whose joins or layout may change.
func _refresh_joins_around(r: RoomInstance) -> void:
	if r.type_id == TowerState.LOBBY_TYPE or state.rules.get_type(r.type_id).is_transport():
		_refresh_lobbies()


func visual_count() -> int:
	return _visuals.size()


func visual(room_id: int) -> RoomVisual:
	return _visuals.get(room_id, null)


## How a lobby section is drawn: null for the classic drawing, or its shared layout when a shaft
## stands anywhere in its connected lobby (U3).
func lobby_layout(room_id: int) -> RoomArt.LobbyLayout:
	var v: RoomVisual = _visuals.get(room_id, null)
	return v.layout if v != null else null


func _layout_for(r: RoomInstance) -> RoomArt.LobbyLayout:
	if r.type_id != TowerState.LOBBY_TYPE:
		return null
	var group := state.lobby_group(r.id)
	if state.shafts_in_group(group).is_empty() and not _flight_in_group(group):
		return null
	var l := RoomArt.LobbyLayout.new()
	var start := -1
	for b in range(r.bay, r.end_bay() + 1):
		var covered := b < r.end_bay() and (state.shaft_at(b, r.floor_index) != null or state.stairs_at(b, r.floor_index) != null)
		if covered and start == -1:
			start = b
		elif not covered and start != -1:
			l.cover.append(Vector2((start - r.bay) * WorldGrid.BAY_W, (b - r.bay) * WorldGrid.BAY_W))
			start = -1
	var unit := TransportNetwork.X_UNITS_PER_BAY
	var point := state.entrance_point(r)
	if point >= 0:
		l.entry_x = (point - r.bay * unit) * WorldGrid.BAY_W / unit
	for g: RoomInstance in group:
		if state.entrance_point(g) >= 0:
			l.door = g.id == r.id
			break
	return l


## IS2: whether a stair flight stands inside any section of a connected lobby.
func _flight_in_group(group: Array[RoomInstance]) -> bool:
	for g: RoomInstance in group:
		for b in range(g.bay, g.end_bay()):
			if state.stairs_at(b, g.floor_index) != null:
				return true
	return false


## Joins and shared layouts of every lobby section, and the re-laid furniture of every room a
## shaft crosses (U4b), after a lobby or shaft was added or removed.
func _refresh_lobbies() -> void:
	for id: int in _visuals:
		var r := state.get_room(id)
		if r == null:
			continue
		var v := _visuals[id]
		if r.type_id == TowerState.LOBBY_TYPE:
			v.set_joins(_joins_for(r))
			v.set_layout(_layout_for(r))
		else:
			v.set_room_layout(RoomLayout.for_room(state, r))
			if not v.depth_slices.is_empty():
				v.set_depth_cut(_stair_spans(r))
	sim_layer.layouts_changed()
	_lit_tick = -1


## Stage 3 integration: switches every room between Classic and the 2.5D interiors (A or B).
func set_interior_style(style: String) -> void:
	if not InteriorDepth.STYLES.has(style):
		style = InteriorDepth.STYLE_CLASSIC
	if style == interior_style:
		return
	interior_style = style
	for v: RoomVisual in _visuals.values():
		if not v.depth_slices.is_empty():
			v.set_interior_style(style)
	sim_layer.set_interior(style)
	_lit_tick = -1
	refresh_lighting()


## Room-local x spans of a room covered by what stands in front of it and is not part of its layout: shafts
## and interior stair flights over a room that keeps its classic furniture (the same spans the dimming leaves
## out, refresh_lighting). A re-laid room's shaft spans are its layout's own.
func _stair_spans(r: RoomInstance) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if r.height != 1 or r.type_id == TowerState.LOBBY_TYPE or RoomLayout.for_room(state, r) != null:
		return out
	var prev := r.bay
	for st: Vector2i in state.free_stretches(r) + [Vector2i(r.end_bay(), 0)]:
		if st.x > prev:
			out.append(Vector2((prev - r.bay) * WorldGrid.BAY_W, (st.x - r.bay) * WorldGrid.BAY_W))
		prev = st.x + st.y
	return out


## B3.3: the world rectangle of every passed-landing mark drawn, by shaft id (only shafts that
## pass a floor). The same rectangles TransportArt draws.
func skipped_floor_marks() -> Dictionary:
	var out := {}
	for id: int in _visuals:
		var v := _visuals[id]
		if v.skip.is_empty():
			continue
		var r := state.get_room(id)
		if r == null:
			continue
		var marks: Array[Rect2] = []
		for f: int in v.skip:
			var m := TransportArt.skip_mark_rect(v.size, r.top_floor() - f)
			marks.append(Rect2(v.position + m.position, m.size))
		out[id] = marks
	return out


func has_visual(room_id: int) -> bool:
	return _visuals.has(room_id)


static func seed_for(r: RoomInstance) -> int:
	return hash([r.type_id, r.id, r.bay, r.floor_index]) if r.height == 1 else hash([r.type_id, r.id, r.bay, r.floor_index, r.height])


func _add_visual(r: RoomInstance, animate: bool) -> void:
	var v := RoomVisual.new()
	v.name = "Room%d" % r.id
	# Shafts and (IS2) stair flights are drawn in front of the rooms they may pass through.
	(shafts_root if state.rules.get_type(r.type_id).is_transport() else rooms_root).add_child(v)
	v.skip = r.skip.duplicate() # B3.3, before the first draw
	v.setup(r.type_id, r.bay, r.floor_index, r.width, seed_for(r), r.height)
	v.joins = _joins_for(r)
	v.layout = _layout_for(r)
	v.room_layout = RoomLayout.for_room(state, r)
	if RoomVisual.DEPTH_TYPES.has(r.type_id) and r.height == 1:
		var mid := RoomVisual.DepthSlice.new()
		mid.name = "Room%dMid" % r.id
		mid.layer = InteriorDepth.LAYER_MID
		rooms_mid.add_child(mid)
		var fr := RoomVisual.DepthSlice.new()
		fr.name = "Room%dFront" % r.id
		fr.layer = InteriorDepth.LAYER_FRONT
		rooms_front.add_child(fr)
		v.attach_slices(mid, fr)
		v.depth_cut = _stair_spans(r)
		v.set_interior_style(interior_style)
	_visuals[r.id] = v
	if animate and effects_enabled:
		v.play_build_effect()
		effects.dust(v.world_rect(), 0.7)


## ST2: the pavement across the plot follows whether the tower has a street.
func _refresh_street() -> void:
	var s := TransportNetwork.has_street(state)
	if ground.street != s:
		ground.street = s


func _on_room_added(r: RoomInstance) -> void:
	_refresh_street()
	_add_visual(r, true)
	_refresh_joins_around(r)
	_lit_tick = -1


func _on_room_removed(r: RoomInstance) -> void:
	_refresh_street()
	var v: RoomVisual = _visuals.get(r.id, null)
	if v != null:
		_visuals.erase(r.id)
		v.queue_free()
		if effects_enabled:
			effects.collapse(r.type_id, r, seed_for(r))
	_refresh_joins_around(r)
	_lit_tick = -1
	if camera != null:
		refresh_lighting() # its windows' night glass and its dimming go with it at once, not at the next tick


func _on_changed() -> void:
	structure.queue_redraw()


func _process(delta: float) -> void:
	_anim_accum += delta
	if _anim_accum < ANIM_INTERVAL or camera == null:
		return
	_anim_accum = 0.0
	# Lighting follows the simulation clock: re-read when it has moved (not while paused).
	if _sim != null and _sim.now() != _lit_tick:
		refresh_lighting()
	if camera.zoom.x < 0.5:
		return # details are too small to see; skip animation work when zoomed far out
	var view := _camera_rect().grow(64.0)
	for v: RoomVisual in _visuals.values():
		if view.intersects(v.world_rect()):
			v.refresh_animation()


## P3.2: re-reads every room's lighting from the simulation now (also done each frame).
## Reads rooms only (each room's own spot holders), never the whole population.
func refresh_lighting() -> void:
	if state == null:
		return
	var d := 1.0 if _sim == null else RoomLighting.daylight(_sim.now())
	_lit_tick = -1 if _sim == null else _sim.now()
	var shade := lerpf(DAY_DARKNESS, NIGHT_DARKNESS, 1.0 - d)
	var darkness: Dictionary[int, float] = {}
	var rects: Dictionary[int, Rect2] = {}
	var holes: Dictionary[int, Array] = {}
	var signs := PackedVector2Array()
	var windows: Array[Rect2] = []
	var glass := RoomArt.apartment_windows()
	for r: RoomInstance in state.rooms():
		var v: RoomVisual = _visuals.get(r.id, null)
		if v == null:
			continue
		var ls := RoomLighting.room_state(_sim, state, r)
		if not ls.equals(v.light):
			v.light = ls
			v.refresh_animation()
		var zone_cut: Array[Rect2] = []
		var dark := not ls.lit and not ls.public
		if not dark and r.type_id == "apartment" and ls.zones != RoomLighting.ALL_ZONES:
			# RL1: parts of a lit flat where everyone is asleep stay dark; the lit parts are left
			# out of the dimming.
			var spans := RoomActivity.zone_spans(v.size, v.room_layout)
			if spans.size() == 3:
				dark = true
				for z in 3:
					if (ls.zones & (1 << z)) != 0:
						zone_cut.append(Rect2(v.position.x + spans[z].x, v.position.y, spans[z].y - spans[z].x, v.size.y))
		if dark:
			darkness[r.id] = shade
			rects[r.id] = v.world_rect()
			# U4b/IS2: a shaft or stair flight in front of the room is never dimmed with it.
			var cut: Array[Rect2] = zone_cut
			if v.room_layout != null:
				for c: Vector2 in v.room_layout.cover:
					cut.append(Rect2(v.position.x + c.x, v.position.y, c.y - c.x, v.size.y))
			elif r.height == 1 and r.type_id != TowerState.LOBBY_TYPE:
				var prev := r.bay
				for st: Vector2i in state.free_stretches(r) + [Vector2i(r.end_bay(), 0)]:
					if st.x > prev:
						cut.append(Rect2(v.position.x + (prev - r.bay) * WorldGrid.BAY_W, v.position.y, (st.x - prev) * WorldGrid.BAY_W, v.size.y))
					prev = st.x + st.y
			if not cut.is_empty():
				holes[r.id] = cut
		if v.uses_depth():
			# Stage 3 integration: the back-wall windows of every 2.5D room.
			windows.append_array(v.depth_windows())
		elif r.type_id == "apartment":
			for g: Rect2 in (v.room_layout.windows() if v.room_layout != null else glass):
				windows.append(Rect2(v.position + g.position, g.size))
		if r.type_id == "stairs":
			for k in r.height:
				signs.append(v.position + Vector2(11, k * WorldGrid.FLOOR_H + TransportArt.CEIL + 9.5))
	lighting.set_lighting(darkness, rects, signs, 0.35 + 0.65 * (1.0 - d), holes)
	night_glass.set_windows(windows, 0.85 * (1.0 - d))
	lighting.set_street_lamps(GroundLayer.lamp_heads(state.rules.plot_width), clampf((1.0 - d) * 1.4 - 0.2, 0.0, 1.0))
	ground.modulate = NIGHT_GROUND.lerp(Color.WHITE, d)
	sim_layer.sky_daylight = d # ST2: people out on the street take the same light
	structure.modulate = NIGHT_STRUCTURE.lerp(Color.WHITE, d)


func _camera_rect() -> Rect2:
	var size := get_viewport_rect().size / camera.zoom.x
	return Rect2(camera.get_screen_center_position() - size * 0.5, size)
