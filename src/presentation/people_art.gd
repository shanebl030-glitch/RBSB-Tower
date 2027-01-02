## Original procedural figures for the people simulation, side-on in the cutaway. Each person
## has a stable look derived from their id (skin, hair, clothes, height), office staff dress
## for work, residents and visitors casually. The walk cycle is driven by distance walked, so
## it freezes when the game is paused and speeds up with the game.
class_name PeopleArt
extends RefCounted

const SKIN: Array[Color] = [Color("f1c9a5"), Color("e0ac83"), Color("c68863"), Color("9c6644"), Color("6f4a32"), Color("f6d8bf")]
const HAIR: Array[Color] = [Color("2b211c"), Color("4a3326"), Color("7a4e2d"), Color("b98a4c"), Color("d8c07d"), Color("8d8d8d"), Color("1c1c22")]
const SUITS: Array[Color] = [Color("2d3a4f"), Color("3b3f46"), Color("23262b"), Color("4b5563"), Color("2f4a5c"), Color("5a4636")]
const CASUAL_TOPS: Array[Color] = [Color("c0473b"), Color("3f7cac"), Color("e0b648"), Color("5e9e6e"), Color("8c5fa8"), Color("e07c3e"), Color("d8d2c4"), Color("3a8f8f")]
const CASUAL_BOTTOMS: Array[Color] = [Color("2e3f5e"), Color("4a4a4a"), Color("6b5a45"), Color("2b2b2f"), Color("7d8a96")]
## Standing height in pixels (a storey is 96 px): about 1.6-1.85 m at this scale.
const HEIGHT_MIN := 44.0
const HEIGHT_SPREAD := 6.0
## The founder's drawn height: 1.80 m on the scale above (44 px = 1.6 m, 50 px = 1.85 m).
const FOUNDER_HEIGHT := 48.8


class Look:
	var height: float = 47.0
	var skin: Color
	var hair: Color
	## 0 short, 1 long, 2 very short / shaved
	var hair_style: int = 0
	var top: Color
	var bottom: Color
	var shoes: Color = Color("1e1b19")
	var suit: bool = false
	var tie: Color = Color.TRANSPARENT
	var bag: bool = false


static func look_for(person_id: int, kind: Person.Kind) -> Look:
	var h := TowerSim.hash3(person_id, 7919, int(kind))
	var l := Look.new()
	l.height = HEIGHT_MIN + float(h % 1000) / 1000.0 * HEIGHT_SPREAD
	l.skin = SKIN[(h >> 3) % SKIN.size()]
	l.hair = HAIR[(h >> 6) % HAIR.size()]
	l.hair_style = (h >> 9) % 3
	match kind:
		Person.Kind.WORKER:
			l.suit = true
			l.top = SUITS[(h >> 11) % SUITS.size()]
			l.bottom = l.top.darkened(0.15)
			if (h >> 14) % 2 == 0:
				l.tie = [Color("9b2335"), Color("2f5d8a"), Color("4f6d3a"), Color("6b4b8a")][(h >> 15) % 4]
			l.bag = (h >> 17) % 3 == 0
		Person.Kind.FOUNDER:
			# F1/FS1: one fixed outfit in the colours of his approved one (black polo, jeans, dark
			# shoes) and his recorded 1.80 m, so his Classic figure (the fallback without his
			# private sprite set) matches him. A plain figure, not a likeness (G5).
			l.top = Color("1c1c1e")
			l.bottom = Color("3f5f8a")
			l.shoes = Color("2a2522")
			l.height = FOUNDER_HEIGHT
		_:
			l.top = CASUAL_TOPS[(h >> 11) % CASUAL_TOPS.size()]
			l.bottom = CASUAL_BOTTOMS[(h >> 14) % CASUAL_BOTTOMS.size()]
			l.bag = kind == Person.Kind.VISITOR and (h >> 17) % 2 == 0
			if (h >> 18) % 3 == 0:
				l.shoes = Color("e8e4dc")
	return l


