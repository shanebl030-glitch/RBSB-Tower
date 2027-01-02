## Seven-segment digits for lift floor indicators, drawn with rectangles (no font needed, so
## they can be recorded into an ArtMesh). Supports 0-9, "G", "B"/"b" and "-".
class_name SevenSeg
extends RefCounted

# Segments: a top, b upper right, c lower right, d bottom, e lower left, f upper left, g middle.
const SEGMENTS := {
	"0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc", "5": "afgcd",
	"6": "afgedc", "7": "abc", "8": "abcdefg", "9": "abcfgd", "G": "afedc", "B": "fgedc",
	"b": "fgedc", "-": "g",
}


## Width of one character cell for a digit of height `h` (including spacing).
static func advance(h: float) -> float:
	return h * 0.78


static func draw_text(ci: Object, text: String, origin: Vector2, h: float, color: Color) -> void:
	var x := origin.x
	for ch: String in text:
		draw_char(ci, ch, Vector2(x, origin.y), h, color)
		x += advance(h)


static func draw_char(ci: Object, ch: String, origin: Vector2, h: float, color: Color) -> void:
	var segs: String = SEGMENTS.get(ch, "")
	var w := h * 0.58
	var t := maxf(h * 0.2, 0.8)
	var mid := origin.y + h * 0.5
	for seg: String in segs:
		var r: Rect2
		match seg:
			"a": r = Rect2(origin.x, origin.y, w, t)
			"b": r = Rect2(origin.x + w - t, origin.y, t, h * 0.5)
			"c": r = Rect2(origin.x + w - t, mid, t, h * 0.5)
			"d": r = Rect2(origin.x, origin.y + h - t, w, t)
			"e": r = Rect2(origin.x, mid, t, h * 0.5)
			"f": r = Rect2(origin.x, origin.y, t, h * 0.5)
			"g": r = Rect2(origin.x, mid - t * 0.5, w, t)
		ci.draw_rect(r, color)
