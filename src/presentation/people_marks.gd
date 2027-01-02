## F2/N2: draws the selected person's ring and the Find highlight (pulsing ring and name) above
## the lighting and structure layers, so walls and night shading never cover them. The marks
## are gathered by SimLayer while it paints people in the same frame.
class_name PeopleMarks
extends Node2D

var layer: SimLayer


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if layer != null:
		layer.draw_marks(self)