## Draws a person standing with their feet at `foot`. `facing` +1 right / -1 left. `phase` is
## the walk-cycle angle (radians); `walking` false gives a standing pose. `detail` false draws
## a simplified figure for far zoom. `shade` < 1 darkens (people further back in a lift car).
## `sit` 0..1 lowers them onto a seat `seat_h` above `foot` (P3.1: desks, café seats, sofa), the
## hips over `foot`, knees forward and feet on the floor; 0 is standing.
## RL1: `typing` >= 0 (seated at a desk) brings the arms forward to the keyboard, the near hand
## moving a little with `typing` (a phase in radians). `hand_lift` raises those hands (and, half as
## much, the elbows) by that many px, so they can rest on a higher desk or table top; 0, the default,
## is the game's pose (interior depth stage 3 look preview only, for now).
static func draw_person(ci: Object, foot: Vector2, facing: float, look: Look, phase: float, walking: bool,
		detail: bool = true, shade: float = 1.0, sit: float = 0.0, seat_h: float = 0.0, typing: float = -1.0,
		hand_lift: float = 0.0) -> void:
	var h := look.height
	var top := look.top.darkened(1.0 - shade)
	var bottom := look.bottom.darkened(1.0 - shade)
	var skin := look.skin.darkened(1.0 - shade)
	sit = clampf(sit, 0.0, 1.0) if seat_h > 0.0 else 0.0
	var drop := sit * maxf(h * 0.47 - seat_h, 0.0) # how far the hips (and all above) come down
	var hip := Vector2(foot.x, foot.y - h * 0.47 + drop)
	var shoulder_y := foot.y - h * 0.80 + drop
	var head_c := Vector2(foot.x + facing * 0.6, foot.y - h * 0.895 + drop)
	var head_r := h * 0.092
	if not detail:
		ci.draw_rect(Rect2(foot.x - 2.5, hip.y, 5 + sit * 4.0, foot.y - hip.y), bottom)
		ci.draw_rect(Rect2(foot.x - 3.5, shoulder_y, 7, hip.y - shoulder_y + 1), top)
		ci.draw_rect(Rect2(head_c.x - head_r, head_c.y - head_r, head_r * 2, head_r * 2), skin)
		return
	if sit > 0.0:
		_seated_legs(ci, foot, hip, facing, look, bottom, h, sit, shade)
	# Contact shadow.
	Paint.colored_polygon(ci, PackedVector2Array([foot + Vector2(-6, 0.5), foot + Vector2(-3, -1), foot + Vector2(3, -1),
			foot + Vector2(6, 0.5), foot + Vector2(3, 1.5), foot + Vector2(-3, 1.5)]), Color(0, 0, 0, 0.22 * shade))
	var swing := sin(phase) if walking and sit <= 0.0 else 0.0
	var stride := 6.0 * swing
	# Legs: the far leg first (slightly darker), then the near one.
	var far_foot := Vector2(foot.x - stride * facing, foot.y)
	var near_foot := Vector2(foot.x + stride * facing, foot.y)
	var far_knee := (hip + far_foot) * 0.5 + Vector2(facing * (1.5 + maxf(-swing, 0.0) * 2.0), 0)
	var near_knee := (hip + near_foot) * 0.5 + Vector2(facing * (1.5 + maxf(swing, 0.0) * 2.0), 0)
	if sit <= 0.0:
		_limb(ci, hip, far_knee, far_foot - Vector2(0, 1.5), bottom.darkened(0.25), 3.6)
		ci.draw_rect(Rect2(far_foot.x - 1.5 + facing * 1.5 - 1.5, far_foot.y - 2.5, 5, 2.5), look.shoes.darkened(0.2))
	# Far arm behind the body.
	var arm_len := h * 0.33
	var typing_now := typing >= 0.0 and sit >= 1.0
	var far_hand := Vector2(foot.x - facing * 0.5 + swing * 4.0 * facing, shoulder_y + 2 + arm_len)
	var far_elbow := Vector2(foot.x + swing * 2.0 * facing, shoulder_y + arm_len * 0.5 + 2)
	if typing_now:
		far_elbow = Vector2(foot.x + facing * 2.5, shoulder_y + arm_len * 0.62 - hand_lift * 0.5)
		far_hand = Vector2(foot.x + facing * 8.0, hip.y - 0.5 + 0.4 * sin(typing * 1.7 + 1.3) - hand_lift)
	_limb(ci, Vector2(foot.x - facing * 1.0, shoulder_y + 2), far_elbow, far_hand, top.darkened(0.3), 2.8)
	if sit <= 0.0:
		_limb(ci, hip, near_knee, near_foot - Vector2(0, 1.5), bottom, 3.8)
		ci.draw_rect(Rect2(near_foot.x - 1.5 + facing * 1.5 - 1.5, near_foot.y - 2.5, 5, 2.5), look.shoes)
	# Torso: shoulders a little wider than the waist; jacket or top.
	var torso := PackedVector2Array([
		Vector2(foot.x - 4.6, shoulder_y + 1.0), Vector2(foot.x - 3.6, shoulder_y - 0.5),
		Vector2(foot.x + 3.6, shoulder_y - 0.5), Vector2(foot.x + 4.6, shoulder_y + 1.0),
		Vector2(foot.x + 4.0, hip.y + 1.5), Vector2(foot.x - 4.0, hip.y + 1.5)])
	Paint.colored_polygon(ci, torso, top)
	# Light from above: a soft highlight on the shoulders.
	ci.draw_rect(Rect2(foot.x - 3.6, shoulder_y - 0.5, 7.2, 1.2), Color(1, 1, 1, 0.10 * shade))
	if look.suit:
		# Shirt collar and tie at the front of the jacket.
		var fx := foot.x + facing * 2.6
		Paint.colored_polygon(ci, PackedVector2Array([Vector2(fx - 1.4, shoulder_y), Vector2(fx + 1.4, shoulder_y),
				Vector2(fx, shoulder_y + 5.0)]), Color("eef1f4").darkened(1.0 - shade))
		if look.tie.a > 0.0:
			ci.draw_line(Vector2(fx, shoulder_y + 1.0), Vector2(fx, shoulder_y + 8.0), look.tie.darkened(1.0 - shade), 1.2)
	else:
		ci.draw_rect(Rect2(foot.x - 4.0, hip.y - 0.5, 8.0, 2.0), bottom.darkened(0.2))
	# Neck and head.
	ci.draw_rect(Rect2(foot.x - 1.3 + facing * 0.4, shoulder_y - 2.6, 2.6, 3.0), skin.darkened(0.08))
	ci.draw_circle(head_c, head_r, skin)
	# Nose and a hint of an eye on the facing side.
	ci.draw_rect(Rect2(head_c.x + facing * head_r - (1.0 if facing > 0 else 0.0), head_c.y - 0.2, 1.0, 1.4), skin.darkened(0.12))
	ci.draw_rect(Rect2(head_c.x + facing * head_r * 0.45 - 0.5, head_c.y - 1.2, 1.0, 1.0), Color(0.12, 0.1, 0.1, 0.8 * shade))
	_hair(ci, head_c, head_r, facing, look, shade)
	# Near arm in front, with the hand (and a bag for some).
	var near_hand := Vector2(foot.x + facing * 0.5 - swing * 4.0 * facing, shoulder_y + 2 + arm_len)
	var near_elbow := Vector2(foot.x - swing * 2.0 * facing + facing * 0.8, shoulder_y + arm_len * 0.5 + 2)
	if typing_now:
		near_elbow = Vector2(foot.x + facing * 3.0, shoulder_y + arm_len * 0.65 - hand_lift * 0.5)
		near_hand = Vector2(foot.x + facing * (9.0 + 0.5 * sin(typing * 0.9)), hip.y - 1.0 + 0.6 * sin(typing) - hand_lift)
	_limb(ci, Vector2(foot.x + facing * 1.0, shoulder_y + 2), near_elbow, near_hand, top.darkened(0.08), 3.0)
	ci.draw_circle(near_hand + Vector2(0, 0.6), 1.5, skin)
	if look.bag and not typing_now:
		var bag_col := Color("5a3b26") if look.suit else Color("b5835a")
		ci.draw_rect(Rect2(near_hand.x - 3.0, near_hand.y + 1.0, 6.0, 5.0), bag_col.darkened(1.0 - shade))
		ci.draw_line(near_hand + Vector2(-2, 1.5), near_hand + Vector2(0, -0.5), bag_col.darkened(0.3), 0.8)


