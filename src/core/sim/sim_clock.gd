## Deterministic game clock. Time advances only in whole simulation ticks of TICK_SECONDS game
## seconds; the display speed decides how many ticks run per real second, never the tick size,
## so the simulation's results do not depend on frame rate or speed setting.
class_name SimClock
extends RefCounted

const TICK_SECONDS := 1
const SECONDS_PER_DAY := 86400
## New towers start on day 1 at 07:00, just before the morning arrivals.
const START_SECONDS := 7 * 3600

enum Speed { PAUSED, NORMAL, FAST, FASTEST }
## Game seconds per real second at each speed (1x, 3x, 10x).
const GAME_SECONDS_PER_REAL_SECOND: Dictionary[Speed, int] = {
	Speed.PAUSED: 0, Speed.NORMAL: 30, Speed.FAST: 90, Speed.FASTEST: 300,
}
const SPEED_LABELS: Dictionary[Speed, String] = {
	Speed.PAUSED: "Paused", Speed.NORMAL: "1×", Speed.FAST: "3×", Speed.FASTEST: "10×",
}
## Upper bound on ticks run in one frame. If a frame would need more, the simulation runs
## slower than requested instead of freezing the game ("spiral of death" protection).
const MAX_TICKS_PER_FRAME := 1200

## Seconds since day 1, 00:00.
var seconds: int = START_SECONDS


## 1-based day number.
func day() -> int:
	return seconds / SECONDS_PER_DAY + 1


func second_of_day() -> int:
	return seconds % SECONDS_PER_DAY


func hour() -> int:
	return second_of_day() / 3600


func minute() -> int:
	return (second_of_day() % 3600) / 60


## "Day 3 · 08:15"
func label() -> String:
	return "Day %d · %02d:%02d" % [day(), hour(), minute()]


## Advances one tick. Returns true when this tick crossed midnight (a new day began).
func tick() -> bool:
	var before := day()
	seconds += TICK_SECONDS
	return day() != before


## Converts real elapsed time at a speed into whole ticks, carrying the fraction between frames.
## `carry` is the caller's accumulator in game seconds; returns [ticks, new_carry, dropped] where
## `dropped` is true when MAX_TICKS_PER_FRAME limited the step.
static func ticks_for(real_delta: float, speed: Speed, carry: float) -> Array:
	var game := carry + maxf(real_delta, 0.0) * GAME_SECONDS_PER_REAL_SECOND[speed]
	var ticks := int(game / TICK_SECONDS)
	var rest := game - ticks * TICK_SECONDS
	var dropped := false
	if ticks > MAX_TICKS_PER_FRAME:
		ticks = MAX_TICKS_PER_FRAME
		rest = 0.0
		dropped = true
	return [ticks, rest, dropped]
