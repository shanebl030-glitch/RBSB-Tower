## Interior depth stage 1: the written layer-order contract for the tower view, and its audit.
## (docs/INTERIOR-DEPTH-STAGED-PROPOSAL.md, requested after the owner's night-glass playtest finding.)
##
## The view draws in these bands, back to front. Each band may only draw what is listed:
##   0 Ground           sky, city, street and pavement.
##   1 Rooms            every room's art: back wall, the painted daytime view through its windows, and
##                      its furniture (desks, sofas, counters, beds). All of it is behind the people.
##   2 Shafts           lift shafts and stair flights, in front of the rooms they pass through.
##   3 NightGlass       the night seen through the flats' windows (dark glass, city lights).
##   4 PeopleBack       (2.5D interiors) people seated or lying in a room's back rows, with the covers lying
##                      over them (their half of the duvet).
##   5 RoomsMid         (2.5D interiors) the rooms' middle depth layer: furniture in front of the back rows and
##                      behind the front rows (desk fronts, counters, tables, the bed's foot). Never over a shaft
##                      or stair flight crossing the room.
##   6 PeopleFront      (2.5D interiors) people seated in a room's front rows.
##   7 RoomsFront       (2.5D interiors) the rooms' front layer: what stands in front of every seated person
##                      (front desk edges, manager's desk panel, partitions, ceiling and slab). Never over a
##                      shaft or stair flight.
##   8 People           everyone walking or standing (the walk line, in front of all furniture), lift cars
##                      and queues; in Classic also everyone seated or lying. Covers that physically lie over a
##                      person are drawn with them, never in a band above: a sleeper's duvet or blanket.
##   9 Lighting         translucent dimming of unlit rooms (the whole room, people included, evenly),
##                      street lamps and exit-sign glow. Never opaque.
##  10 Structure        roof edges and the facade columns at the building's exposed ends; never inside a
##                      room where people stand.
##  11+ Effects, PeopleMarks, PlacementPreview, ShaftHandles: construction effects and UI.
## Bands 4-7 are empty in the Classic interiors style.
##
## audit() checks a live view against this and returns the faults in words (empty when it keeps the
## contract). Drawing only: nothing here touches the simulation. Created By Shane BlackbuRn
class_name DepthOrder
extends RefCounted

## The highest alpha the dimming may reach (the night shade is 0.78).
const MAX_DIMMING := 0.9
## Geometry at or above this alpha hides what is behind it.
const OPAQUE_ALPHA := 0.6
## How far in from each wall a room's people zone starts (a facade column may overlap the wall line).
const WALL_INSET := 2.0


## The view's layers in contract order.
static func bands(view: TowerView) -> Array[Node]:
	return [view.ground, view.rooms_root, view.shafts_root, view.night_glass, view.people_back, view.rooms_mid,
			view.people_front, view.rooms_front, view.sim_layer, view.lighting, view.structure, view.effects, view.marks,
			view.preview, view.shaft_handles]


static func band_names(view: TowerView) -> Array[String]:
	var out: Array[String] = []
	for n: Node in bands(view):
		out.append(String(n.name))
	return out


static func people_band() -> int:
	return 8


## Faults in `view` against the contract, in words; empty when it keeps it.
static func audit(view: TowerView) -> Array[String]:
	var faults: Array[String] = []
	_audit_order(view, faults)
	_audit_rooms(view, faults)
	_audit_night_glass(view, faults)
	_audit_lighting(view, faults)
	_audit_structure(view, faults)
	return faults


static func _audit_order(view: TowerView, faults: Array[String]) -> void:
	var last := -1
	var prev := ""
	for n: Node in bands(view):
		if n == null or n.get_parent() != view:
			faults.append("layer %s is missing from the view" % (String(n.name) if n != null else "?"))
			continue
		if n.get_index() <= last:
			faults.append("layer %s is drawn before %s (contract: after it)" % [n.name, prev])
		last = n.get_index()
		prev = String(n.name)
	# Anything else added to the view must not sit between the rooms and the people.
	var known := bands(view)
	for c: Node in view.get_children():
		if not known.has(c) and c.get_index() < view.sim_layer.get_index() and c.get_index() > view.ground.get_index():
			faults.append("unlisted layer %s is drawn among the room bands" % c.name)


