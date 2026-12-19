## Short-lived status messages (confirmations, rejections, save results).
class_name ToastStack
extends VBoxContainer

enum Kind { INFO, SUCCESS, ERROR, WARNING }

const LIFETIME := 4.5
const MAX_TOASTS := 4


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_END
	add_theme_constant_override("separation", 6)


func push(message: String, kind: Kind = Kind.INFO) -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.06, 0.08, 0.92)
	sb.set_corner_radius_all(8)
	sb.border_width_left = 4
	sb.border_color = _color(kind)
	sb.set_content_margin_all(9)
	sb.content_margin_left = 14
	panel.add_theme_stylebox_override("panel", sb)
	var l := Label.new()
	l.text = message
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(300, 0)
	l.add_theme_color_override("font_color", UiTheme.TEXT)
	panel.add_child(l)
	add_child(panel)
	while get_child_count() > MAX_TOASTS:
		var old := get_child(0)
		remove_child(old)
		old.queue_free()
	panel.modulate = Color(1, 1, 1, 0)
	var tw := panel.create_tween()
	tw.tween_property(panel, "modulate", Color.WHITE, 0.15)
	tw.tween_interval(LIFETIME)
	tw.tween_property(panel, "modulate", Color(1, 1, 1, 0), 0.4)
	tw.tween_callback(panel.queue_free)


func latest_text() -> String:
	if get_child_count() == 0:
		return ""
	var last := get_child(get_child_count() - 1)
	return (last.get_child(0) as Label).text


static func _color(kind: Kind) -> Color:
	match kind:
		Kind.SUCCESS:
			return UiTheme.POSITIVE
		Kind.ERROR:
			return UiTheme.NEGATIVE
		Kind.WARNING:
			return UiTheme.ACCENT
	return UiTheme.INFO
