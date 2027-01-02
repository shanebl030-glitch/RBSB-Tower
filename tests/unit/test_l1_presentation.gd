## L1b (docs/OFFICE-LUNCH-PROPOSAL.md §3.7, §4; decisions 8174395992): what the player sees of
## lunch breaks. The person inspector and Find say what each worker is doing and where; an office's
## inspector counts only staff really at their desks and how many are at lunch; a café's says how
## many lunch guests it has of its capacity; Finances shows visitor and lunch takings on separate
## lines; Help explains it; the capacity is read from game_rules.json. Written before the code.
## Created By Shane BlackbuRn
extends TestCase

var rules: GameRules
var state: TowerState


## The L1 test tower (test_l1_lunch.gd): six offices and two cafés on floors 1-4, flats and a café
## on 5, two lifts; everyone staged in.
func _tower() -> TowerSim:
	rules = GameRules.load_default()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	state = TowerState.new(rules)
	var next := [1]
	for sx: int in [16, 40]:
		_put(next, "lift", sx, 0, 6)
	for x in range(0, 60, 6):
		_put(next, "lobby", x, 0)
	for f in range(1, 5):
		for x in range(0, 48, 8):
			_put(next, "office", x, f)
		_put(next, "cafe", 48, f)
		_put(next, "cafe", 54, f)
	for x in range(0, 48, 12):
		_put(next, "apartment", x, 5)
	_put(next, "cafe", 48, 5)
	state.restore_counters(rules.starting_balance, 0, 0, next[0])
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	return sim


func _put(next: Array, t: String, x: int, f: int, h: int = 1) -> void:
	var r := RoomInstance.new(next[0], t, x, f, rules.get_type(t).width_bays, h)
	check(state.restore_room(r).is_ok(), "place %s at %d/%d" % [t, x, f])
	next[0] += 1


## Runs to `hh:mm` on day `day_n` (towers start on day 1 at 07:00).
func _to(sim: TowerSim, day_n: int, hh: int, mm: int = 0) -> void:
	var target := (day_n - 1) * SimClock.SECONDS_PER_DAY + hh * 3600 + mm * 60
	while state.clock.seconds < target:
		sim.tick()


func _until(sim: TowerSim, limit_s: int, cond: Callable) -> bool:
	var t0 := sim.now()
	while sim.now() < t0 + limit_s:
		sim.tick()
		if cond.call():
			return true
	return false


## The first worker whose lunch is in `phase` (and, travelling or not, as `moving` says), or null.
func _in_phase(sim: TowerSim, phase: Lunch.Phase, moving: bool) -> Person:
	var ids: Array[int] = []
	ids.assign(sim.lunches.keys())
	ids.sort()
	for pid: int in ids:
		var l: Lunch = sim.lunches[pid]
		var p: Person = sim.people[pid]
		if l.phase == phase and (p.state != Person.State.IN_ROOM) == moving:
			return p
	return null


func _hhmm(t: int) -> String:
	return "%02d:%02d" % [(t % SimClock.SECONDS_PER_DAY) / 3600, (t % 3600) / 60]


# --- the person inspector and Find ---------------------------------------------------------------

func test_the_person_inspector_and_find_say_where_a_worker_is_at_lunch() -> void:
	var sim := _tower()
	_to(sim, 1, 11, 30)
	var going: Person = null
	check(_until(sim, 3 * 3600, func() -> bool:
		going = _in_phase(sim, Lunch.Phase.GOING, true)
		return going != null), "a worker on the way to lunch")
	if going == null:
		return
	var cafe := state.get_room(sim.lunches[going.id].cafe_id)
	var where := PersonStatus.place_of_room(state, cafe)
	var text := PersonStatus.describe(sim, state, going)
	check(text.contains("Works in: %s" % PersonStatus.place(state, going)), "still works in their office: %s" % text)
	check(text.contains("Going to lunch: %s" % where), "says where they are going: %s" % text)
	var eating: Person = null
	check(_until(sim, 3 * 3600, func() -> bool:
		eating = _in_phase(sim, Lunch.Phase.EATING, false)
		return eating != null), "a worker eating lunch")
	if eating == null:
		return
	var l: Lunch = sim.lunches[eating.id]
	text = PersonStatus.describe(sim, state, eating)
	var at := PersonStatus.place_of_room(state, state.get_room(l.cafe_id))
	check(text.contains("At lunch: %s · until about %s" % [at, _hhmm(l.until)]), "says where and until when: %s" % text)
	check_eq(PersonStatus.activity(eating, sim), "At lunch", "the activity is lunch, not work")
	check(PersonStatus.result_line(sim, state, eating).ends_with("· At lunch"), "Find shows it too: %s" % PersonStatus.result_line(sim, state, eating))
	var back: Person = null
	check(_until(sim, 3 * 3600, func() -> bool:
		back = _in_phase(sim, Lunch.Phase.RETURNING, true)
		return back != null), "a worker on the way back")
	if back != null:
		check(PersonStatus.describe(sim, state, back).contains("Back from lunch: returning to the desk"), "says they are on their way back")


