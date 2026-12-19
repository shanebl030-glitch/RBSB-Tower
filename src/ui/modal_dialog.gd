## Base class for modal dialogs: dims and blocks the world, centres a panel, traps focus.
class_name ModalDialog
extends Control

signal closed

const CREDIT := "Created By Shane BlackbuRn"

var content: VBoxContainer
var panel: PanelContainer
## When true, Esc closes the dialog.
var escape_closes: bool = true
var dim_alpha: float = 0.55


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0.02, 0.03, 0.05, dim_alpha)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	panel = PanelContainer.new()
	panel.theme_type_variation = "DialogPanel"
	center.add_child(panel)
	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	panel.add_child(content)


func set_dim(alpha: float) -> void:
	dim_alpha = alpha
	(get_node("Dim") as ColorRect).color = Color(0.02, 0.03, 0.05, alpha)


func add_title(text: String) -> Label:
	var l := UiTheme.label(text, "TitleLabel")
	content.add_child(l)
	return l


func add_text(text: String, variation: String = "", width: float = 440.0) -> Label:
	var l := UiTheme.label(text, variation)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(width, 0)
	content.add_child(l)
	return l


func add_button(text: String, callback: Callable, variation: String = "") -> Button:
	var b := UiTheme.button(text, variation)
	b.name = text.replace(" ", "") + "Button"
	b.pressed.connect(callback)
	content.add_child(b)
	return b


func add_credit() -> void:
	content.add_child(HSeparator.new())
	var l := UiTheme.label(CREDIT, "DimLabel", HORIZONTAL_ALIGNMENT_CENTER)
	l.name = "Credit"
	content.add_child(l)


func open_in(host: Control) -> void:
	host.add_child(self)
	focus_first.call_deferred()


## Deferred from open_in(): the dialog may already have been closed in the same frame.
func focus_first() -> void:
	if not is_inside_tree():
		return
	var b := _first_focusable(content)
	if b != null:
		b.grab_focus()


func _first_focusable(node: Node) -> Control:
	for c: Node in node.get_children():
		if c is BaseButton and (c as Control).visible and not (c is BaseButton and (c as BaseButton).disabled):
			return c as Control
		var inner := _first_focusable(c)
		if inner != null:
			return inner
	return null


func close() -> void:
	if is_queued_for_deletion():
		return
	closed.emit()
	queue_free()


func _gui_input(_event: InputEvent) -> void:
	accept_event() # Never let clicks fall through to the world.


func _unhandled_key_input(event: InputEvent) -> void:
	if escape_closes and event.is_action_pressed("ui_cancel") and is_top():
		get_viewport().set_input_as_handled()
		close()


func is_top() -> bool:
	var p := get_parent()
	return p != null and p.get_child(p.get_child_count() - 1) == self