## RL1: a person lying asleep, head at `head` and body along +x for `length` px, under covers:
## the bed's duvet (`cover`) or, on a sofa bed, their own blanket. Eyes closed. `detail` false
## draws the far-zoom simplified figure.
static func draw_lying(ci: Object, head: Vector2, length: float, look: Look, shade: float, detail: bool, cover: Color) -> void:
	var skin := look.skin.darkened(1.0 - shade)
	var cov := cover.darkened(1.0 - shade)
	var r := look.height * 0.092
	if not detail:
		ci.draw_rect(Rect2(head.x + r, head.y - r * 0.6, length - r, r * 1.6), cov)
		ci.draw_rect(Rect2(head.x - r, head.y - r, r * 2, r * 2), skin)
		return
	# Shoulders in their nightwear between the pillow and the covers.
	ci.draw_rect(Rect2(head.x + r * 0.6, head.y - r * 0.7, r * 1.8, r * 1.7), look.top.lightened(0.15).darkened(1.0 - shade))
	# The covers over the body: a long low hump, higher over the hips, tapering to the feet.
	var x0 := head.x + r * 1.6
	var x1 := head.x + length
	var base := head.y + r * 1.1
	var hump := PackedVector2Array([
		Vector2(x0, base), Vector2(x0, head.y - r * 0.85), Vector2(x0 + (x1 - x0) * 0.35, head.y - r * 1.15),
		Vector2(x0 + (x1 - x0) * 0.7, head.y - r * 0.75), Vector2(x1 - 3.0, head.y - r * 0.55), Vector2(x1, head.y - r * 0.1),
		Vector2(x1, base)])
	Paint.colored_polygon(ci, hump, cov)
	ci.draw_line(Vector2(x0, head.y - r * 0.85), Vector2(x0 + (x1 - x0) * 0.35, head.y - r * 1.15), Color(1, 1, 1, 0.18 * shade), 1.0)
	ci.draw_line(Vector2(x0 + 1.0, head.y - r * 0.6), Vector2(x0 + 1.0, base - 1.0), Color(0, 0, 0, 0.12 * shade), 1.0)
	# Head on the pillow, hair towards the headboard, a closed eye.
	ci.draw_circle(head, r, skin)
	var hair := look.hair.darkened(1.0 - shade)
	if look.hair_style == 2:
		ci.draw_arc(head, r, PI * 0.55, PI * 1.45, 8, hair, 1.2)
	else:
		var pts := PackedVector2Array()
		for i in 9:
			var a := PI * 0.5 + PI * i / 8.0
			pts.append(head + Vector2(cos(a), sin(a)) * (r + 0.6))
		Paint.colored_polygon(ci, pts, hair)
		if look.hair_style == 1:
			ci.draw_rect(Rect2(head.x - r - 2.0, head.y - r * 0.4, 2.4, r * 1.4), hair)
	ci.draw_line(head + Vector2(r * 0.15, -r * 0.35), head + Vector2(r * 0.6, -r * 0.3), Color(0.12, 0.1, 0.1, 0.7 * shade), 0.8)