func test_a_desk_lunch_says_why() -> void:
	var sim := _tower()
	rules.get_type("cafe").lunch_capacity = 1 # most find every café full
	_to(sim, 1, 11, 30)
	var desk: Person = null
	check(_until(sim, 3 * 3600, func() -> bool:
		desk = _in_phase(sim, Lunch.Phase.AT_DESK, false)
		return desk != null), "a worker lunching at the desk")
	if desk == null:
		return
	var l: Lunch = sim.lunches[desk.id]
	var text := PersonStatus.describe(sim, state, desk)
	check(text.contains("Lunch at the desk until about %s: every café is full." % _hhmm(l.until)), "says until when and why: %s" % text)
	check_eq(PersonStatus.activity(desk, sim), "Lunch at the desk", "the activity")
	check_eq(PersonStatus.lunch_why(Lunch.Why.NO_CAFE), "no café can be reached.", "no café")
	check_eq(PersonStatus.lunch_why(Lunch.Why.CAFE_LOST), "the café could no longer be reached.", "café lost")


# --- room inspectors -------------------------------------------------------------------------------

func test_the_office_counts_only_staff_at_their_desks_and_those_at_lunch() -> void:
	var sim := _tower()
	_to(sim, 1, 11, 30)
	var office: RoomInstance = null
	check(_until(sim, 3 * 3600, func() -> bool:
		for l: Lunch in sim.lunches.values():
			if l.phase == Lunch.Phase.EATING:
				office = state.get_room(sim.people[l.person_id].room_id)
				return true
		return false), "an office with someone eating lunch")
	if office == null:
		return
	var at_desk := 0
	var out := 0
	for p: Person in sim.people.values():
		if p.room_id == office.id and p.kind == Person.Kind.WORKER:
			if p.state == Person.State.IN_ROOM and sim.place_of(p) == office.id:
				at_desk += 1
			if sim.lunches.has(p.id) and sim.lunches[p.id].at_cafe_side() or (sim.lunches.has(p.id) and sim.lunches[p.id].phase == Lunch.Phase.RETURNING):
				out += 1
	var text := RoomStatus.describe(sim, office)
	check(text.contains("Staff at work: %d of 6 · %d at lunch" % [at_desk, out]), "counts desks and lunch apart: %s" % text)
	check(at_desk < 6, "someone is away at lunch")
	_lines_fit(sim, office)


func test_the_cafe_shows_lunch_guests_against_its_capacity() -> void:
	var sim := _tower()
	_to(sim, 1, 12, 30)
	var cafe: RoomInstance = null
	var best := 0
	for c: int in sim.lunch_counts():
		if sim.lunch_counts()[c] > best:
			best = sim.lunch_counts()[c]
			cafe = state.get_room(c)
	check(cafe != null, "a café with lunch guests at 12:30")
	if cafe == null:
		return
	var eating := 0
	for l: Lunch in sim.lunches.values():
		if l.cafe_id == cafe.id and l.phase == Lunch.Phase.EATING:
			eating += 1
	var served: int = sim.book.lunch_visits.get(cafe.id, 0)
	var text := RoomStatus.describe(sim, cafe)
	check(text.contains("Lunch: %d of %d · Today: %d" % [eating, rules.get_type("cafe").lunch_capacity, served]), "lunch guests line: %s" % text)
	var visitors_today: int = sim.book.visits.get(cafe.id, 0)
	check(text.contains("· Today: %d\n" % visitors_today), "visitors line: %s" % text)
	_lines_fit(sim, cafe)


## Every live line is one of the texts the inspector reserves room for (its height never jumps).
func _lines_fit(sim: TowerSim, room: RoomInstance) -> void:
	var choices := RoomStatus.live_line_choices(rules.get_type(room.type_id))
	var lines := RoomStatus.describe(sim, room).split("\n")
	check(lines.size() <= choices.size(), "within the reserved slots (%d of %d)" % [lines.size(), choices.size()])
	var widest := RoomStatus.longest_lines(rules.get_type(room.type_id))
	for i in mini(lines.size(), choices.size()):
		check(lines[i].length() <= widest[i].length(), "line %d fits its reserved width: %s" % [i, lines[i]])


# --- Finances --------------------------------------------------------------------------------------

func _labels(n: Node, out: Array[String]) -> void:
	if n is Label:
		out.append((n as Label).text)
	for c: Node in n.get_children():
		_labels(c, out)


