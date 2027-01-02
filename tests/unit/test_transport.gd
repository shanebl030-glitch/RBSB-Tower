## S2: stairs and lift shafts as multi-storey structures (placement, support, demolition,
## extend/shorten with exact money, undo/redo, saving).
extends TestCase

var rules: GameRules
var state: TowerState


func before_each() -> void:
	rules = shipped_rules()
	state = TowerState.new(rules)


func _snapshot() -> String:
	return JSON.stringify(SaveCodec.state_to_dict(state), "", true)


func _ok(r: ActionResult, label: String) -> ActionResult:
	check(r.is_ok(), "%s: %s" % [label, r.message])
	return r


## A ground-floor row of lobbies (6-bay slots at bays 0..35) as a base to build on, leaving
## the slots in `skip` empty for transport that starts at floor 0. Returns lobbies built.
func _ground(skip: Array[int] = []) -> int:
	var built := 0
	for b in range(0, 36, 6):
		if b in skip:
			continue
		_ok(state.build("lobby", b, 0), "lobby at %d" % b)
		built += 1
	return built


func test_shipped_transport_types() -> void:
	var stairs := rules.get_type("stairs")
	var lift := rules.get_type("lift")
	check(stairs != null and stairs.is_stairs() and stairs.min_height == 2 and stairs.max_height == 2, "stairs: fixed two storeys")
	check(lift != null and lift.is_lift() and lift.min_height == 2 and lift.max_height >= 30, "lift: 2..30+ storeys")
	check_eq(lift.cost_for(5), lift.cost + 5 * lift.cost_per_floor, "lift cost grows per storey")
	check_eq(rules.refund_for("lift", 5), lift.cost_for(5) * rules.refund_percent / 100, "refund scales with height")


func test_stairs_occupy_two_storeys_and_cost_once() -> void:
	_ground([6])
	var before := state.balance
	var r := _ok(state.build("stairs", 6, 0), "stairs G-1")
	check_eq(r.room.height, 2, "height 2")
	check_eq(state.balance, before - rules.get_type("stairs").cost, "charged once")
	check(state.room_at(6, 0) != null and state.room_at(7, 1) != null, "occupies both storeys")
	check_eq(state.room_at(7, 1).id, r.room.id, "same structure on the upper storey")
	check(not state.is_occupied(8, 1), "only its own two bays")
	check(not state.build("office", 6, 1).is_ok(), "cannot build a room into the stairwell")
	check(state.verify_integrity().is_empty(), "integrity")


func test_stairs_need_support_and_fit_the_plot() -> void:
	check_eq(state.check_build("stairs", 0, 0).code, ActionResult.Code.OK, "G-1 stairs anchored by the ground")
	check_eq(state.check_build("stairs", 0, 2).code, ActionResult.Code.UNSUPPORTED, "floating stairs refused")
	check_eq(state.check_build("stairs", 0, rules.floor_count - 1).code, ActionResult.Code.OUT_OF_BOUNDS, "cannot rise above the top floor")
	check_eq(state.check_build("stairs", 0, -1).code, ActionResult.Code.OK, "B1-G stairs span the ground")
	check_eq(state.check_build("stairs", 0, -3).code, ActionResult.Code.UNSUPPORTED, "B3-B2 stairs need built space above")


func test_lift_spans_any_height_and_checks_every_storey() -> void:
	_ground([12])
	var lift := rules.get_type("lift")
	check_eq(state.check_build("lift", 12, 0, 1).code, ActionResult.Code.OUT_OF_BOUNDS, "one storey is too short")
	check_eq(state.check_build("lift", 12, 0, lift.max_height + 1).code, ActionResult.Code.OUT_OF_BOUNDS, "too tall")
	var before := state.balance
	var r := _ok(state.build("lift", 12, -3, 10), "lift B3-6")
	check_eq(state.balance, before - lift.cost_for(10), "cost for 10 storeys")
	check_eq(r.room.top_floor(), 6, "top floor 6")
	for f in range(-3, 7):
		check(state.room_at(13, f) != null and state.room_at(13, f).id == r.room.id, "occupies floor %d" % f)
	check(not state.is_occupied(13, 7), "nothing above the top")
	# Overlap on any storey is refused.
	check_eq(state.check_build("lift", 10, 4, 3).code, ActionResult.Code.OVERLAP, "overlaps a storey of the shaft")
	check(state.verify_integrity().is_empty(), "integrity")