## Stage 3 integration (2.5D interiors only; James 8302881646): a customer seated on a counter stool facing the
## counter in front of them, seen from behind. The seat of their trousers rests on the stool top (seat_h + 1), the
## calves hang apart so the stool's post shows between them, the heels rest on the footrest ring
## (FurnitureAnchors.STOOL_FOOTREST) and the forearms on the counter top `rest` px above the floor. From behind the
## back of the head is hair for every style (a very short cut is a close crop, a little lighter).
static func draw_back_sitter(ci: Object, foot: Vector2, look: Look, seat_h: float, rest: float, shade: float) -> void:
	var h := look.height
	var dim := 1.0 - shade
	var top := look.top.darkened(dim)
	var bottom := look.bottom.darkened(dim)
	var skin := look.skin.darkened(dim)
	var hair := look.hair.darkened(dim)
	var hip := foot.y - seat_h
	var ring := foot.y - FurnitureAnchors.STOOL_FOOTREST
	var shoulder := hip - h * 0.33
	var head_c := Vector2(foot.x, hip - h * 0.425)
	var r := h * 0.092
	var calf := bottom.darkened(0.12)
	for sx: float in [-1.0, 1.0]:
		ci.draw_line(Vector2(foot.x + sx * 2.6, hip + 1.0), Vector2(foot.x + sx * 2.9, ring - 1.2), calf, 2.6)
		ci.draw_rect(Rect2(foot.x + sx * 2.9 - 1.6, ring - 2.0, 3.2, 2.0), look.shoes.darkened(dim))
	ci.draw_rect(Rect2(foot.x - 4.8, hip - 2.0, 9.6, 3.5), bottom)
	for side: float in [-1.0, 1.0]:
		var sh := Vector2(foot.x + side * 4.3, shoulder + 1.5)
		var el := Vector2(foot.x + side * 5.6, foot.y - rest - 0.5)
		ci.draw_line(sh, el, top.darkened(0.15), 2.9)
		ci.draw_circle(el, 1.4, top.darkened(0.15))
	Paint.colored_polygon(ci, PackedVector2Array([Vector2(foot.x - 4.8, shoulder + 1.0), Vector2(foot.x - 3.8, shoulder - 0.5),
			Vector2(foot.x + 3.8, shoulder - 0.5), Vector2(foot.x + 4.8, shoulder + 1.0), Vector2(foot.x + 4.2, hip - 0.5),
			Vector2(foot.x - 4.2, hip - 0.5)]), top)
	ci.draw_rect(Rect2(foot.x - 3.8, shoulder - 0.5, 7.6, 1.2), Color(1, 1, 1, 0.10 * shade))
	ci.draw_line(Vector2(foot.x, shoulder + 2.0), Vector2(foot.x, hip - 1.0), top.darkened(0.12), 0.6)
	ci.draw_rect(Rect2(foot.x - 1.3, shoulder - 2.6, 2.6, 3.0), skin.darkened(0.08))
	ci.draw_circle(head_c, r, skin)
	ci.draw_circle(head_c + Vector2(-r, 0.4), 1.0, skin.darkened(0.06))
	ci.draw_circle(head_c + Vector2(r, 0.4), 1.0, skin.darkened(0.06))
	var pts := PackedVector2Array()
	for k in 15:
		var a := PI * (0.80 + 1.40 * k / 14.0)
		pts.append(head_c + Vector2(cos(a), sin(a)) * (r + (0.5 if look.hair_style != 2 else 0.1)))
	pts.append(head_c + Vector2(r * 0.55, r * 0.85))
	pts.append(head_c + Vector2(-r * 0.55, r * 0.85))
	Paint.colored_polygon(ci, pts, hair if look.hair_style != 2 else hair.lerp(skin, 0.3))
	ci.draw_line(head_c + Vector2(-r * 0.45, r * 0.8), head_c + Vector2(r * 0.45, r * 0.8), hair.darkened(0.2), 0.6)


