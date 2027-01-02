## Interior depth stage 2 (docs/INTERIOR-DEPTH-STAGED-PROPOSAL.md): furniture contact anchors.
##
## Every seat, bed and desk a person uses has an anchor here, built from the same geometry the room art draws
## the furniture with (the surface heights below are the ones RoomArt draws; RoomArt's seat heights are derived
## from them). Each anchor gives the piece's usable span, its surface (seat top, mattress top, desk top), the
## floor line under it, which way a sitter faces on it (0 for either), and for beds where the head rests.
## The Classic figures are placed on these anchors today; the future MakeHuman seated and lying poses (stage 4)
## are to be baked against them, so both agree on contact. The check_* functions say in words how a place
## misses its anchor (floating, sinking, facing the wrong way, off the piece, feet off the floor, knees not
## under the desk); empty means it lands. Drawing only: the simulation never reads this.
## Created By Shane BlackbuRn
class_name FurnitureAnchors
extends RefCounted

const SEAT := 0
const BED := 1
const DESK := 2

## Surface heights above the floor line (px, classic scale), as drawn.
const OFFICE_CHAIR_TOP := 12.0 # task chair seat (RoomArt._desk)
const OFFICE_DESK_TOP := 21.0
const SIDE_CHAIR_TOP := 13.0 # café and meeting chairs (RoomArt._chair_side)
const CAFE_TABLE_TOP := 20.0
const STOOL_TOP := 19.0
const SOFA_SEAT_TOP := 16.0 # stage 2: was 22, above a seated person's hips (they sank 7 px into it)
const SOFA_BACK_TOP := 30.0
const BED_TOP := 16.0 # mattress
const MANAGER_CHAIR_TOP := 13.0
const MANAGER_DESK_TOP := 23.0
## Stage 3 integration (James 8302881646, café stool and leg refinement): a counter stool's footrest ring, where a
## customer seated facing the counter rests their feet, the half width of its post, and the serving counter's top,
## where their forearms rest (2.5D interiors only; the Classic drawing has no footrest).
const STOOL_FOOTREST := 7.0
const STOOL_POST_HALF := 0.7
const COUNTER_TOP := 26.5

## How far hips may press into a surface: a hard seat barely, a cushion or mattress a little. Above the surface
## by more than FLOAT_TOL is floating.
const HARD_SINK := 1.0
const SOFT_SINK := 2.0
const FLOAT_TOL := 0.5
## Classic figure heights (PeopleArt.HEIGHT_MIN .. + HEIGHT_SPREAD) and the proportions the painter uses.
const H_MIN := 44.0
const H_MAX := 50.0
const THIGH := 0.24 # of height: hip to knee when seated
const HEAD_R := 0.092 # of height
const COVER_BASE := 1.1 # a sleeper's covers reach this many head radii below the head centre
## A sleeper's head rests this far above the surface they lie on (px), whatever the furniture's scale (people
## are not scaled with re-laid furniture): the covers then rest on the mattress or cushion.
const LIE_HEAD_ABOVE := 3.0
## A sleeper's covers may float this far above the mattress (px).
const LIE_FLOAT_TOL := 1.0
## Clearance between a seated knee and the underside of a desk top (px).
const KNEE_CLEARANCE := 2.0


class Anchor:
	var kind: int = SEAT
	var piece: String = ""
	## The usable span (local px): the seat, the mattress, or the clear space under a desk top.
	var x0: float = 0.0
	var x1: float = 0.0
	## The surface (local y, y down): seat top, mattress top, desk top.
	var top: float = 0.0
	## The floor line the piece stands on (local y).
	var foot_y: float = 0.0
	## A sitter faces this way (+1 right, -1 left); 0 accepts either (a sofa, a bed edge, a stool).
	var facing: float = 0.0
	var soft: bool = false
	## Beds and sofa beds: where a sleeper's head may rest (local x).
	var head_x0: float = 0.0
	var head_x1: float = 0.0

	func _to_string() -> String:
		return "%s [%.1f-%.1f] top %.1f" % [piece, x0, x1, top]


static func _a(kind: int, piece: String, x0: float, x1: float, top: float, foot_y: float, facing: float, soft: bool) -> Anchor:
	var a := Anchor.new()
	a.kind = kind
	a.piece = piece
	a.x0 = minf(x0, x1)
	a.x1 = maxf(x0, x1)
	a.top = top
	a.foot_y = foot_y
	a.facing = facing
	a.soft = soft
	return a


## A piece drawn for a re-laid unit at x = 0 (RoomLayout.map), or classic when `it` is null.
static func _m(it: RoomLayout.Item, p: Vector2) -> Vector2:
	return p if it == null else RoomLayout.map(it, p)


static func _piece(out: Array[Anchor], it: RoomLayout.Item, kind: int, piece: String, x0: float, x1: float, top_h: float,
		floor_y: float, facing: float, soft: bool) -> Anchor:
	var a := _m(it, Vector2(x0, floor_y - top_h))
	var b := _m(it, Vector2(x1, floor_y - top_h))
	var f := _m(it, Vector2(x0, floor_y))
	var an := _a(kind, piece, a.x, b.x, a.y, f.y, facing, soft)
	out.append(an)
	return an


