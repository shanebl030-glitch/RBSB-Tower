## Visual for one placed room: a cached static interior plus a lightweight animated layer.
class_name RoomVisual
extends Node2D

var type_id: String = ""
var size: Vector2 = Vector2.ZERO
var visual_seed: int = 0
## The lowest floor the structure spans (a lift shaft's floor numbers start there).
var floor_index: int = 0
## RoomArt.JOIN_* flags (lobby sections of one connected lobby); see set_joins.
var joins: int = 0
## U3: the shared-lobby drawing (shaft spans, real entrance), or null for the classic one.
var layout: RoomArt.LobbyLayout = null
## U4b: the re-laid furniture of a room crossed by lift shafts, or null for the classic drawing.
var room_layout: RoomLayout = null
## B3.3: a lift shaft's skipped floors (drawn as passed landings).
var skip: PackedInt32Array = PackedInt32Array()
## P3.2: the lighting this room is drawn with (null until the first refresh).
var light: RoomLighting.LightState = null
## Stage 3 integration: InteriorDepth style this room is drawn in (Classic: today's drawing, unchanged).
var interior_style: String = InteriorDepth.STYLE_CLASSIC
## Room-local x spans in front of the room (interior stair flights): the depth layers drawn above the shafts band
## keep off them, as they keep off the re-laid layout's shaft spans.
var depth_cut: Array[Vector2] = []
## The middle and front depth layers, drawn in their own bands (TowerView.rooms_mid, rooms_front) so the seated
## people slices fall between them; null until TowerView attaches them (depth-capable types only).
var depth_slices: Array[DepthSlice] = []
var _anim: RoomAnimLayer
var _depth_meshes: Array[ArrayMesh] = []
var _depth_key: String = ""


func setup(p_type_id: String, bay: int, p_floor_index: int, width: int, p_seed: int, height: int = 1) -> void:
	type_id = p_type_id
	floor_index = p_floor_index
	visual_seed = p_seed
	var r := WorldGrid.room_rect(bay, p_floor_index, width, height)
	position = r.position
	size = r.size
	_anim = RoomAnimLayer.new()
	_anim.owner_visual = self
	add_child(_anim)
	queue_redraw()


var _mesh: ArrayMesh


## The room types drawn with 2.5D interiors in a depth style (lobbies, stairs and shafts stay Classic).
const DEPTH_TYPES: Array[String] = ["office", "cafe", "apartment", "manager_office"]


func uses_depth() -> bool:
	return InteriorDepth.is_depth(interior_style) and DEPTH_TYPES.has(type_id)


func _draw() -> void:
	if uses_depth():
		var m := depth_mesh(InteriorDepth.LAYER_BACK)
		if m != null:
			draw_mesh(m, null)
		return
	# The static interior is recorded once into a single mesh: one draw call per room.
	if _mesh == null:
		var rec := ArtMesh.new()
		RoomArt.draw_static(rec, type_id, size, Paint.rng_for(visual_seed), joins, layout, room_layout, floor_index, skip)
		_mesh = rec.build()
	draw_mesh(_mesh, null)


## Stage 3 integration: one of the room's depth layers (InteriorDepth.LAYER_*), rebuilt when the style, layout,
## cut spans or light state it was drawn with change; null when the layer is empty or the room is Classic.
func depth_mesh(layer: int) -> ArrayMesh:
	if not uses_depth():
		return null
	var key := "%s|%d|%s|%s" % [interior_style, DepthRoomArt.light_key(light), str(depth_cut),
			"-" if room_layout == null else str([room_layout.cover, room_layout.entry_x])]
	if key != _depth_key:
		_depth_key = key
		_depth_meshes.clear()
		for rec: ArtMesh in DepthRoomArt.build(type_id, size, visual_seed, room_layout, light, InteriorDepth.shear(interior_style), depth_cut):
			_depth_meshes.append(rec.build() if rec.vertex_count() > 0 else null)
	return _depth_meshes[layer] if layer < _depth_meshes.size() else null


## The back-wall windows of a depth room (world rects), for the night seen through them.
func depth_windows() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if not uses_depth():
		return out
	for w: Rect2 in DepthRoomArt.windows(type_id, size, visual_seed, room_layout, InteriorDepth.shear(interior_style)):
		out.append(Rect2(position + w.position, w.size))
	return out


func set_interior_style(style: String) -> void:
	if style == interior_style:
		return
	interior_style = style
	_redraw_depth()


func set_depth_cut(spans: Array[Vector2]) -> void:
	if spans == depth_cut:
		return
	depth_cut = spans
	_redraw_depth()


func _redraw_depth() -> void:
	_depth_key = ""
	queue_redraw()
	if _anim != null:
		_anim.queue_redraw()
	for sl: DepthSlice in depth_slices:
		if is_instance_valid(sl):
			sl.visible = uses_depth()
			sl.queue_redraw()


