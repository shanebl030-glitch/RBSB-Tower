## One-shot visual effects (dust bursts, demolition collapse). Purely cosmetic.
class_name Effects
extends Node2D


func dust(rect: Rect2, strength: float = 1.0) -> void:
	var p := CPUParticles2D.new()
	p.position = Vector2(rect.get_center().x, rect.end.y - 6)
	p.emitting = false
	p.one_shot = true
	p.amount = int(28 * strength)
	p.lifetime = 1.1
	p.explosiveness = 0.9
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2(rect.size.x * 0.5, 6)
	p.direction = Vector2(0, -1)
	p.spread = 70.0
	p.initial_velocity_min = 20.0
	p.initial_velocity_max = 70.0
	p.gravity = Vector2(0, 30)
	p.damping_min = 20.0
	p.damping_max = 40.0
	p.scale_amount_min = 3.0
	p.scale_amount_max = 7.0
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.6))
	curve.add_point(Vector2(1, 1.4))
	p.scale_amount_curve = curve
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.82, 0.78, 0.7, 0.55))
	ramp.set_color(1, Color(0.82, 0.78, 0.7, 0.0))
	p.color_ramp = ramp
	add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)


## Collapse animation for a demolished room: a copy of its visual sinks and fades out.
func collapse(type_id: String, room: RoomInstance, seed_value: int) -> void:
	var v := RoomVisual.new()
	add_child(v)
	v.setup(type_id, room.bay, room.floor_index, room.width, seed_value, room.height)
	var tw := v.create_tween().set_parallel(true)
	tw.tween_property(v, "modulate", Color(0.6, 0.55, 0.5, 0.0), 0.55).set_ease(Tween.EASE_IN)
	tw.tween_property(v, "position:y", v.position.y + 14.0, 0.55).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(v.queue_free)
	dust(v.world_rect(), 1.4)
