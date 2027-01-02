## Builds the game's interface theme in code: calm dark glass panels, warm amber accent.
## Uses the engine's bundled default font (no third-party font assets).
class_name UiTheme
extends RefCounted

const BG := Color(0.055, 0.075, 0.1, 0.9)
const BG_SOLID := Color("101820")
const PANEL_BORDER := Color(1, 1, 1, 0.09)
const TEXT := Color("e9eef2")
const TEXT_DIM := Color("9fb0bf")
const ACCENT := Color("f2b544")
const POSITIVE := Color("5fd3a3")
const NEGATIVE := Color("ff7a6b")
const INFO := Color("79b8ff")

const FONT_SMALL := 13
const FONT_BODY := 15
const FONT_LARGE := 19
const FONT_TITLE := 26


static func build() -> Theme:
	var t := Theme.new()
	t.default_font_size = FONT_BODY

	var panel := _flat(BG, 12, PANEL_BORDER, 1)
	panel.set_content_margin_all(12)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", panel)

	var solid := _flat(BG_SOLID, 14, Color(1, 1, 1, 0.12), 1)
	solid.set_content_margin_all(24)
	solid.shadow_color = Color(0, 0, 0, 0.45)
	solid.shadow_size = 18
	t.set_type_variation("DialogPanel", "PanelContainer")
	t.set_stylebox("panel", "DialogPanel", solid)

	# Opaque like the other docked areas (U1): the tower is never drawn half-hidden behind it.
	var bar := _flat(BG_SOLID, 0, PANEL_BORDER, 0)
	bar.border_width_bottom = 1
	bar.set_content_margin_all(8)
	bar.content_margin_left = 14
	bar.content_margin_right = 14
	t.set_type_variation("TopBar", "PanelContainer")
	t.set_stylebox("panel", "TopBar", bar)

	# Docked HUD areas (U1): opaque, so the tower is never seen half-hidden behind them.
	var column := _flat(BG_SOLID, 0, PANEL_BORDER, 0)
	column.border_width_left = 1
	column.set_content_margin_all(10)
	t.set_type_variation("DockColumn", "PanelContainer")
	t.set_stylebox("panel", "DockColumn", column)
	var strip := _flat(BG_SOLID, 0, PANEL_BORDER, 0)
	strip.border_width_top = 1
	strip.set_content_margin_all(6)
	strip.content_margin_left = 10
	strip.content_margin_right = 10
	t.set_type_variation("DockStrip", "PanelContainer")
	t.set_stylebox("panel", "DockStrip", strip)
	# Groups inside a dock: no frame of their own.
	t.set_type_variation("Flat", "PanelContainer")
	t.set_stylebox("panel", "Flat", StyleBoxEmpty.new())

	var tip := _flat(Color(0.04, 0.06, 0.08, 0.94), 8, Color(1, 1, 1, 0.14), 1)
	tip.set_content_margin_all(8)
	t.set_type_variation("Tooltip", "PanelContainer")
	t.set_stylebox("panel", "Tooltip", tip)

	# Buttons.
	var normal := _flat(Color(1, 1, 1, 0.06), 8, Color(1, 1, 1, 0.1), 1)
	var hover := _flat(Color(1, 1, 1, 0.13), 8, Color(1, 1, 1, 0.2), 1)
	var pressed := _flat(Color(ACCENT, 0.28), 8, ACCENT, 1)
	var disabled := _flat(Color(1, 1, 1, 0.02), 8, Color(1, 1, 1, 0.05), 1)
	var focus := _flat(Color(0, 0, 0, 0), 8, Color(INFO, 0.95), 2)
	for sb: StyleBoxFlat in [normal, hover, pressed, disabled]:
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 7
		sb.content_margin_bottom = 7
	t.set_stylebox("normal", "Button", normal)
	# B3.3: compact toggles (the lift inspector's floor chips), so a tall shaft's floors fit.
	t.set_type_variation("FloorChip", "Button")
	for state_name: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		# A disabled chip is always a floor the lift stops at and cannot pass (an end, the ground
		# floor, or the last way to a room): drawn as a dimmed "stops here", never as "passed".
		var src: StyleBoxFlat = {"normal": normal, "hover": hover, "pressed": pressed, "hover_pressed": pressed,
			"disabled": _flat(Color(ACCENT, 0.12), 8, Color(ACCENT, 0.45), 1)}[state_name]
		var chip := src.duplicate() as StyleBoxFlat
		chip.content_margin_left = 2
		chip.content_margin_right = 2
		chip.content_margin_top = 3
		chip.content_margin_bottom = 3
		t.set_stylebox(state_name, "FloorChip", chip)
	t.set_color("font_disabled_color", "FloorChip", Color(TEXT, 0.7))
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("hover_pressed", "Button", pressed)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_stylebox("focus", "Button", focus)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_hover_pressed_color", "Button", Color.WHITE)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(TEXT_DIM, 0.45))

	var primary_n := _flat(Color(ACCENT, 0.85), 8, ACCENT.lightened(0.2), 1)
	var primary_h := _flat(ACCENT.lightened(0.1), 8, ACCENT.lightened(0.3), 1)
	for sb: StyleBoxFlat in [primary_n, primary_h]:
		sb.content_margin_left = 18
		sb.content_margin_right = 18
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
	t.set_type_variation("PrimaryButton", "Button")
	t.set_stylebox("normal", "PrimaryButton", primary_n)
	t.set_stylebox("hover", "PrimaryButton", primary_h)
	t.set_stylebox("pressed", "PrimaryButton", primary_h)
	t.set_color("font_color", "PrimaryButton", Color("1b1405"))
	t.set_color("font_hover_color", "PrimaryButton", Color("1b1405"))
	t.set_color("font_pressed_color", "PrimaryButton", Color("1b1405"))
	t.set_color("font_focus_color", "PrimaryButton", Color("1b1405"))

	var danger_n := _flat(Color(NEGATIVE, 0.22), 8, Color(NEGATIVE, 0.7), 1)
	var danger_h := _flat(Color(NEGATIVE, 0.38), 8, NEGATIVE, 1)
	for sb: StyleBoxFlat in [danger_n, danger_h]:
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 7
		sb.content_margin_bottom = 7
	t.set_type_variation("DangerButton", "Button")
	t.set_stylebox("normal", "DangerButton", danger_n)
	t.set_stylebox("hover", "DangerButton", danger_h)
	t.set_stylebox("pressed", "DangerButton", danger_h)

	# Labels.
	t.set_color("font_color", "Label", TEXT)
	t.set_type_variation("DimLabel", "Label")
	t.set_color("font_color", "DimLabel", TEXT_DIM)
	t.set_font_size("font_size", "DimLabel", FONT_SMALL)
	t.set_type_variation("CaptionLabel", "Label")
	t.set_color("font_color", "CaptionLabel", TEXT_DIM)
	t.set_font_size("font_size", "CaptionLabel", FONT_SMALL)
	t.set_type_variation("ValueLabel", "Label")
	t.set_font_size("font_size", "ValueLabel", FONT_LARGE)
	t.set_type_variation("TitleLabel", "Label")
	t.set_font_size("font_size", "TitleLabel", FONT_TITLE)
	t.set_type_variation("HeadingLabel", "Label")
	t.set_font_size("font_size", "HeadingLabel", FONT_LARGE)
	t.set_color("font_color", "HeadingLabel", Color.WHITE)

	# Check boxes and separators.
	t.set_color("font_color", "CheckButton", TEXT)
	t.set_color("font_hover_color", "CheckButton", Color.WHITE)
	t.set_color("font_focus_color", "CheckButton", Color.WHITE)
	t.set_color("font_pressed_color", "CheckButton", TEXT)
	t.set_stylebox("focus", "CheckButton", focus)
	var sep := StyleBoxLine.new()
	sep.color = Color(1, 1, 1, 0.1)
	sep.thickness = 1
	t.set_stylebox("separator", "HSeparator", sep)
	var vsep := StyleBoxLine.new()
	vsep.color = Color(1, 1, 1, 0.1)
	vsep.thickness = 1
	vsep.vertical = true
	t.set_stylebox("separator", "VSeparator", vsep)
	t.set_constant("separation", "VSeparator", 18)
	return t


static func _flat(bg: Color, radius: int, border: Color, border_w: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 6
	sb.anti_aliasing = true
	if border_w > 0:
		sb.border_color = border
		sb.set_border_width_all(border_w)
	return sb


static func label(text: String, variation: String = "", align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	if not variation.is_empty():
		l.theme_type_variation = variation
	return l


static func button(text: String, variation: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	if not variation.is_empty():
		b.theme_type_variation = variation
	return b