func test_rooms_rest_on_a_shaft_and_block_its_demolition() -> void:
	_ground()
	var shaft := _ok(state.build("lift", 0, 1, 3), "lift 1-3 on the lobby").room
	# A room wider than the shaft top, with nothing else under it, is unsupported.
	check_eq(state.check_build("office", 0, 4).code, ActionResult.Code.UNSUPPORTED, "office mostly over air")
	var stairs := _ok(state.build("stairs", 0, 4), "stairs resting on the shaft top").room
	check_eq(state.check_demolish(shaft.id).code, ActionResult.Code.SUPPORTS_ROOMS_ABOVE, "shaft holds the stairs")
	var held := state.rooms_supported_by(shaft)
	check(held.size() == 1 and held[0].id == stairs.id, "exactly the stairs depend on the shaft")
	_ok(state.demolish(stairs.id), "remove the stairs")
	_ok(state.demolish(shaft.id), "then the shaft")
	check(state.verify_integrity().is_empty(), "integrity")


func test_extend_and_shorten_charge_and_refund_per_storey() -> void:
	_ground([0])
	var lift := rules.get_type("lift")
	var shaft := _ok(state.build("lift", 0, 0, 3), "lift G-2").room
	var b0 := state.balance
	var up := _ok(state.resize(shaft.id, 0, 6), "extend to G-5")
	check_eq(state.balance, b0 - 3 * lift.cost_per_floor, "three storeys charged")
	check_eq(up.money_delta, -3 * lift.cost_per_floor, "delta reported")
	check_eq(state.get_room(shaft.id).height, 6, "now 6 storeys")
	var down := _ok(state.resize(shaft.id, -2, 8), "extend down to B2")
	check_eq(down.money_delta, -2 * lift.cost_per_floor, "two more storeys")
	var b1 := state.balance
	_ok(state.resize(shaft.id, -2, 5), "shorten the top by 3")
	check_eq(state.balance, b1 + rules.shorten_refund_for("lift", 3), "refund for 3 storeys")
	check(state.ledger_balanced(), "ledger balanced")
	check(state.verify_integrity().is_empty(), "integrity")


func test_resize_refusals_change_nothing() -> void:
	_ground()
	var shaft := _ok(state.build("lift", 0, 1, 3), "lift 1-3").room
	var stairs := _ok(state.build("stairs", 0, 4), "stairs on top").room
	var cases: Array = [
		[shaft.id, 1, 2, ActionResult.Code.SUPPORTS_ROOMS_ABOVE, "shortening under the stairs"],
		[shaft.id, 2, 2, ActionResult.Code.UNSUPPORTED, "shortening the bottom leaves it floating"],
		[shaft.id, 1, 1, ActionResult.Code.OUT_OF_BOUNDS, "below the minimum height"],
		[shaft.id, 5, 3, ActionResult.Code.INVALID_STATE, "moving rather than resizing"],
		[shaft.id, 1, 3, ActionResult.Code.INVALID_STATE, "same size"],
		[stairs.id, 4, 3, ActionResult.Code.INVALID_STATE, "stairs cannot be resized"],
		[9999, 0, 3, ActionResult.Code.NOT_FOUND, "unknown structure"],
	]
	for c: Array in cases:
		var before := _snapshot()
		var rev := state.revision
		var r := state.resize(c[0], c[1], c[2])
		check_eq(r.code, c[3], "%s: code" % c[4])
		check(not r.message.is_empty(), "%s: explained" % c[4])
		check_eq(_snapshot(), before, "%s: nothing changed" % c[4])
		check_eq(state.revision, rev, "%s: revision unchanged" % c[4])
	# Extending into another structure is an overlap, and nothing changes.
	var before := _snapshot()
	check_eq(state.resize(shaft.id, 1, 4).code, ActionResult.Code.OVERLAP, "extending into the stairs")
	# U3 (owner decisions U3-A to U3-D): a shaft may now extend down into a lobby that keeps a free
	# 2-bay entrance; checked without changing anything (refusals into other structures and the
	# U3-E entrance refusal are covered in test_u3_layers).
	check(state.check_resize(shaft.id, 0, 4).is_ok(), "extending down into the lobby is allowed since U3")
	check_eq(_snapshot(), before, "overlap refusals changed nothing")