static func _side_chair(out: Array[Anchor], it: RoomLayout.Item, piece: String, base_x: float, facing: float) -> void:
	_piece(out, it, SEAT, piece, base_x - 6.0, base_x + 6.0, SIDE_CHAIR_TOP, RoomArt.FLOOR_Y, facing, false)


static func _office_desk(out: Array[Anchor], it: RoomLayout.Item, dx: float, lift: float) -> void:
	var fy := RoomArt.FLOOR_Y - lift
	_piece(out, it, DESK, "desk", dx - 13.0, dx + 13.0, OFFICE_DESK_TOP, fy, 0.0, false)
	_piece(out, it, SEAT, "task chair", dx + 9.0 - 5.0, dx + 9.0 + 5.0, OFFICE_CHAIR_TOP, fy, -1.0, false)


static func _sofa(out: Array[Anchor], it: RoomLayout.Item, x0: float, w: float, whole_bed: bool) -> void:
	_piece(out, it, SEAT, "sofa", x0, x0 + w, SOFA_SEAT_TOP, RoomArt.FLOOR_Y, 0.0, true)
	var bed := _piece(out, it, BED, "sofa bed", x0, x0 + w, SOFA_SEAT_TOP, RoomArt.FLOOR_Y, 0.0, true)
	bed.head_x0 = bed.x0
	bed.head_x1 = bed.x1 if whole_bed else _m(it, Vector2(x0 + 22.0, 0)).x


static func _bed(out: Array[Anchor], it: RoomLayout.Item, x0: float) -> void:
	_piece(out, it, SEAT, "bed edge", x0, x0 + 66.0, BED_TOP, RoomArt.FLOOR_Y, 0.0, true)
	var bed := _piece(out, it, BED, "bed", x0, x0 + 66.0, BED_TOP, RoomArt.FLOOR_Y, 0.0, true)
	bed.head_x0 = _m(it, Vector2(x0 + 2.0, 0)).x # the pillow
	bed.head_x1 = _m(it, Vector2(x0 + 18.0, 0)).x


## The anchors of a `type_id` room of size `s` drawn with `seed_value` and `layout` (null: classic).
static func for_room(type_id: String, s: Vector2, seed_value: int, layout: RoomLayout) -> Array[Anchor]:
	var out: Array[Anchor] = []
	match type_id:
		"office":
			if layout == null:
				var meet := RoomActivity.office_meeting_span(s, seed_value)
				var mc := (meet.x + meet.y) * 0.5
				_side_chair(out, null, "meeting chair", mc - 26.0, 1.0)
				_side_chair(out, null, "meeting chair", mc + 26.0, -1.0)
				var span := RoomArt._office_open_span(s, seed_value)
				for d: Array in RoomArt.office_desks(span.x, span.y):
					_office_desk(out, null, d[0], d[1])
			elif layout.compact:
				var u := layout.usable(layout.compact_stretch)
				_piece(out, null, DESK, "bench desk", u.x + 1.0, u.y - 1.0, OFFICE_DESK_TOP, RoomArt.FLOOR_Y, 0.0, false)
				for i in 6:
					var x: float = (layout.spot(i)[0] as Vector2).x
					_piece(out, null, SEAT, "bench stool", x - 2.5, x + 2.5, OFFICE_CHAIR_TOP, RoomArt.FLOOR_Y, 0.0, false)
			else:
				for it: RoomLayout.Item in layout.items:
					for back: bool in [false, true]:
						_office_desk(out, it, -10.5 if back else 10.5, RoomArt.OFFICE_BACK_RISE if back else 0.0)
		"cafe":
			if layout == null:
				var tables := maxi(1, int((s.x * 0.5) / 44.0))
				for i in tables:
					var tx := 22.0 + i * 44.0
					_piece(out, null, DESK, "café table", tx - 9.0, tx + 9.0, CAFE_TABLE_TOP, RoomArt.FLOOR_Y, 0.0, false)
					_side_chair(out, null, "café chair", tx - 14.0, 1.0)
					_side_chair(out, null, "café chair", tx + 14.0, -1.0)
				var seats := RoomArt.cafe_seats(s)
				for i in range(2 * tables, seats.size()):
					var sx: float = seats[i][0]
					_piece(out, null, SEAT, "stool", sx - 5.0, sx + 5.0, STOOL_TOP, RoomArt.FLOOR_Y, 0.0, false)
			elif not layout.compact:
				for it: RoomLayout.Item in layout.items:
					if it.kind == "table":
						_piece(out, it, DESK, "café table", -9.0, 9.0, CAFE_TABLE_TOP, RoomArt.FLOOR_Y, 0.0, false)
						_side_chair(out, it, "café chair", -14.0, 1.0)
						_side_chair(out, it, "café chair", 14.0, -1.0)
					else:
						_piece(out, it, SEAT, "stool", -5.0, 5.0, STOOL_TOP, RoomArt.FLOOR_Y, 0.0, false)
		"apartment":
			if layout == null:
				var bay := WorldGrid.BAY_W
				_sofa(out, null, bay * 0.5, 62.0, false)
				_bed(out, null, bay * 8.0 + 4.0 + 8.0)
			elif layout.compact:
				var u := layout.usable(layout.compact_stretch)
				_sofa(out, null, u.x + 1.0, maxf(u.y - u.x - 2.0, 8.0), true)
			else:
				for it: RoomLayout.Item in layout.items:
					match it.kind:
						"living":
							_sofa(out, it, -66.0, 62.0, false)
						"bedroom":
							_bed(out, it, -47.0)
		"manager_office":
			var mx := 72.0
			_side_chair(out, null, "meeting chair", mx - 27.0, 1.0)
			_side_chair(out, null, "meeting chair", mx + 27.0, -1.0)
			var dx := s.x - 58.0
			_piece(out, null, DESK, "executive desk", dx - 24.0, dx + 24.0, MANAGER_DESK_TOP, RoomArt.FLOOR_Y, 0.0, false)
			var cx: float = RoomArt.manager_seat(s)[0]
			_piece(out, null, SEAT, "his chair", cx - 6.0, cx + 6.0, MANAGER_CHAIR_TOP, RoomArt.FLOOR_Y, -1.0, false)
	return out


