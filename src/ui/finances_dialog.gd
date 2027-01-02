## The tower's accounts: yesterday and the last seven days by room type, occupancy and
## population, today's traffic, a daily history and the lifetime ledger. Read-only: it shows
## what TowerSim's DayBook and TowerState's ledger hold (time stands still while it is open).
class_name FinancesDialog
extends ModalDialog

const HISTORY_DAYS := 7
const COLUMN_W := 214.0
const GAP := 18
## Room left for the title, credit and Close button when sizing the scrolling body.
const CHROME_H := 190.0

var _scroll: ScrollContainer
var _body: VBoxContainer

var _state: TowerState
var _sim: TowerSim
var _stats: TransportStats


## `p_stats`: today's lift waits (B3.1), if the game is observing them.
func _init(p_state: TowerState, p_sim: TowerSim, p_stats: TransportStats = null) -> void:
	super()
	name = "FinancesDialog"
	_state = p_state
	_sim = p_sim
	_stats = p_stats
	add_title("Finances · %s" % _state.clock.label())
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(_scroll)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 10)
	_scroll.add_child(_body)
	var top := HBoxContainer.new()
	top.name = "Accounts"
	top.add_theme_constant_override("separation", GAP)
	_body.add_child(top)
	var book := _sim.book if _sim != null else DayBook.new()
	var last := book.last_report()
	if last.is_empty():
		top.add_child(_note_column("Yesterday", "No day has closed yet. Rent, café takings and upkeep are booked at midnight."))
	else:
		top.add_child(_money_column("Yesterday (day %d)" % int(last["day"]), last["income"], last["expenses"],
				int(last["income_booked"]), int(last["expenses_booked"]), int(last["unpaid"]), "YesterdayColumn",
				int(last.get("lunch_income", 0))))
	var week := book.totals(7)
	if int(week["days"]) == 0:
		top.add_child(_note_column("Last 7 days", "Totals appear once a day has closed."))
	else:
		top.add_child(_money_column("Last %d day%s" % [int(week["days"]), "" if int(week["days"]) == 1 else "s"],
				week["income"], week["expenses"], int(week["income_booked"]), int(week["expenses_booked"]),
				int(week["unpaid"]), "WeekColumn", int(week.get("lunch_income", 0))))
	top.add_child(_tower_column())
	top.add_child(_ledger_column())
	if _stats != null:
		_body.add_child(HSeparator.new())
		var transport := HBoxContainer.new()
		transport.name = "Transport"
		transport.add_theme_constant_override("separation", GAP)
		_body.add_child(transport)
		transport.add_child(_transport_column())
		transport.add_child(_hourly_column())
	_body.add_child(HSeparator.new())
	_body.add_child(_history_table(book))
	add_credit()
	add_button("Close", close, "PrimaryButton")


## Fits the scrolling body to the window: as tall as its content when there is room, otherwise
## the space left after the title, credit and Close button (the body then scrolls).
func _ready() -> void:
	_fit()
	get_viewport().size_changed.connect(_fit)


func _fit() -> void:
	var want := _body.get_combined_minimum_size()
	var room := maxf(get_viewport_rect().size.y - CHROME_H, 120.0)
	_scroll.custom_minimum_size = Vector2(want.x, minf(want.y, room))


func _column(title: String, col_name: String = "") -> VBoxContainer:
	var col := VBoxContainer.new()
	if col_name != "":
		col.name = col_name
	col.custom_minimum_size = Vector2(COLUMN_W, 0)
	col.add_theme_constant_override("separation", 3)
	col.add_child(UiTheme.label(title, "HeadingLabel"))
	return col


func _grid(col: Control, columns: int = 2) -> GridContainer:
	var g := GridContainer.new()
	g.columns = columns
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 2)
	col.add_child(g)
	return g


func _row(g: GridContainer, key: String, value: String, variation: String = "DimLabel", color: Variant = null) -> void:
	g.add_child(UiTheme.label(key, variation))
	var v := UiTheme.label(value, "", HORIZONTAL_ALIGNMENT_RIGHT)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if color != null:
		v.add_theme_color_override("font_color", color)
	g.add_child(v)


func _note_column(title: String, text: String) -> VBoxContainer:
	var col := _column(title)
	var l := UiTheme.label(text, "DimLabel")
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(COLUMN_W, 0)
	col.add_child(l)
	return col