func test_resize_undo_redo_is_exact() -> void:
	var lobbies := _ground([0])
	var history := ConstructionHistory.new()
	var built := _ok(history.build(state, "lift", 0, 0, 3), "build through history").room
	var after_build := _snapshot()
	_ok(history.resize(state, built.id, -2, 9), "extend both ways")
	var after_resize := _snapshot()
	_ok(history.resize(state, built.id, -2, 4), "shorten the top")
	var after_shorten := _snapshot()
	_ok(history.undo(state), "undo shorten")
	check_eq(_snapshot(), after_resize, "undo shorten restores size and money exactly")
	_ok(history.undo(state), "undo extend")
	check_eq(_snapshot(), after_build, "undo extend restores size and money exactly")
	_ok(history.redo(state), "redo extend")
	check_eq(_snapshot(), after_resize, "redo extend")
	_ok(history.redo(state), "redo shorten")
	check_eq(_snapshot(), after_shorten, "redo shorten")
	_ok(history.undo(state), "undo shorten again")
	_ok(history.undo(state), "undo extend again")
	_ok(history.undo(state), "undo build")
	check_eq(state.room_count(), lobbies, "only the lobbies remain")
	check_eq(state.balance, rules.starting_balance - lobbies * rules.get_type("lobby").cost, "all lift money returned")
	check(state.ledger_balanced() and state.verify_integrity().is_empty(), "ledger and integrity")


func test_undo_of_resize_is_refused_when_something_now_depends_on_it() -> void:
	_ground([0])
	var history := ConstructionHistory.new()
	var shaft := _ok(history.build(state, "lift", 0, 0, 3), "lift G-2").room
	_ok(history.resize(state, shaft.id, 0, 5), "extend to G-4")
	# Built outside the history, so undo of the extension comes next and must be refused.
	_ok(state.build("stairs", 0, 5), "stairs resting on the new top")
	var before := _snapshot()
	var r := history.undo(state)
	check_eq(r.code, ActionResult.Code.SUPPORTS_ROOMS_ABOVE, "undoing the extension under the stairs refused: %s" % r.message)
	check_eq(_snapshot(), before, "nothing changed")
	check(history.can_undo(), "the entry stays undoable once the stairs are gone")


func test_save_round_trip_with_transport() -> void:
	_ground([6, 12])
	_ok(state.build("stairs", 6, 0), "stairs")
	var shaft := _ok(state.build("lift", 12, -3, 12), "lift B3-8").room
	_ok(state.build("stairs", 13, 9), "stairs resting on the shaft top (bays 13-14 of 12-14)")
	var text := SaveCodec.encode(state, 3)
	var r := SaveCodec.decode(text, rules)
	check(r.ok, "decodes: %s" % r.error)
	if not r.ok:
		return
	check_eq(JSON.stringify(SaveCodec.state_to_dict(r.state), "", true), _snapshot(), "identical state")
	check_eq(r.state.get_room(shaft.id).height, 12, "height restored")
	# One-storey rooms carry no height field (keeps earlier schema-2 checksums valid).
	var doc: Dictionary = JSON.parse_string(text)
	for e: Dictionary in doc["state"]["rooms"]:
		check(e.has("height") == (e["type"] == "stairs" or e["type"] == "lift"), "height only on transport (%s)" % e["type"])


