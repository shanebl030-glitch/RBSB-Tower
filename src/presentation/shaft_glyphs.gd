## Original stroke glyphs for the large floor numbers painted on lift shaft panels: the digits,
## G (ground) and B (basement), drawn as thick mitred strokes so they stay crisp at every
## zoom (vector, recorded into the shaft's cached mesh). Designed for this game.
## Strokes are cheap on purpose (one quad per segment, nothing else): every shaft storey carries a
## number, a big tower has hundreds of them, and a software renderer pays for every vertex
## (measured: round joints made the many-shaft U4 test tower 28% slower at wide zoom).
## Created By Shane BlackbuRn
class_name ShaftGlyphs
extends RefCounted

## Each glyph: strokes (polylines) on a 4 x 7 grid, y down.
const GRID_W := 4.0
const GRID_H := 7.0
const GAP := 1.8 # between characters, in grid units (wider than a stroke: letters never touch)
const STROKE := 0.13 # stroke width as a share of the box height

const GLYPHS := {
	"0": [[Vector2(0, 1), Vector2(1, 0), Vector2(3, 0), Vector2(4, 1), Vector2(4, 6), Vector2(3, 7), Vector2(1, 7), Vector2(0, 6), Vector2(0, 1)]],
	"1": [[Vector2(0.9, 1.5), Vector2(2.4, 0), Vector2(2.4, 7)]],
	"2": [[Vector2(0, 1), Vector2(1, 0), Vector2(3, 0), Vector2(4, 1), Vector2(4, 2.6), Vector2(0, 7), Vector2(4, 7)]],
	"3": [[Vector2(0, 0.7), Vector2(0.8, 0), Vector2(3.2, 0), Vector2(4, 0.8), Vector2(4, 2.6), Vector2(3.2, 3.4), Vector2(1.4, 3.4)],
			[Vector2(3.2, 3.4), Vector2(4, 4.2), Vector2(4, 6.2), Vector2(3.2, 7), Vector2(0.8, 7), Vector2(0, 6.3)]],
	"4": [[Vector2(3, 7), Vector2(3, 0), Vector2(0, 4.8), Vector2(4, 4.8)]],
	"5": [[Vector2(4, 0), Vector2(0.3, 0), Vector2(0, 3.2), Vector2(3, 3), Vector2(4, 4), Vector2(4, 6), Vector2(3, 7), Vector2(1, 7), Vector2(0, 6.3)]],
	"6": [[Vector2(3.6, 0.3), Vector2(3, 0), Vector2(1, 0), Vector2(0, 1), Vector2(0, 6), Vector2(1, 7), Vector2(3, 7), Vector2(4, 6),
			Vector2(4, 4.4), Vector2(3, 3.4), Vector2(1, 3.4), Vector2(0, 4.4)]],
	"7": [[Vector2(0, 0), Vector2(4, 0), Vector2(1.4, 7)]],
	"8": [[Vector2(1, 0), Vector2(3, 0), Vector2(3.8, 0.8), Vector2(3.8, 2.6), Vector2(3, 3.4), Vector2(1, 3.4), Vector2(0.2, 2.6), Vector2(0.2, 0.8), Vector2(1, 0)],
			[Vector2(1, 3.4), Vector2(3, 3.4), Vector2(4, 4.4), Vector2(4, 6), Vector2(3, 7), Vector2(1, 7), Vector2(0, 6), Vector2(0, 4.4), Vector2(1, 3.4)]],
	"9": [[Vector2(0.4, 6.7), Vector2(1, 7), Vector2(3, 7), Vector2(4, 6), Vector2(4, 1), Vector2(3, 0), Vector2(1, 0), Vector2(0, 1),
			Vector2(0, 2.6), Vector2(1, 3.6), Vector2(3, 3.6), Vector2(4, 2.6)]],
	"G": [[Vector2(4, 1), Vector2(3, 0), Vector2(1, 0), Vector2(0, 1), Vector2(0, 6), Vector2(1, 7), Vector2(3, 7), Vector2(4, 6), Vector2(4, 4), Vector2(2.2, 4)]],
	"B": [[Vector2(0, 0), Vector2(0, 7), Vector2(3, 7), Vector2(4, 6), Vector2(4, 4.4), Vector2(3, 3.5), Vector2(0, 3.5)],
			[Vector2(0, 0), Vector2(2.8, 0), Vector2(3.7, 0.9), Vector2(3.7, 2.6), Vector2(2.8, 3.5)]],
}


static func has_all(text: String) -> bool:
	for i in text.length():
		if not GLYPHS.has(text[i]):
			return false
	return true


## Width of `text` drawn in a box `box_h` tall, strokes included.
static func text_width(text: String, box_h: float) -> float:
	var sw := box_h * STROKE
	var u := (box_h - sw) / GRID_H
	var n := text.length()
	return 0.0 if n == 0 else n * GRID_W * u + (n - 1) * GAP * u + sw


## Draws `text` centred in `box` (strokes stay inside it).
static func draw_text(ci: Object, text: String, box: Rect2, color: Color) -> void:
	var sw := box.size.y * STROKE
	var u := (box.size.y - sw) / GRID_H
	var x := box.get_center().x - text_width(text, box.size.y) * 0.5 + sw * 0.5
	var y := box.position.y + sw * 0.5
	for i in text.length():
		for stroke: Array in GLYPHS.get(text[i], []):
			var pts := PackedVector2Array()
			for p: Vector2 in stroke:
				pts.append(Vector2(x + p.x * u, y + p.y * u))
			_stroke(ci, pts, color, sw)
		x += (GRID_W + GAP) * u


## A thick polyline as one quad per segment with mitred corners (both neighbours meet at the
## mitre line: clean corners, no extra triangles). Open ends get a square cap of half a stroke; a
## closed stroke (first point = last) is mitred at its start too. Very sharp corners are limited.
static func _stroke(ci: Object, pts: PackedVector2Array, color: Color, sw: float) -> void:
	var h := sw * 0.5
	var n := pts.size()
	if n < 2:
		return
	var closed := n > 2 and pts[0].distance_squared_to(pts[n - 1]) < 0.0001
	var dirs: Array[Vector2] = []
	for i in n - 1:
		dirs.append((pts[i + 1] - pts[i]).normalized())
	# Offset (left side) at every point: a mitre at corners, the plain normal at open ends.
	var offs: Array[Vector2] = []
	var ends: Array[Vector2] = [] # cap extension along the stroke at open ends
	for i in n:
		var d_in: Vector2 = dirs[i - 1] if i > 0 else (dirs[n - 2] if closed else Vector2.ZERO)
		var d_out: Vector2 = dirs[i] if i < n - 1 else (dirs[0] if closed else Vector2.ZERO)
		if d_in == Vector2.ZERO or d_out == Vector2.ZERO:
			var d: Vector2 = d_out if d_in == Vector2.ZERO else d_in
			offs.append(d.orthogonal() * h)
			ends.append(-d * h if d_in == Vector2.ZERO else d * h)
			continue
		var m := (d_in.orthogonal() + d_out.orthogonal()).normalized()
		var c := maxf(m.dot(d_in.orthogonal()), 0.35) # limits the mitre at sharp corners
		offs.append(m * (h / c))
		ends.append(Vector2.ZERO)
	for i in n - 1:
		var a := pts[i] + ends[i]
		var b := pts[i + 1] + ends[i + 1]
		Paint.colored_polygon(ci, PackedVector2Array([a + offs[i], b + offs[i + 1], b - offs[i + 1], a - offs[i]]), color)
