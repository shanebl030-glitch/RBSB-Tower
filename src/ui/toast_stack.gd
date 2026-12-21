## Short-lived status messages (confirmations, rejections, save results).
class_name ToastStack
extends VBoxContainer

enum Kind { INFO, SUCCESS, ERROR, WARNING }

const LIFETIME := 4.5
const MAX_TOASTS := 4


var _area: Control = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_END
	add_theme_constant_override("separation", 6)


## Places the stack at the bottom of `area` (a plain, non-container Control), growing upward,
## and keeps it within the area's height by dropping the oldest toasts.
func attach_to(area: Control) -> void:
	_area = area
	area.resized.connect(_fit)
	minimum_size_changed.connect(_fit)
	_fit.call_deferred()


func _fit() -> void:
	if _area == null:
		return
	var live: Array[Node] = []
	for c: Node in get_children():
		if not c.is_queued_for_deletion():
			live.append(c)
	# Drop the oldest toasts while the stack is taller than its area (the newest always stays).
	while live.size() > 1 and _height_of(live) > _area.size.y:
		var old: Node = live.pop_front()
		remove_child(old)
		old.queue_free()
	var h := minf(_height_of(live), _area.size.y)
	size = Vector2(_area.size.x, h)
	position = Vector2(0, _area.size.y - h)


func _height_of(items: Array[Node]) -> float:
	var h := 0.0
	for c: Node in items:
		h += (c as Control).get_combined_minimum_size().y
	return h + maxf(items.size() - 1, 0) * get_theme_constant("separation")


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
	_fit()
	panel.modulate = Color(1, 1, 1, 0)
	var tw := panel.create_tween()
	tw.tween_property(panel, "modulate", Color.WHITE, 0.15)
	tw.tween_interval(LIFETIME)
	tw.tween_property(panel, "modulate", Color(1, 1, 1, 0), 0.4)
	tw.tween_callback(panel.queue_free)


## Removes every message (used when staging QA screenshots).
func clear() -> void:
	for c: Node in get_children():
		remove_child(c)
		c.queue_free()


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
