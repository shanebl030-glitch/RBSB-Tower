## Small procedural pictogram used on tool buttons (original vector icons).
class_name ToolIcon
extends Control

var kind: String = "select"


func _init(p_kind: String = "select") -> void:
	kind = p_kind
	custom_minimum_size = Vector2(28, 30)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var s := size
	var c := s * 0.5
	var ink := Color("e9eef2")
	match kind:
		"select":
			Paint.colored_polygon(self, PackedVector2Array([c + Vector2(-7, -10), c + Vector2(7, 2), c + Vector2(1, 3), c + Vector2(5, 11), c + Vector2(2, 12), c + Vector2(-2, 4), c + Vector2(-7, 8)]), ink)
		"lobby":
			draw_rect(Rect2(c.x - 11, c.y - 7, 22, 17), Color("c9b89b"))
			draw_rect(Rect2(c.x - 5, c.y - 1, 10, 11), Color("8fc3e8"))
			draw_line(Vector2(c.x, c.y - 1), Vector2(c.x, c.y + 10), Color("2a3038"), 1.5)
			draw_rect(Rect2(c.x - 13, c.y - 10, 26, 3), Color("2a3038"))
		"cafe":
			draw_rect(Rect2(c.x - 8, c.y - 3, 13, 11), ink)
			draw_arc(Vector2(c.x + 6, c.y + 2), 4, -PI * 0.5, PI * 0.5, 10, ink, 2.0, true)
			draw_rect(Rect2(c.x - 11, c.y + 9, 19, 2), ink)
			for i in 2:
				draw_arc(Vector2(c.x - 4 + i * 5, c.y - 8), 2.5, PI * 0.5, PI * 1.5, 6, Color(ink, 0.7), 1.2, true)
		"office":
			draw_rect(Rect2(c.x - 11, c.y - 9, 22, 14), Color("3a6ea5"))
			draw_rect(Rect2(c.x - 9, c.y - 7, 18, 10), Color("8fd3ff"))
			draw_rect(Rect2(c.x - 2, c.y + 5, 4, 4), ink)
			draw_rect(Rect2(c.x - 7, c.y + 9, 14, 2), ink)
		"manager_office":
			# M3: a wooden desk with a gold name plate and a screen.
			draw_rect(Rect2(c.x - 12, c.y + 1, 24, 3), Color("8c6a4c"))
			draw_rect(Rect2(c.x - 11, c.y + 4, 22, 7), Color("6f533c"))
			draw_rect(Rect2(c.x - 5, c.y + 5, 10, 3), Color("d4af37"))
			draw_rect(Rect2(c.x - 7, c.y - 10, 14, 9), Color("22272e"))
			draw_rect(Rect2(c.x - 6, c.y - 9, 12, 7), Color("8fd3ff"))
			draw_rect(Rect2(c.x - 1, c.y - 1, 2, 2), Color("22272e"))
		"apartment":
			Paint.colored_polygon(self, PackedVector2Array([c + Vector2(-12, -1), c + Vector2(0, -11), c + Vector2(12, -1)]), Color("e8a33d"))
			draw_rect(Rect2(c.x - 9, c.y - 1, 18, 12), ink)
			draw_rect(Rect2(c.x - 3, c.y + 4, 6, 7), Color("6b4a33"))
		"stairs":
			var steps := PackedVector2Array([c + Vector2(-12, 11)])
			for i in 5:
				steps.append(c + Vector2(-12 + i * 5, 11 - (i + 1) * 4))
				steps.append(c + Vector2(-7 + i * 5, 11 - (i + 1) * 4))
			steps.append(c + Vector2(13, 11))
			Paint.colored_polygon(self, steps, Color("b8c0c8"))
			draw_line(c + Vector2(-12, 3), c + Vector2(12, -15), ink, 1.5, true)
		"lift":
			draw_rect(Rect2(c.x - 10, c.y - 12, 20, 24), Color("5d6670"))
			draw_rect(Rect2(c.x - 7, c.y - 4, 14, 14), Color("d9dde1"))
			draw_line(Vector2(c.x, c.y - 4), Vector2(c.x, c.y + 10), Color("5d6670"), 1.2)
			Paint.colored_polygon(self, PackedVector2Array([c + Vector2(-3, -7), c + Vector2(0, -10), c + Vector2(3, -7)]), Color("ffc857"))
			draw_line(Vector2(c.x, c.y - 12), Vector2(c.x, c.y - 10), ink, 1.0)
		"demolish":
			draw_line(c + Vector2(-9, 9), c + Vector2(6, -6), Color("c8ccd2"), 3.0, true)
			Paint.colored_polygon(self, PackedVector2Array([c + Vector2(1, -12), c + Vector2(11, -2), c + Vector2(8, 1), c + Vector2(-2, -9)]), Color("ff7a6b"))