func _money_column(title: String, income: Dictionary, expenses: Dictionary, income_booked: int,
		expenses_booked: int, unpaid: int, col_name: String, lunch_income: int = 0) -> VBoxContainer:
	var col := _column(title, col_name)
	var g := _grid(col)
	var rules := _state.rules
	for id: String in rules.type_ids():
		if int(income.get(id, 0)) > 0:
			var t := rules.get_type(id)
			if t.lunch_capacity > 0 and lunch_income > 0:
				# L1 (decision 8174395992, option A): office workers' lunches apart from visitors.
				# Lunch guests are booked with the café's takings, so the visitors' share is the rest.
				var lunch := mini(lunch_income, int(income[id]))
				_row(g, "%s visitor takings" % t.display_name, Money.format(int(income[id]) - lunch))
				_row(g, "%s lunch takings" % t.display_name, Money.format(lunch))
				continue
			var what := "takings" if t.capacity > 0 and t.occupants == 0 else "rent"
			_row(g, "%s %s" % [t.display_name, what], Money.format(int(income[id])))
	_row(g, "Income", Money.format(income_booked), "", UiTheme.POSITIVE)
	for id: String in rules.type_ids():
		if int(expenses.get(id, 0)) > 0:
			_row(g, "%s upkeep" % rules.get_type(id).display_name, Money.format(-int(expenses[id])))
	_row(g, "Costs paid", Money.format(-expenses_booked), "", UiTheme.NEGATIVE if expenses_booked > 0 else null)
	if unpaid > 0:
		_row(g, "Unpaid (no money)", Money.format(-unpaid), "", UiTheme.NEGATIVE)
	var net := income_booked - expenses_booked
	_row(g, "Net", Money.format_signed(net), "HeadingLabel", UiTheme.POSITIVE if net >= 0 else UiTheme.NEGATIVE)
	return col


func _tower_column() -> VBoxContainer:
	var col := _column("Tower", "TowerColumn")
	var g := _grid(col)
	if _sim == null:
		_row(g, "Population", "0")
		return col
	var staff := 0
	var residents := 0
	for p: Person in _sim.people.values():
		if p.kind == Person.Kind.WORKER:
			staff += 1
		elif p.kind == Person.Kind.RESIDENT:
			residents += 1
	_row(g, "Office staff", str(staff))
	_row(g, "Residents", str(residents))
	var rules := _state.rules
	var units: Dictionary[String, int] = {}
	var let: Dictionary[String, int] = {}
	var coming := 0
	for r: RoomInstance in _state.rooms():
		var t := rules.get_type(r.type_id)
		if t.occupants <= 0:
			continue
		units[t.id] = units.get(t.id, 0) + 1
		if _sim.is_let(r.id):
			let[t.id] = let.get(t.id, 0) + 1
		elif _sim.move_in_time(r.id) >= 0:
			coming += 1
	for id: String in rules.type_ids():
		if units.has(id):
			_row(g, "%s let" % rules.get_type(id).display_name, "%d of %d" % [let.get(id, 0), units[id]])
	if coming > 0:
		_row(g, "Tenants on the way", str(coming))
	var vacant_cut_off := 0
	for id: String in units:
		vacant_cut_off += units[id] - let.get(id, 0)
	vacant_cut_off -= coming
	if vacant_cut_off > 0:
		_row(g, "Vacant, no way in", str(vacant_cut_off), "DimLabel", UiTheme.NEGATIVE)
	col.add_child(UiTheme.label("Today so far", "CaptionLabel"))
	var g2 := _grid(col)
	var visitors := 0
	for v: int in _sim.book.visits.values():
		visitors += v
	_row(g2, "Café visitors", str(visitors))
	var lunch_guests := 0
	for v: int in _sim.book.lunch_visits.values():
		lunch_guests += v
	_row(g2, "Lunch guests", str(lunch_guests))
	_row(g2, "Trips", str(_sim.book.trips))
	var book := _sim.book
	# Waits are counted when people board; rides when they get off; trips when they arrive.
	_row(g2, "Average lift wait", _timed(book.average_wait(), book.waits))
	_row(g2, "Longest lift wait", _timed(book.max_wait, book.waits))
	_row(g2, "Average lift ride", _timed(book.average_ride(), book.rides))
	_row(g2, "Average trip", _timed(book.average_trip(), book.timed_trips))
	if book.wait_basis == DayBook.WAIT_PARTIAL:
		var note := UiTheme.label("Counted since this save was upgraded today.", "DimLabel")
		note.name = "PartialDayNote"
		col.add_child(note)
	return col


## B3.1: today's lift waits: how long half and 19 in 20 waited, the longest, the share who
## waited over 2 minutes, the hour with the longest waits, and each shaft's longest queue.
func _transport_column() -> VBoxContainer:
	var col := _column("Lift waits today", "TransportColumn")
	var s := _stats.summary()
	var g := _grid(col)
	var n := int(s["n"])
	if n == 0:
		col.add_child(UiTheme.label("Nobody has boarded a lift yet today.", "DimLabel"))
	else:
		_row(g, "People who boarded", str(n))
		_row(g, "Half waited under", _duration(int(s["p50"])))
		_row(g, "19 in 20 waited under", _duration(int(s["p95"])))
		_row(g, "Longest wait", _duration(int(s["max"])))
		var share := roundi(100.0 * float(s["long_share"]))
		_row(g, "Waited over 2 min", "%d%%" % share, "DimLabel", UiTheme.NEGATIVE if share >= 25 else null)
		var h := int(s["busiest_hour"])
		if h >= 0:
			_row(g, "Worst hour to board", "%02d:00–%02d:00" % [h, h + 1])
	if _sim != null:
		_row(g, "Trips given up", str(_sim.book.abandoned), "DimLabel", UiTheme.NEGATIVE if _sim.book.abandoned > 0 else null)
		_row(g, "Re-routed on the way", str(_sim.book.replans))
	var peaks: Dictionary = s["peaks"]
	var ids := peaks.keys()
	ids.sort()
	for lid: int in ids:
		var r := _state.get_room(lid)
		var peak: Vector2i = peaks[lid]
		if r != null and peak.x > 0:
			_row(g, "Queue, lift at bays %d–%d" % [r.bay, r.end_bay() - 1], "%d at %s" % [peak.x, RoomStatus.when_label(_sim, peak.y)])
	if bool(s["partial"]):
		var note := UiTheme.label("Counted since %s (when this game was opened)." % RoomStatus.when_label(_sim, int(s["counted_from"])), "DimLabel")
		note.name = "TransportPartialNote"
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(note)
	var y := _stats.yesterday()
	if int(y.get("n", 0)) > 0:
		var ny := UiTheme.label("Yesterday: 19 in 20 waited under %s." % _duration(int(y["p95"])), "DimLabel")
		ny.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(ny)
	return col


