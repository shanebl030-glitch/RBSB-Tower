## Draws the building envelope derived from the room layout: roof parapets with rooftop
## equipment on exposed tops and facade columns on exposed sides. Redrawn when rooms change.
class_name StructureLayer
extends Node2D

var state: TowerState


func _draw() -> void:
	if state == null:
		return
	var bw := WorldGrid.BAY_W
	for r: RoomInstance in state.rooms():
		var rect := WorldGrid.room_rect(r.bay, r.floor_index, r.width)
		# Exposed roof segments.
		var b := r.bay
		while b < r.end_bay():
			if state.is_occupied(b, r.floor_index + 1):
				b += 1
				continue
			var start := b
			while b < r.end_bay() and not state.is_occupied(b, r.floor_index + 1):
				b += 1
			var seg := Rect2(start * bw, rect.position.y - 7, (b - start) * bw, 7)
			Paint.vgrad(self, seg, Color("8b939d"), Color("5d646d"))
			draw_line(seg.position, Vector2(seg.end.x, seg.position.y), Color("c3cad2"), 1.0)
			_rooftop_details(seg, r)
		# Exposed sides become solid facade columns.
		if not state.is_occupied(r.bay - 1, r.floor_index):
			_column(Rect2(rect.position.x - 3, rect.position.y - (0.0 if state.is_occupied(r.bay, r.floor_index + 1) else 7.0), 4, rect.size.y + (0.0 if state.is_occupied(r.bay, r.floor_index + 1) else 7.0)))
		if not state.is_occupied(r.end_bay(), r.floor_index):
			_column(Rect2(rect.end.x - 1, rect.position.y - (0.0 if state.is_occupied(r.end_bay() - 1, r.floor_index + 1) else 7.0), 4, rect.size.y + (0.0 if state.is_occupied(r.end_bay() - 1, r.floor_index + 1) else 7.0)))


func _column(r: Rect2) -> void:
	Paint.hgrad(self, r, Color("6e7680"), Color("3f454d"))


func _rooftop_details(seg: Rect2, r: RoomInstance) -> void:
	if seg.size.x < WorldGrid.BAY_W * 3:
		return
	var rng := Paint.rng_for(r.id, r.bay, int(seg.position.x))
	var top := seg.position.y
	# Mechanical unit.
	var ux := seg.position.x + rng.randf_range(0.15, 0.55) * seg.size.x
	var unit := Rect2(ux, top - 14, 26, 14)
	Paint.box(self, unit, Color("aab2ba"), 2, Color("7d858e"), 1)
	draw_circle(unit.position + Vector2(8, 7), 4.5, Color("5f666e"), true, -1.0, true)
	draw_line(unit.position + Vector2(4, 7), unit.position + Vector2(12, 7), Color("8e969f"), 1.0)
	draw_line(unit.position + Vector2(17, 4), unit.position + Vector2(23, 4), Color("7d858e"), 1.0)
	draw_line(unit.position + Vector2(17, 8), unit.position + Vector2(23, 8), Color("7d858e"), 1.0)
	if seg.size.x >= WorldGrid.BAY_W * 6 and rng.randf() < 0.6:
		var ax := seg.end.x - 14
		draw_line(Vector2(ax, top), Vector2(ax, top - 30), Color("5d646d"), 1.5)
		draw_line(Vector2(ax - 5, top - 22), Vector2(ax + 5, top - 22), Color("5d646d"), 1.0)
		draw_circle(Vector2(ax, top - 31), 1.8, Color("e5533d"), true, -1.0, true)
