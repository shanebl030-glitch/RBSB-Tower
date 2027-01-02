## Interior depth stage 3, private dev-build integration (James 8302881646; plan 8303018733): the shared depth
## geometry of the 2.5D interiors, the same projection and rows reviewed in the look preview
## (tools/stage3_preview.gd, 8300890208 / 8302666678).
##
## A room is seen through its cut-away front (z = 0) to its back wall (z = ZB). A point x along the room, y above
## the floor and z deep projects to (x + shear * z, FLOOR_Y - y - RISE * z): parallel, with no scaling by depth.
## Style A draws tops only (shear 0); style B also shows side faces (shear SHEAR_B). Classic is today's drawing.
##
## People who sit or lie have a depth row (place_z): their furniture stands there. They are drawn in one of two
## people slices between the room's three cached layers (back, middle, front), so a desk edge covers the
## back-row worker's legs while the front row sits in front of it; everyone else (walkers, standers, queues)
## stays on the walk line and is drawn frontmost, as today. Drawing only: the simulation never reads this.
## Created By Shane BlackbuRn
class_name InteriorDepth
extends RefCounted

const STYLE_CLASSIC := "classic"
const STYLE_A := "depth_a"
const STYLE_B := "depth_b"
const STYLES: Array[String] = [STYLE_CLASSIC, STYLE_A, STYLE_B]

## Depth of the back wall, and the screen rise per unit of depth (px).
const ZB := 24.0
const RISE := 0.55
## Style B: screen px right per unit of depth.
const SHEAR_B := 0.3
## Visible height of the back wall above its floor line (px).
const WALL_H := 70.0

## Rows (depth) of the places people rest at.
const WALK_Z := 0.0
const FRONT_Z := 5.0 # office front desks, café tables
const BACK_Z := 14.0 # office back desks
const STOOL_Z := 10.0 # café counter stools
const SOFA_Z := 12.0 # a flat's sofa (and the studio's sofa bed)
const MANAGER_Z := 9.0 # Shano's chair behind his desk
const BED_FRONT_Z := 7.25 # the front sleeper's half of the double bed
const BED_BACK_Z := 14.5 # the partner's half, behind
const BED_SIT_Z := 5.0 # sitting on the bed's front edge
## How far (px, along the floor) a person steps from the walk line into their row at the end of the walk.
const STEP_PX := 10.0

## People slices (drawn back to front), and room layers.
const SLICE_BACK := 0
const SLICE_FRONT := 1
const SLICE_WALK := 2
const LAYER_BACK := 0
const LAYER_MID := 1
const LAYER_FRONT := 2


static func is_depth(style: String) -> bool:
	return style == STYLE_A or style == STYLE_B


## Screen px right per unit of depth for `style` (0 for A and for Classic).
static func shear(style: String) -> float:
	return SHEAR_B if style == STYLE_B else 0.0


## Room-local screen point of (x along the room, y above the floor, depth z).
static func project(x: float, y: float, z: float, p_shear: float) -> Vector2:
	return Vector2(x + p_shear * z, RoomArt.FLOOR_Y - y - RISE * z)


## The depth row of a place (RoomActivity.place contract: [feet, facing, seat height, shade, pose, ...]) for
## activity `act` (-1: the spot itself) of the person at `spot`. Standing places stay on the walk line.
static func place_z(type_id: String, act: int, spot: int, place: Array, layout: RoomLayout, s: Vector2) -> float:
	var pose := int(place[4])
	if pose == RoomActivity.POSE_STAND:
		return WALK_Z
	match type_id:
		"office":
			if layout != null and layout.compact:
				return FRONT_Z
			return BACK_Z if spot % 6 >= 3 else FRONT_Z
		"cafe":
			var tables := layout.tables if layout != null else maxi(1, int((s.x * 0.5) / 44.0))
			if layout != null and layout.compact:
				return WALK_Z
			return FRONT_Z if spot < 2 * tables else STOOL_Z
		"apartment":
			if layout != null and layout.compact:
				return SOFA_Z
			if pose == RoomActivity.POSE_LIE:
				match clampi(spot, 0, 2):
					0:
						return BED_FRONT_Z
					1:
						return BED_BACK_Z
				return SOFA_Z
			return BED_SIT_Z if act == RoomActivity.BEDROOM else SOFA_Z
		"manager_office":
			return MANAGER_Z
	return WALK_Z


## Which people slice a person at depth `z` in a `type_id` room is drawn in.
static func slice_of(type_id: String, z: float) -> int:
	if z <= 0.5:
		return SLICE_WALK
	return SLICE_BACK if z >= _split(type_id) else SLICE_FRONT


## The depth dividing a room's back row from its front row.
static func _split(type_id: String) -> float:
	match type_id:
		"cafe":
			return 7.5
		"manager_office":
			return 7.0
	return 9.5


## Which room layer a piece of furniture standing at depth `z` is drawn in: behind the back row, between the
## rows, or in front of the front row.
static func item_layer(type_id: String, z: float) -> int:
	var back_min := BACK_Z
	var front_max := FRONT_Z
	match type_id:
		"cafe":
			back_min = STOOL_Z
		"apartment":
			back_min = SOFA_Z
			front_max = BED_FRONT_Z
		"manager_office":
			back_min = MANAGER_Z
			front_max = -1.0
	if z >= back_min:
		return LAYER_BACK
	if z < front_max:
		return LAYER_FRONT
	return LAYER_MID


## How far to raise a seated typist's hands (PeopleArt hand_lift) so they rest on a surface `surface_top` px
## above the floor: the hips sit on the seat, and the hands are drawn 0.4 px above hip height + 1.
static func typing_hand_lift(look: PeopleArt.Look, seat_h: float, surface_top: float) -> float:
	var hip_above := minf(seat_h, look.height * 0.47)
	return maxf(surface_top + 1.0 - (hip_above + 0.4), 0.0)


## Desk things placed from the sitter's anchor (chair x) and facing, never by a blanket flip: the keyboard under
## their typing hands (PeopleArt reaches 9 px forward), the monitor beyond it (`reach` px ahead, 17 at a full
## desk), its screen turned back towards them and part way to the viewer (screen_normal in (x, depth)).
static func desk_props(chair_x: float, facing: float, reach: float = 17.0) -> Dictionary:
	return {"monitor_x": chair_x + facing * reach, "keyboard_x": chair_x + facing * 9.0,
			"screen_normal": Vector2(-facing, -1.0).normalized()}