## TowerView gives the room its middle and front layer nodes (parented in their own bands).
func attach_slices(mid: DepthSlice, front: DepthSlice) -> void:
	depth_slices = [mid, front]
	for sl: DepthSlice in depth_slices:
		sl.owner_visual = self
		sl.position = position
	_redraw_depth()


func _exit_tree() -> void:
	for sl: DepthSlice in depth_slices:
		if is_instance_valid(sl):
			sl.queue_free()
	depth_slices.clear()


## Redraws the interior when the section's neighbours in its connected lobby change.
func set_joins(flags: int) -> void:
	if flags == joins:
		return
	joins = flags
	_mesh = null
	queue_redraw()
	if _anim != null:
		_anim.queue_redraw()


## Redraws the interior when a shaft in the section's connected lobby changes (U3).
func set_layout(l: RoomArt.LobbyLayout) -> void:
	if (l == null and layout == null) or (l != null and l.equals(layout)):
		return
	layout = l
	_mesh = null
	queue_redraw()
	if _anim != null:
		_anim.queue_redraw()


## Redraws the interior when the shafts crossing the room change (U4b).
func set_room_layout(l: RoomLayout) -> void:
	if (l == null and room_layout == null) or (l != null and l.equals(room_layout)):
		return
	room_layout = l
	_mesh = null
	queue_redraw()
	if _anim != null:
		_anim.queue_redraw()
	_redraw_depth()


func world_rect() -> Rect2:
	return Rect2(position, size)


func refresh_animation() -> void:
	_anim.queue_redraw()
	# A depth room's layers carry its lit screens and lamps: redraw them when the light they show has changed.
	if uses_depth() and not _depth_key.is_empty() and not _depth_key.contains("|%d|" % DepthRoomArt.light_key(light)):
		_redraw_depth()


## Construction reveal: the interior rises into place behind a scaffold sweep.
func play_build_effect() -> void:
	var sweep := BuildSweep.new()
	sweep.size = size
	add_child(sweep)
	modulate = Color(1, 1, 1, 0.0)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "modulate", Color.WHITE, 0.45).set_ease(Tween.EASE_OUT)
	tw.tween_property(sweep, "progress", 1.0, 0.7).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.chain().tween_callback(sweep.queue_free)


class RoomAnimLayer extends Node2D:
	var owner_visual: RoomVisual

	## Kept so the mesh outlives this frame's draw command, which refers to it only by RID.
	var _mesh: ArrayMesh

	func _draw() -> void:
		# Each refresh (30 Hz while on screen) is recorded into one mesh: one draw call per room
		# instead of one per shape.
		var t := Time.get_ticks_msec() / 1000.0
		var rec := ArtMesh.new()
		if owner_visual.uses_depth():
			DepthRoomArt.draw_anim(rec, owner_visual.type_id, owner_visual.size, owner_visual.visual_seed, t, owner_visual.room_layout,
					owner_visual.light, InteriorDepth.shear(owner_visual.interior_style))
			_mesh = rec.build()
			if rec.vertex_count() > 0: # an empty mesh has no surface to draw
				draw_mesh(_mesh, null)
			return
		RoomArt.draw_animated(rec, owner_visual.type_id, owner_visual.size, owner_visual.visual_seed, t, owner_visual.joins, owner_visual.layout,
				owner_visual.light, owner_visual.room_layout)
		_mesh = rec.build()
		draw_mesh(_mesh, null)


## Stage 3 integration: a depth room's middle or front layer, drawn in its own band (TowerView.rooms_mid /
## rooms_front) at the room's position.
class DepthSlice extends Node2D:
	var owner_visual: RoomVisual
	var layer: int = InteriorDepth.LAYER_MID

	func _draw() -> void:
		if owner_visual == null or not is_instance_valid(owner_visual):
			return
		var m := owner_visual.depth_mesh(layer)
		if m != null:
			draw_mesh(m, null)


## Scaffold and safety-mesh overlay that slides away as construction completes.
class BuildSweep extends Node2D:
	var size: Vector2
	var progress: float = 0.0:
		set(v):
			progress = v
			queue_redraw()

	func _draw() -> void:
		var cover := size.y * (1.0 - progress)
		if cover <= 0.5:
			return
		var r := Rect2(0, 0, size.x, cover)
		draw_rect(r, Color(0.18, 0.2, 0.23, 0.92))
		var x := 0.0
		while x <= size.x:
			draw_line(Vector2(x, 0), Vector2(x, cover), Color("d9a441"), 2.0)
			x += WorldGrid.BAY_W
		var y := 12.0
		while y < cover:
			draw_line(Vector2(0, y), Vector2(size.x, y), Color("d9a441", 0.8), 1.5)
			y += 24.0
		var d := -size.y
		while d < size.x:
			draw_line(Vector2(d, 0), Vector2(d + cover, cover), Color(1, 1, 1, 0.12), 1.0)
			d += 16.0
		draw_line(Vector2(0, cover), Vector2(size.x, cover), Color("f2c14e"), 2.0)
