## P3.2: whether a room is lit, which screens and TV are on and where steam rises, derived from the
## simulation's real presence and clock (docs/P3-PROPOSAL.md, P3.2 implementation choices).
## Read-only: no simulation decision reads it, and nothing here changes the simulation.
## Created By Shane BlackbuRn
class_name RoomLighting
extends RefCounted


class LightState:
	var lit: bool = false
	## Lobbies, stairs and lift shafts: lit at all hours.
	var public: bool = false
	## Office: bit i = desk i's monitor on. Apartment: bit 0 = the TV on.
	var screens: int = 0
	## Café: bit 0 = the coffee machine, bit 1 + i = table i.
	var steam: int = 0
	## Ambient movement (an apartment's curtains): only while someone is home and awake.
	var animated: bool = false
	## Café lighting follows the interim visitor window until P3.4.
	var interim: bool = false


static func daylight(_time_of_day: int) -> float:
	return 1.0


static func bedtime(_person_id: int, _day: int) -> int:
	return 0


static func wake_time(_person_id: int, _day: int) -> int:
	return 0


static func asleep(_p: Person, _tick: int) -> bool:
	return false


static func room_state(_sim: TowerSim, _state: TowerState, _room: RoomInstance) -> LightState:
	var s := LightState.new()
	s.lit = true
	return s