func test_finances_show_visitor_and_lunch_takings_on_separate_lines() -> void:
	var sim := _tower()
	_to(sim, 2, 12, 1) # day 1 closed
	var r := sim.book.last_report()
	check(int(r.get("lunch_income", 0)) > 0, "day 1 had lunch takings")
	var dialog := FinancesDialog.new(state, sim)
	var texts: Array[String] = []
	_labels(dialog.find_child("YesterdayColumn", true, false), texts)
	var price: int = rules.get_type("cafe").revenue_per_guest
	var visitor_takings := int(r["income"]["cafe"]) - int(r["lunch_income"])
	var i := texts.find("Café visitor takings")
	check(i >= 0 and texts[i + 1] == Money.format(visitor_takings), "visitor takings on their own line: %s" % [texts])
	var j := texts.find("Café lunch takings")
	check(j >= 0 and texts[j + 1] == Money.format(int(r["lunch_income"])), "lunch takings on their own line")
	check_eq(int(r["lunch_income"]), int(r["lunch_guests"]) * price, "lunch takings are guests × price")
	var tower: Array[String] = []
	_labels(dialog.find_child("TowerColumn", true, false), tower)
	var k := tower.find("Lunch guests")
	var today := 0
	for c: int in sim.book.lunch_visits:
		today += sim.book.lunch_visits[c]
	check(k >= 0 and tower[k + 1] == str(today), "today's lunch guests: %s" % [tower])
	dialog.free()


# --- Help and rules ------------------------------------------------------------------------------

func test_help_explains_lunch_breaks() -> void:
	var dialog := Dialogs.HelpDialog.new()
	var texts: Array[String] = []
	_labels(dialog, texts)
	var i := texts.find("Lunch breaks")
	check(i >= 0, "a Help row about lunch breaks")
	if i >= 0:
		var t := texts[i + 1].to_lower()
		check(t.contains("11:30") and t.contains("14:00") and t.contains("16"), "says when and how many per café: %s" % texts[i + 1])
	dialog.free()


func test_lunch_capacity_comes_from_the_rules_and_is_checked() -> void:
	check_eq(GameRules.load_default().get_type("cafe").lunch_capacity, 16, "16 lunch guests per café (decision 8174395992)")
	check_eq(GameRules.load_default().get_type("office").lunch_capacity, 0, "offices take none")
	var text := FileAccess.get_file_as_string(GameRules.RULES_PATH)
	var doc: Dictionary = JSON.parse_string(text)
	for t: Dictionary in doc["rooms"]:
		if t["id"] == "office":
			t["lunch_capacity"] = 4
	var bad := GameRules.new()
	bad.parse_dict(doc)
	check(not bad.errors.is_empty(), "a lunch capacity on a room that takes no guests is refused")


# --- the painter's view of wake-ups ----------------------------------------------------------------

## The people painter walks someone to the door ahead of their next wake-up only when that wake-up
## is a departure: TowerSim.stays_at_wake says which it is, and it must be right every time (a
## lunch decision or the end of a desk lunch keeps them at the desk; going to a café is decided
## Lunch.DECIDE_LEAD early, long enough to walk to the door of the widest office).
func test_the_painter_knows_which_wake_ups_are_departures() -> void:
	var sim := _tower()
	var predicted: Dictionary = {} # person id -> [wake tick, stays]
	var checked_stay := 0
	var checked_leave := 0
	var wrong: Array[String] = []
	while state.clock.seconds < SimClock.SECONDS_PER_DAY + 18 * 3600:
		sim.tick()
		var t := sim.now()
		for pid: int in predicted.keys():
			var w: Array = predicted[pid]
			if t <= int(w[0]):
				continue
			var p: Person = sim.people.get(pid)
			predicted.erase(pid)
			if p == null:
				continue
			var still := p.state == Person.State.IN_ROOM and sim.place_of(p) == p.room_id
			if bool(w[1]):
				checked_stay += 1
				if not still:
					wrong.append("worker %d left at %d but was to stay" % [pid, w[0]])
			else:
				checked_leave += 1
				if still and p.room_since <= int(w[0]):
					wrong.append("worker %d stayed at %d but was to leave" % [pid, w[0]])
		for p: Person in sim.people.values():
			if p.kind == Person.Kind.WORKER and p.state == Person.State.IN_ROOM and p.next_tick > t and not predicted.has(p.id):
				predicted[p.id] = [p.next_tick, sim.stays_at_wake(p)]
		if wrong.size() > 5:
			break
	check(wrong.is_empty(), "every wake-up was as predicted: %s" % [wrong.slice(0, 5)])
	check(checked_stay > 50 and checked_leave > 50, "both kinds seen (%d stays, %d departures)" % [checked_stay, checked_leave])
	var widest := 0
	for id: String in rules.type_ids():
		if rules.get_type(id).occupants > 0 or rules.get_type(id).lunch_capacity > 0:
			widest = maxi(widest, rules.get_type(id).width_bays)
	check(Lunch.DECIDE_LEAD >= widest * TransportNetwork.X_UNITS_PER_BAY / TransportNetwork.WALK_UNITS_PER_TICK + 10,
			"decided early enough to walk out of the widest room (%d bays) in time" % widest)
