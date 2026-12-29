## M3 presentation: Shano's Manager's Office as approved (8178713835: preview B, with the original
## "RBSB-TOWER" plaque). Drawn by the game's room renderer (an ArtMesh, which has no text drawing:
## the lettering is original block letters); lit exactly while he is inside; his screen on exactly
## while he works at his desk; seated and typing at his chair in the Classic style. With his own
## sprite set (the private MakeHuman build) he stands at his desk instead: a seated MakeHuman pose
## is not finished (the B4 gate), so no Classic fallback is added for him here. The inspector says
## whether he is in. Synthetic towers only. Created By Shane BlackbuRn
extends TestCase

const Rush := preload("res://tools/b3_rush.gd")
const MO := "manager_office"
const MO_BAY := 48
const MO_FLOOR := 5

var rules: GameRules
var state: TowerState


func _tower() -> TowerSim:
	rules = GameRules.load_default()
	state = Rush.build(rules, [16, 40] as Array[int], 5)
	var cafe := state.room_at(MO_BAY, MO_FLOOR)
	check(cafe != null and state.demolish(cafe.id).is_ok(), "fixture: free the end of floor 5")
	check(state.build(MO, MO_BAY, MO_FLOOR).is_ok(), "build his office")
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	return sim


func _mo() -> RoomInstance:
	return state.room_at(MO_BAY, MO_FLOOR)


func _at_desk(sim: TowerSim) -> bool:
	var f := sim.founder()
	var o := sim.founder_outing()
	return f != null and o != null and f.state == Person.State.IN_ROOM and f.room_id == _mo().id and o.task == Outing.Task.OFFICE


func _size() -> Vector2:
	return Vector2(6 * WorldGrid.BAY_W, WorldGrid.FLOOR_H)


# --- drawing -----------------------------------------------------------------------------------

func test_drawn_by_the_room_renderer_with_the_plaque() -> void:
	var rec := ArtMesh.new()
	RoomArt.draw_static(rec, MO, _size(), Paint.rng_for(7))
	var fallback := ArtMesh.new()
	RoomArt.draw_static(fallback, "no_such_room", _size(), Paint.rng_for(7))
	check(rec.verts.size() > fallback.verts.size() * 10, "its own drawing, not the grey placeholder (%d vs %d vertices)" % [rec.verts.size(), fallback.verts.size()])
	check(rec.cols.has(Color("e8c766")), "the approved RBSB-TOWER plaque lettering is drawn")
	check(rec.cols.has(Color("e2c160")), "the SHANO name plate lettering is drawn")
	for lit: bool in [true, false]:
		var anim := ArtMesh.new()
		var ls := RoomLighting.LightState.new()
		ls.lit = lit
		ls.screens = 1 if lit else 0
		RoomArt.draw_animated(anim, MO, _size(), 7, 3.0, 0, null, ls)
		check(anim.verts.size() > 0, "the animated layer draws (lit %s)" % lit)


func test_block_letters_cover_both_signs() -> void:
	for word: String in ["SHANO", "RBSB-TOWER"]:
		for ch in word:
			check(Paint.BLOCK_GLYPHS.has(ch), "glyph %s" % ch)
	check_eq(Paint.block_text_width("AB", 7.0), 11.0, "5 columns a letter, 1 between")


func test_the_chair_matches_his_place_in_the_simulation() -> void:
	var sim := _tower()
	var seated := false
	var t0 := sim.now()
	while sim.now() < t0 + 12 * 3600:
		sim.tick()
		if _at_desk(sim):
			seated = true
			break
	check(seated, "he is at his desk")
	if not seated:
		return
	var f := sim.founder()
	check_eq(f.x, FounderDay.manager_desk_x(_mo()), "he stands at his chair, not the door")
	var px := SimLayer.x_to_world(f.x) - WorldGrid.room_rect(_mo().bay, _mo().floor_index, _mo().width).position.x
	check(is_equal_approx(px, RoomArt.manager_seat(_size())[0]), "where the chair is drawn (%.1f)" % px)


