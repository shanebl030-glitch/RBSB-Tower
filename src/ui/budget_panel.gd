## Construction budget overview. v0.1.0 tracks construction spending and refunds only;
## tenant income and operating costs are planned for v0.2.0 and are labelled as such.
class_name BudgetPanel
extends PanelContainer

var _grid: GridContainer
var _rows: Dictionary[String, Label] = {}


func _ready() -> void:
	name = "BudgetPanel"
	custom_minimum_size = Vector2(300, 0)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	add_child(col)
	col.add_child(UiTheme.label("Construction budget", "HeadingLabel"))
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 18)
	_grid.add_theme_constant_override("v_separation", 4)
	col.add_child(_grid)
	for key: String in ["Starting capital", "Construction spent", "Demolition refunds", "Balance"]:
		_row(key)
	col.add_child(HSeparator.new())
	col.add_child(UiTheme.label("Rooms built", "CaptionLabel"))
	var counts := GridContainer.new()
	counts.name = "Counts"
	counts.columns = 2
	counts.add_theme_constant_override("h_separation", 18)
	col.add_child(counts)
	col.add_child(HSeparator.new())
	var note := UiTheme.label("Income, tenants and running costs are not simulated in v0.1.0. They are planned for v0.2.0.", "DimLabel")
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2(276, 0)
	col.add_child(note)


func _row(key: String) -> void:
	_grid.add_child(UiTheme.label(key, "DimLabel"))
	var v := UiTheme.label("", "", HORIZONTAL_ALIGNMENT_RIGHT)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_child(v)
	_rows[key] = v


func refresh(state: TowerState) -> void:
	_rows["Starting capital"].text = Money.format(state.rules.starting_balance)
	_rows["Construction spent"].text = Money.format(-state.total_spent)
	_rows["Demolition refunds"].text = Money.format_signed(state.total_refunded)
	_rows["Balance"].text = Money.format(state.balance)
	var counts: GridContainer = find_child("Counts", true, false)
	for c: Node in counts.get_children():
		counts.remove_child(c)
		c.queue_free()
	var by_type := state.count_by_type()
	for id: String in state.rules.type_ids():
		counts.add_child(UiTheme.label(state.rules.get_type(id).display_name, "DimLabel"))
		counts.add_child(UiTheme.label(str(by_type.get(id, 0)), "", HORIZONTAL_ALIGNMENT_RIGHT))
