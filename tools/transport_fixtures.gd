## U4c measurement fixtures (docs/RETROFIT-PROPOSAL.md §2, §9, §10): synthetic dense towers, never
## anyone's save. Test tooling only (tools/ is not exported).
##
## "dense": 64 bays, G–29 and B1–B3. Edge lifts B3–29 at bays 0–2 and 57–59; 9 lobbies (bays
## 3–56); 6 offices a floor on floors 1–9 (54), 4 flats a floor on floors 10–29 (80), 9 cafés a
## floor on B1–B3 (27), all in bays 3–50 above ground. The transport-baseline fixture.
##
## "dense-stairs": the same with a staggered stair chain from B3 to floor 29: a flight starting
## on every storey, alternating between bays 51–52 (odd start) and 53–54 (even start), each resting
## on (or hanging from) the flight below (or above) it. The right lift moves to bays 55–57 so every
## floor stays one walkable run; lobbies and cafés stop at bay 50 (8 lobbies, 24 cafés).
## Created By Shane BlackbuRn
extends RefCounted

## Interior retrofit shafts, Vector3i(bay, bottom floor, height): B3–29 through cafés, the lobby,
## offices and flats, 3 clear bays or more from every other shaft.
const RETROFIT_2: Array[Vector3i] = [Vector3i(21, -3, 33), Vector3i(39, -3, 33)]
const RETROFIT_4: Array[Vector3i] = [Vector3i(12, -3, 33), Vector3i(24, -3, 33), Vector3i(36, -3, 33), Vector3i(48, -3, 33)]


static func build(rules: GameRules, variant: String) -> TowerState:
	var s := TowerState.new(rules)
	var n := [1] # boxed: lambdas capture by value
	var stairs := variant == "dense-stairs"
	var right_lift := 55 if stairs else 57
	var band_end := 51 if stairs else 57 # lobbies and cafés stop before this bay
	var add := func(t: String, bay: int, f: int, h: int = 1) -> void:
		var r := s.restore_room(RoomInstance.new(n[0], t, bay, f, rules.get_type(t).width_bays, h))
		assert(r.is_ok(), "%s %s at %d/%d: %s" % [variant, t, bay, f, r.message])
		n[0] += 1
	add.call("lift", 0, -3, 33)
	add.call("lift", right_lift, -3, 33)
	for b in range(3, band_end - 5, 6):
		add.call("lobby", b, 0)
	for f in range(1, 30):
		var t := "office" if f <= 9 else "apartment"
		var w := rules.get_type(t).width_bays
		for b in range(3, 3 + (48 / w) * w, w):
			add.call(t, b, f)
	for f in range(-1, -4, -1):
		for b in range(3, band_end - 5, 6):
			add.call("cafe", b, f)
	if stairs:
		# Built top-down for the basements (each hangs from the one above) and bottom-up above
		# ground; restore order does not matter to the validator, but keep it readable.
		for f in range(-1, 29):
			add.call("stairs", 51 if posmod(f, 2) == 1 else 53, f, 2)
		for f in [-2, -3]:
			add.call("stairs", 51 if posmod(f, 2) == 1 else 53, f, 2)
	# A balanced ledger with room for retrofits: the extra money is booked as income.
	var extra := GameRules.MAX_MONEY / 10
	s.restore_counters(rules.starting_balance + extra, 0, 0, n[0], extra, 0)
	return s