static func _audit_rooms(view: TowerView, faults: Array[String]) -> void:
	for id: int in view._visuals:
		var v: RoomVisual = view._visuals[id]
		var r := view.state.get_room(id)
		if r == null:
			continue
		var want: Node = view.shafts_root if view.state.rules.get_type(r.type_id).is_transport() else view.rooms_root
		if v.get_parent() != want:
			faults.append("Room%d (%s) is drawn in %s, not %s" % [id, r.type_id, v.get_parent().name, want.name])
		# 2.5D interiors: a room's middle and front layers in their own bands, at the room.
		var roots: Array[Node] = [view.rooms_mid, view.rooms_front]
		for k in v.depth_slices.size():
			var sl: Node2D = v.depth_slices[k]
			if not is_instance_valid(sl) or sl.get_parent() != roots[k]:
				faults.append("Room%d's %s layer is not drawn in %s" % [id, ["middle", "front"][k], roots[k].name])
			elif not sl.position.is_equal_approx(v.position):
				faults.append("Room%d's %s layer is drawn at %s, not at the room %s" % [id, ["middle", "front"][k], sl.position, v.position])
	for root: Node in [view.rooms_mid, view.rooms_front]:
		var live := 0
		for c: Node in root.get_children():
			if not c.is_queued_for_deletion():
				live += 1
		if live != _depth_rooms(view):
			faults.append("%s holds %d layers for %d rooms (a layer outlived its room, or one is missing)" % [root.name, live, _depth_rooms(view)])


static func _depth_rooms(view: TowerView) -> int:
	var n := 0
	for v: RoomVisual in view._visuals.values():
		if not v.depth_slices.is_empty() and not v.is_queued_for_deletion():
			n += 1
	return n


static func _audit_night_glass(view: TowerView, faults: Array[String]) -> void:
	var flats: Array[Rect2] = []
	for r: RoomInstance in view.state.rooms():
		# The flats' windows; in the 2.5D interiors every depth room's back-wall windows.
		var v := view.visual(r.id)
		if r.type_id == "apartment" or (v != null and v.uses_depth()):
			flats.append(WorldGrid.room_rect(r.bay, r.floor_index, r.width))
	for w: Rect2 in view.night_glass.night_windows():
		var inside := false
		for f: Rect2 in flats:
			if f.grow(0.5).encloses(w):
				inside = true
				break
		if not inside:
			faults.append("NightGlass: a window %s is outside every flat (and every 2.5D room)" % w)


static func _audit_lighting(view: TowerView, faults: Array[String]) -> void:
	for id: int in view.lighting._darkness:
		var a: float = view.lighting._darkness[id]
		if a > MAX_DIMMING:
			faults.append("Lighting: room %d's dimming is %.2f, above %.2f (it would hide the people)" % [id, a, MAX_DIMMING])
	var rooms := _people_zones(view)
	for p: Vector2 in view.lighting.street_lamps():
		for z: Rect2 in rooms:
			if z.has_point(p):
				faults.append("Lighting: a street lamp at %s is inside a room" % p)
				break


static func _audit_structure(view: TowerView, faults: Array[String]) -> void:
	var rec := ArtMesh.new()
	view.structure._paint(rec)
	var zones := _people_zones(view)
	var v := rec.verts
	var c := rec.cols
	for i in range(0, v.size() - 2, 3):
		var tri := PackedVector2Array([v[i], v[i + 1], v[i + 2]])
		var col := PackedColorArray([c[i], c[i + 1], c[i + 2]])
		if covers(tri, col, zones):
			faults.append("Structure: opaque geometry %s over a room's people" % tri)
			if faults.size() > 20:
				return


## Where people may stand in each room (not shafts): the room less a narrow strip at each wall.
static func _people_zones(view: TowerView) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for r: RoomInstance in view.state.rooms():
		if view.state.rules.get_type(r.type_id).is_transport():
			continue
		var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width)
		out.append(Rect2(rect.position.x + WALL_INSET, rect.position.y, rect.size.x - 2.0 * WALL_INSET, rect.size.y))
	return out


## Whether the triangle, drawn with these vertex colours, hides any part of the zones.
static func covers(tri: PackedVector2Array, cols: PackedColorArray, zones: Array) -> bool:
	var alpha := 0.0
	for col: Color in cols:
		alpha = maxf(alpha, col.a)
	if alpha < OPAQUE_ALPHA:
		return false
	for z: Rect2 in zones:
		var box := PackedVector2Array([z.position, Vector2(z.end.x, z.position.y), z.end, Vector2(z.position.x, z.end.y)])
		for piece: PackedVector2Array in Geometry2D.intersect_polygons(tri, box):
			if absf(_area(piece)) > 0.05:
				return true
	return false


static func _area(p: PackedVector2Array) -> float:
	var s := 0.0
	for i in p.size():
		s += p[i].cross(p[(i + 1) % p.size()])
	return s * 0.5
