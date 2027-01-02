## P3.2 / owner playtest fix (James 8288648399): the night seen through the flats' windows. After dusk the
## painted daytime view is covered by dark glass with a few lit windows of the city beyond. The glass is part of
## the wall behind the people, so this layer is drawn over the rooms and BEHIND the people layer. It used to be
## drawn in the lighting layer above the people, which covered heads and torsos in front of a window while their
## legs stayed visible. The dimming of unlit rooms stays in the lighting layer, above the people, as designed.
## Drawing only. Created By Shane BlackbuRn
class_name NightGlassLayer
extends Node2D

## The night seen through a window.
const NIGHT_GLASS := Color(0.05, 0.08, 0.17)

var _windows: Array[Rect2] = []
var _window_night: float = 0.0


## Flat windows (world rects) and how strongly the night shows through them (0 by day).
func set_windows(windows: Array[Rect2], night: float) -> void:
	if windows == _windows and is_equal_approx(night, _window_night):
		return
	_windows = windows
	_window_night = night
	queue_redraw()


func window_night() -> float:
	return _window_night


## The window rects currently darkened (tests).
func night_windows() -> Array[Rect2]:
	return _windows if _window_night > 0.0 else ([] as Array[Rect2])


func _draw() -> void:
	if _window_night <= 0.0:
		return
	for w: Rect2 in _windows:
		draw_rect(w, Color(NIGHT_GLASS, _window_night))
		# A few lit windows of the city beyond, in the glass.
		var k := int(w.position.x * 7.0 + w.position.y * 3.0)
		for i in 3:
			var p := w.position + Vector2(fposmod(k * (i + 3) * 1.37, w.size.x - 4.0) + 1.0, w.size.y * (0.45 + 0.15 * i))
			draw_rect(Rect2(p, Vector2(2, 1.5)), Color(1.0, 0.85, 0.5, 0.6 * _window_night))