# --- lighting ----------------------------------------------------------------------------------

func test_lit_exactly_while_he_is_in_and_his_screen_while_he_works() -> void:
	var sim := _tower()
	var lit_n := 0
	var dark_n := 0
	var screen_n := 0
	var t0 := sim.now()
	while sim.now() < t0 + SimClock.SECONDS_PER_DAY:
		sim.run(120)
		var f := sim.founder()
		var inside := f != null and f.state == Person.State.IN_ROOM and f.room_id == _mo().id
		var ls := RoomLighting.room_state(sim, state, _mo())
		check(not ls.public, "not public lighting")
		check_eq(ls.lit, inside, "lit exactly while he is inside (%d)" % sim.now())
		check_eq(ls.screens & 1 != 0, _at_desk(sim), "his screen exactly while he works at his desk (%d)" % sim.now())
		lit_n += 1 if ls.lit else 0
		dark_n += 0 if ls.lit else 1
		screen_n += 1 if ls.screens & 1 != 0 else 0
	check(lit_n > 0 and dark_n > 0 and screen_n > 0, "seen lit (%d), dark (%d) and working (%d)" % [lit_n, dark_n, screen_n])


# --- his figure --------------------------------------------------------------------------------

func _view(sim: TowerSim, own_sprites: bool) -> Variant:
	var layer := SimLayer.new()
	layer.state = state
	layer.sim = sim
	if own_sprites:
		layer.sprites = SpritePeople.new()
		layer.founder_sprites = SpritePeople.new()
	var v: Variant = layer.room_view(sim.founder())
	layer.free()
	return v


func test_seated_and_typing_in_classic_standing_with_his_own_sprites() -> void:
	var sim := _tower()
	var t0 := sim.now()
	var ok := false
	while sim.now() < t0 + 12 * 3600:
		sim.tick()
		if _at_desk(sim) and sim.now() - sim.founder().room_since > 10:
			ok = true
			break
	check(ok, "settled at his desk")
	if not ok:
		return
	var classic: Variant = _view(sim, false)
	check(classic != null, "drawn")
	if classic == null:
		return
	var c: Array = classic
	check_eq(c[4], 1.0, "Classic: seated")
	check_eq(c[5], RoomArt.OFFICE_SEAT_H, "on his chair's seat height")
	check(c[7], "Classic: typing")
	check_eq(c[1], RoomArt.manager_seat(_size())[1], "facing his screen")
	var own: Variant = _view(sim, true)
	check(own != null, "drawn with his sprites")
	if own == null:
		return
	var s: Array = own
	check_eq(s[4], 0.0, "with his own sprites: standing (no seated MakeHuman pose yet, B4)")
	check(not s[7], "not typing")
	check_eq((s[0] as Vector2).x, (c[0] as Vector2).x, "at the same place")


# --- the inspector -----------------------------------------------------------------------------

func test_the_inspector_says_whether_he_is_in() -> void:
	var sim := _tower()
	var t := rules.get_type(MO)
	var choices := RoomStatus.live_line_choices(t)
	check(not choices.is_empty(), "the inspector reserves its line")
	var seen_in := false
	var seen_out := false
	var t0 := sim.now()
	while sim.now() < t0 + SimClock.SECONDS_PER_DAY:
		sim.run(300)
		var text := RoomStatus.describe(sim, _mo())
		var lines := text.split("\n")
		check(lines.size() >= 1 and lines.size() <= choices.size(), "within the reserved slots")
		for i in mini(lines.size(), choices.size()):
			check(choices[i].has(lines[i]), "line %d is one of its reserved texts: %s" % [i, lines[i]])
		var f := sim.founder()
		var inside := f != null and f.state == Person.State.IN_ROOM and f.room_id == _mo().id
		if inside:
			seen_in = true
			check_eq(lines[0], "Shano is in his office.", "says he is in")
		else:
			seen_out = true
			check(lines[0].begins_with("Shano is out"), "says he is out: %s" % lines[0])
	check(seen_in and seen_out, "both seen")
