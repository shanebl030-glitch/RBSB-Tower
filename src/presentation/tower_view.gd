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
## U3 scaffold (red): the shaft layer, not used yet.
var shafts_root: Node2D
var structure: StructureLayer
## People and lift cars from the simulation (drawn above rooms, below the building envelope).
var sim_layer: SimLayer
var effects: Effects
var preview: PlacementPreview
## Lift-shaft end handles and their resize preview (U2), above everything else in the world.
var shaft_handles: ShaftHandles
var _visuals: Dictionary[int, RoomVisual] = {}
var _anim_accum: float = 0.0


func _ready() -> void:
	ground = GroundLayer.new()
	add_child(ground)
	rooms_root = Node2D.new()
	rooms_root.name = "Rooms"
	add_child(rooms_root)
	shafts_root = Node2D.new()
	shafts_root.name = "Shafts"
	add_child(shafts_root)
	sim_layer = SimLayer.new()
	sim_layer.name = "People"
	add_child(sim_layer)
	structure = StructureLayer.new()
	add_child(structure)
	effects = Effects.new()
	add_child(effects)
	preview = PlacementPreview.new()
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


## The lobby join flags a room is drawn with (RoomArt.JOIN_*); 0 for other rooms.
func lobby_joins(room_id: int) -> int:
	var v: RoomVisual = _visuals.get(room_id, null)
	return v.joins if v != null else 0


## Join flags from the tower: a lobby section joins a neighbouring section of its connected lobby.
func _joins_for(r: RoomInstance) -> int:
	if r.type_id != TowerState.LOBBY_TYPE:
		return 0
	var flags := 0
	var left := state.room_at(r.bay - 1, r.floor_index)
	if left != null and left.type_id == TowerState.LOBBY_TYPE and left.end_bay() == r.bay and left.floor_index == r.floor_index:
		flags |= RoomArt.JOIN_LEFT
	var right := state.room_at(r.end_bay(), r.floor_index)
	if right != null and right.type_id == TowerState.LOBBY_TYPE and right.bay == r.end_bay() and right.floor_index == r.floor_index:
		flags |= RoomArt.JOIN_RIGHT
	return flags


## After `r` was added or removed: redraw it (if still there) and the lobby sections on each side.
func _refresh_joins_around(r: RoomInstance) -> void:
	if r.type_id != TowerState.LOBBY_TYPE:
		return
	for other: RoomInstance in [state.room_at(r.bay - 1, r.floor_index), state.get_room(r.id), state.room_at(r.end_bay(), r.floor_index)]:
		if other == null:
			continue
		var v: RoomVisual = _visuals.get(other.id, null)
		if v != null:
			v.set_joins(_joins_for(other))


func visual_count() -> int:
	return _visuals.size()


func visual(room_id: int) -> RoomVisual:
	return _visuals.get(room_id, null)


## U3 scaffold (red): always the classic drawing.
func lobby_layout(_room_id: int) -> RoomArt.LobbyLayout:
	return null


func has_visual(room_id: int) -> bool:
	return _visuals.has(room_id)


static func seed_for(r: RoomInstance) -> int:
	return hash([r.type_id, r.id, r.bay, r.floor_index]) if r.height == 1 else hash([r.type_id, r.id, r.bay, r.floor_index, r.height])


func _add_visual(r: RoomInstance, animate: bool) -> void:
	var v := RoomVisual.new()
	v.name = "Room%d" % r.id
	rooms_root.add_child(v)
	v.setup(r.type_id, r.bay, r.floor_index, r.width, seed_for(r), r.height)
	v.joins = _joins_for(r)
	_visuals[r.id] = v
	if animate and effects_enabled:
		v.play_build_effect()
		effects.dust(v.world_rect(), 0.7)


func _on_room_added(r: RoomInstance) -> void:
	_add_visual(r, true)
	_refresh_joins_around(r)


func _on_room_removed(r: RoomInstance) -> void:
	var v: RoomVisual = _visuals.get(r.id, null)
	if v != null:
		_visuals.erase(r.id)
		v.queue_free()
		if effects_enabled:
			effects.collapse(r.type_id, r, seed_for(r))
	_refresh_joins_around(r)


func _on_changed() -> void:
	structure.queue_redraw()


func _process(delta: float) -> void:
	_anim_accum += delta
	if _anim_accum < ANIM_INTERVAL or camera == null:
		return
	_anim_accum = 0.0
	if camera.zoom.x < 0.5:
		return # details are too small to see; skip animation work when zoomed far out
	var view := _camera_rect().grow(64.0)
	for v: RoomVisual in _visuals.values():
		if view.intersects(v.world_rect()):
			v.refresh_animation()


func _camera_rect() -> Rect2:
	var size := get_viewport_rect().size / camera.zoom.x
	return Rect2(camera.get_screen_center_position() - size * 0.5, size)
