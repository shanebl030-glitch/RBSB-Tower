## P3.2: dims every room whose lights are off: a little by day (daylight through the glass), a lot
## at night. Drawn above the people layer, so people in a dark room are dimmed with it, and below
## the building frame. Lit and public rooms are never dimmed. Created By Shane BlackbuRn
class_name LightingLayer
extends Node2D

var _darkness: Dictionary[int, float] = {}
var _rects: Dictionary[int, Rect2] = {}


## How dark room `room_id` is drawn (0 = not dimmed).
func darkness_of(room_id: int) -> float:
	return _darkness.get(room_id, 0.0)


## The rectangles currently dimmed (tests).
func dark_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for id: int in _rects:
		if _darkness.get(id, 0.0) > 0.0:
			out.append(_rects[id])
	return out
