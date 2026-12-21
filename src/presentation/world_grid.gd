## Conversion between grid cells (bay, floor) and world-space pixels.
## World origin: x = 0 at the left plot edge, y = 0 at ground level; floors stack upward (-y).
class_name WorldGrid
extends RefCounted

const BAY_W := 32.0
const FLOOR_H := 96.0
const SLAB := 8.0 # floor slab thickness drawn at the bottom of each storey


## World rectangle of a structure whose lowest storey is `floor_index`, spanning `height` storeys.
static func room_rect(bay: int, floor_index: int, width: int, height: int = 1) -> Rect2:
	return Rect2(bay * BAY_W, -(floor_index + height) * FLOOR_H, width * BAY_W, height * FLOOR_H)


static func bay_x(bay: int) -> float:
	return bay * BAY_W


static func floor_top_y(floor_index: int) -> float:
	return -(floor_index + 1) * FLOOR_H


## Grid cell containing a world point (may be outside the plot).
static func cell_at(world: Vector2) -> Vector2i:
	return Vector2i(floori(world.x / BAY_W), floori(-world.y / FLOOR_H))


## Left bay for a room of `width` centred on the pointer, snapped to the grid.
static func placement_bay(world: Vector2, width: int) -> int:
	return roundi(world.x / BAY_W - width / 2.0)


## Buildable area in world space: `floors` storeys above ground and `basements` below it.
static func plot_rect(plot_width: int, floors: int, basements: int = 0) -> Rect2:
	return Rect2(0, -floors * FLOOR_H, plot_width * BAY_W, (floors + basements) * FLOOR_H)