## B3.1: today's lift waits by the hour people boarded: how many, and the time 19 in 20 waited
## under.
func _hourly_column() -> VBoxContainer:
	var col := _column("By hour of boarding", "HourlyColumn")
	var hours: Dictionary = _stats.summary()["by_hour"]
	if hours.is_empty():
		col.add_child(UiTheme.label("Nothing yet today.", "DimLabel"))
		return col
	var g := _grid(col, 3)
	g.name = "HourlyTable"
	for head: String in ["Hour", "Boarded", "19 in 20 under"]:
		g.add_child(UiTheme.label(head, "DimLabel"))
	var keys := hours.keys()
	keys.sort()
	for h: int in keys:
		var hs: Dictionary = hours[h]
		g.add_child(UiTheme.label("%02d:00" % h))
		g.add_child(UiTheme.label(str(int(hs["n"])), "", HORIZONTAL_ALIGNMENT_RIGHT))
		g.add_child(UiTheme.label(_duration(int(hs["p95"])), "", HORIZONTAL_ALIGNMENT_RIGHT))
	return col


## The last seven closed days across, newest on the right: income, costs, net and balance.
func _history_table(book: DayBook) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.name = "HistoryColumn"
	col.add_theme_constant_override("separation", 3)
	col.add_child(UiTheme.label("Daily history", "HeadingLabel"))
	if book.history.is_empty():
		col.add_child(UiTheme.label("Each closed day is listed here (the last four weeks are kept).", "DimLabel"))
		return col
	var days: Array[Dictionary] = []
	for i in range(maxi(book.history.size() - HISTORY_DAYS, 0), book.history.size()):
		days.append(book.history[i])
	var g := _grid(col, days.size() + 1)
	g.name = "HistoryTable"
	g.add_child(UiTheme.label("Day", "CaptionLabel"))
	for r: Dictionary in days:
		g.add_child(_cell(str(int(r["day"])), "CaptionLabel"))
	var rows: Array[Array] = [["Income", "income_booked"], ["Costs", "expenses_booked"], ["Net", ""], ["Balance", "balance"]]
	for row: Array in rows:
		g.add_child(UiTheme.label(row[0], "DimLabel"))
		for r: Dictionary in days:
			var income := int(r["income_booked"])
			var costs := int(r["expenses_booked"])
			match row[0]:
				"Income":
					g.add_child(_cell(Money.format(income)))
				"Costs":
					g.add_child(_cell(Money.format(-costs)))
				"Net":
					var c := _cell(Money.format_signed(income - costs))
					c.add_theme_color_override("font_color", UiTheme.POSITIVE if income >= costs else UiTheme.NEGATIVE)
					g.add_child(c)
				_:
					g.add_child(_cell(Money.format(int(r["balance"]))))
	return col


func _cell(text: String, variation: String = "") -> Label:
	var l := UiTheme.label(text, variation, HORIZONTAL_ALIGNMENT_RIGHT)
	l.custom_minimum_size = Vector2(98, 0)
	return l


func _ledger_column() -> VBoxContainer:
	var col := _column("Since the start", "LedgerColumn")
	var g := _grid(col)
	_row(g, "Starting capital", Money.format(_state.rules.starting_balance))
	_row(g, "Construction", Money.format(-_state.total_spent))
	_row(g, "Demolition refunds", Money.format_signed(_state.total_refunded))
	_row(g, "Operating income", Money.format_signed(_state.total_income))
	_row(g, "Operating costs", Money.format(-_state.total_expenses))
	_row(g, "Balance", Money.format(_state.balance), "HeadingLabel")
	return col


## "45 s", "3 min 20 s"
## A measured time, or "none yet" when nothing has been counted.
static func _timed(seconds: int, count: int) -> String:
	return _duration(seconds) if count > 0 else "none yet"


static func _duration(seconds: int) -> String:
	if seconds < 60:
		return "%d s" % seconds
	return "%d min %d s" % [seconds / 60, seconds % 60]