## The seat under hips at `hip` (local), or null.
static func _seat_at(anchors: Array[Anchor], x: float, kind: int) -> Array[Anchor]:
	var out: Array[Anchor] = []
	for a: Anchor in anchors:
		if a.kind == kind and x >= a.x0 - 0.01 and x <= a.x1 + 0.01:
			out.append(a)
	return out


## How a person seated with feet at `feet`, facing `facing`, hips `seat_h` above the feet (the Classic
## painter's contract: hips over the feet) misses its seat; "" when it lands.
static func check_sit(anchors: Array[Anchor], feet: Vector2, facing: float, seat_h: float) -> String:
	var hip := Vector2(feet.x, feet.y - seat_h)
	var under := _seat_at(anchors, hip.x, SEAT)
	if under.is_empty():
		return "no seat under the hips at x %.1f" % hip.x
	var best := ""
	for a: Anchor in under:
		var why := ""
		var sink := hip.y - a.top
		if absf(feet.y - a.foot_y) > 0.51:
			why = "feet at y %.1f, off the %s's floor line %.1f" % [feet.y, a.piece, a.foot_y]
		elif sink < -FLOAT_TOL:
			why = "hips float %.1f px above the %s" % [-sink, a.piece]
		elif sink > (SOFT_SINK if a.soft else HARD_SINK) + 0.01:
			why = "hips sink %.1f px into the %s" % [sink, a.piece]
		elif a.facing != 0.0 and signf(facing) != signf(a.facing):
			why = "facing %d on the %s, which faces %d" % [int(facing), a.piece, int(a.facing)]
		if why.is_empty():
			return ""
		if best.is_empty():
			best = why
	return best


## How a person lying with the head at `head` and the body `length` px along +x misses their bed; "" when
## they land: head at the pillow end, body on the mattress, covers resting on it (for every figure height).
static func check_lie(anchors: Array[Anchor], head: Vector2, length: float) -> String:
	var best := ""
	for a: Anchor in anchors:
		if a.kind != BED:
			continue
		var why := ""
		if head.x < a.head_x0 - 0.51 or head.x > a.head_x1 + 0.51:
			why = "head at x %.1f, not at the %s's head end %.1f-%.1f" % [head.x, a.piece, a.head_x0, a.head_x1]
		elif head.x + length > a.x1 + 1.0:
			why = "feet at x %.1f, past the end of the %s %.1f" % [head.x + length, a.piece, a.x1]
		else:
			for h: float in [H_MIN, H_MAX]:
				var base := head.y + h * HEAD_R * COVER_BASE
				var sink := base - a.top
				if sink < -LIE_FLOAT_TOL - 0.01:
					why = "covers float %.1f px above the %s (height %d)" % [-sink, a.piece, int(h)]
				elif sink > SOFT_SINK + 0.51:
					why = "covers sink %.1f px into the %s (height %d)" % [sink, a.piece, int(h)]
		if why.is_empty():
			return ""
		if best.is_empty():
			best = why
	return best if not best.is_empty() else "no bed"


## How a desk sitter's knees miss the space under a desk; "" when, for every figure height, the knees are
## under a desk top with clearance.
static func check_desk(anchors: Array[Anchor], feet: Vector2, facing: float, seat_h: float) -> String:
	var hip := Vector2(feet.x, feet.y - seat_h)
	for h: float in [H_MIN, H_MAX]:
		var knee := Vector2(hip.x + facing * h * THIGH, hip.y - 1.0)
		var ok := false
		for a: Anchor in _seat_at(anchors, knee.x, DESK):
			if a.top <= knee.y - KNEE_CLEARANCE:
				ok = true
				break
		if not ok:
			return "knees at x %.1f (height %d) not under a desk top" % [knee.x, int(h)]
	return ""