## Seated (or sitting down) legs: thighs swing forward towards level, shins drop to the floor.
static func _seated_legs(ci: Object, foot: Vector2, hip: Vector2, facing: float, look: Look, bottom: Color,
		h: float, sit: float, shade: float) -> void:
	var thigh := h * 0.24
	var knee := hip + Vector2(facing * thigh * sit, (foot.y - hip.y) * 0.5 * (1.0 - sit) - 1.0 * sit)
	var heel := Vector2(knee.x + facing * 1.0, foot.y)
	for k in 2: # far leg (darker, a little behind) then the near one
		var off := Vector2(-facing * 1.2, 0) if k == 0 else Vector2.ZERO
		var col := bottom.darkened(0.25) if k == 0 else bottom
		_limb(ci, hip + off, knee + off, heel + off - Vector2(0, 1.5), col, 3.6 if k == 0 else 3.8)
		ci.draw_rect(Rect2(heel.x + off.x - 1.5 + facing * 1.5 - 1.5, foot.y - 2.5, 5, 2.5), look.shoes.darkened(0.2 if k == 0 else 0.0))
	Paint.colored_polygon(ci, PackedVector2Array([foot + Vector2(-5, 0.5), foot + Vector2(facing * thigh, -1),
			foot + Vector2(facing * thigh, 1.5)]), Color(0, 0, 0, 0.16 * shade))


static func _limb(ci: Object, a: Vector2, joint: Vector2, b: Vector2, color: Color, width: float) -> void:
	ci.draw_line(a, joint, color, width)
	ci.draw_line(joint, b, color, width * 0.9)
	ci.draw_circle(joint, width * 0.45, color)


static func _hair(ci: Object, c: Vector2, r: float, facing: float, look: Look, shade: float) -> void:
	var col := look.hair.darkened(1.0 - shade)
	match look.hair_style:
		2:
			ci.draw_arc(c, r, PI * 1.05, PI * 1.95, 8, col, 1.2)
		_:
			# Cap of hair over the crown, reaching lower at the back of the head (convex outline).
			var pts := PackedVector2Array()
			var back_low := c + Vector2(-facing * (r + 0.6), r * 0.35)
			if facing > 0:
				pts.append(back_low)
			for i in 9:
				var a := PI + PI * i / 8.0
				pts.append(c + Vector2(cos(a), sin(a)) * (r + 0.6))
			if facing <= 0:
				pts.append(back_low)
			Paint.colored_polygon(ci, pts, col)
			if look.hair_style == 1:
				# Longer hair falling behind the neck.
				var bx := c.x - facing * r * 0.55
				ci.draw_rect(Rect2(bx - 2.2, c.y - 1.0, 4.4, r * 1.9), col)