func test_load_order_handles_rooms_resting_on_a_shaft_that_spans_the_ground() -> void:
	# A room on floor 2 can rest on a shaft whose lowest storey is B3. Loading by absolute floor
	# would place the room (|2|) before the shaft (|-3|) and wrongly reject the save.
	var shaft := _ok(state.build("lift", 0, -3, 5), "lift B3-1, anchored by the ground").room
	_ok(state.build("stairs", 0, 2), "stairs on floor 2 resting on the shaft top")
	check_eq(shaft.top_floor(), 1, "shaft top is floor 1")
	var d: Dictionary = SaveCodec.state_to_dict(state)
	for order: int in 2:
		var rooms: Array = d["rooms"]
		rooms.reverse()
		var doc := JSON.stringify({"format": SaveCodec.FORMAT_ID, "schema_version": SaveCodec.LOBBY_LAYER_VERSION,
			"game_version": "test", "saved_at_unix": 1, "state": d, "checksum": SaveCodec.checksum(d)})
		var r := SaveCodec.decode(doc, rules)
		check(r.ok, "loads in file order %d: %s" % [order, r.error])


func test_support_depth_orders_every_dependency() -> void:
	# Every supporter has a strictly smaller depth than what it holds, for all span shapes.
	for bottom in range(-3, 6):
		for top in range(bottom, 8):
			var sf := TowerState.support_floor_for_span(bottom, top)
			if sf == TowerState.NO_SUPPORT_NEEDED:
				check_eq(TowerState.support_depth(bottom, top), 0, "anchored span %d..%d has depth 0" % [bottom, top])
				continue
			# Any structure occupying the support storey sf has depth < this one's.
			for qb in range(-3, 8):
				for qt in range(qb, 8):
					if sf < qb or sf > qt:
						continue
					check(TowerState.support_depth(qb, qt) < TowerState.support_depth(bottom, top),
							"supporter %d..%d before %d..%d" % [qb, qt, bottom, top])


func test_save_rejects_invalid_heights() -> void:
	_ground([6, 12])
	_ok(state.build("lift", 12, 0, 4), "lift")
	_ok(state.build("stairs", 6, 0), "stairs")
	var base: Dictionary = SaveCodec.state_to_dict(state)
	var mutate := {
		"lift too short": func(d: Dictionary) -> void: _entry(d, "lift")["height"] = 1,
		"lift too tall": func(d: Dictionary) -> void: _entry(d, "lift")["height"] = 99,
		"stairs height 3": func(d: Dictionary) -> void: _entry(d, "stairs")["height"] = 3,
		"text height": func(d: Dictionary) -> void: _entry(d, "lift")["height"] = "4",
		"fractional height": func(d: Dictionary) -> void: _entry(d, "lift")["height"] = 2.5,
		"missing lift height": func(d: Dictionary) -> void: _entry(d, "lift").erase("height"),
		"room with height": func(d: Dictionary) -> void: _entry(d, "lobby")["height"] = 2,
	}
	for label: String in mutate:
		var d: Dictionary = base.duplicate(true)
		mutate[label].call(d)
		var doc := JSON.stringify({"format": SaveCodec.FORMAT_ID, "schema_version": SaveCodec.LOBBY_LAYER_VERSION,
			"game_version": "test", "saved_at_unix": 1, "state": d, "checksum": SaveCodec.checksum(d)})
		var r := SaveCodec.decode(doc, rules)
		check(not r.ok and r.state == null, "%s rejected" % label)


func _entry(d: Dictionary, type_id: String) -> Dictionary:
	for e: Dictionary in d["rooms"]:
		if e["type"] == type_id:
			return e
	return {}


func test_lift_drag_span() -> void:
	check_eq(GameController.lift_span(3, 3, 2), Vector2i(3, 2), "click: shortest shaft upward")
	check_eq(GameController.lift_span(1, 4, 2), Vector2i(1, 4), "drag up")
	check_eq(GameController.lift_span(4, 1, 2), Vector2i(1, 4), "drag down gives the same span")
	check_eq(GameController.lift_span(-3, 2, 2), Vector2i(-3, 6), "through the ground")
	check_eq(GameController.lift_span(0, 1, 2), Vector2i(0, 2), "one floor of drag is the minimum shaft")
