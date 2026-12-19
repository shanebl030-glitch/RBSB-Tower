## A fixed decorative tower shown behind the main menu. It is never playable or saved;
## rooms are placed through TowerState.restore_room so the same placement rules apply.
class_name ShowcaseLayout
extends RefCounted

## [type, bay, floor] in bottom-up order.
const ROOMS: Array[Array] = [
	["cafe", 14, 0], ["lobby", 20, 0], ["lobby", 26, 0], ["lobby", 32, 0], ["lobby", 38, 0], ["cafe", 44, 0],
	["office", 20, 1], ["office", 28, 1], ["office", 36, 1], ["cafe", 44, 1],
	["apartment", 20, 2], ["apartment", 32, 2], ["cafe", 44, 2],
	["office", 20, 3], ["office", 28, 3], ["office", 36, 3],
	["apartment", 22, 4], ["office", 34, 4],
	["office", 24, 5], ["office", 32, 5],
	["apartment", 26, 6],
	["cafe", 26, 7], ["cafe", 32, 7],
]


static func build(rules: GameRules) -> TowerState:
	var s := TowerState.new(rules)
	var next := 1
	for spec: Array in ROOMS:
		var t := rules.get_type(spec[0])
		if t == null:
			continue
		var r := RoomInstance.new(next, spec[0], spec[1], spec[2], t.width_bays)
		if s.restore_room(r).is_ok():
			next += 1
	s.restore_counters(rules.starting_balance, 0, 0, next)
	return s
