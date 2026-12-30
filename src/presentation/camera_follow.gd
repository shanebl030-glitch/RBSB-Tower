## Follow Person (approved 8211901247; docs/FOLLOW-PERSON-PROPOSAL.md): where the camera centre
## goes, frame by frame, to follow one person's drawn position. Presentation only, never read by
## the simulation or saved.
##
## The camera keeps an offset from the person. When following starts, or when they reappear after
## being away, the offset is the gap from where the view is; it shrinks smoothly (exponentially,
## never faster than MAX_CATCHUP), so the view glides to them instead of snapping. Once it is gone
## the camera is exactly on them however fast they move, because drawn positions are continuous.
## While they are not drawn (off site) the camera holds still. It follows a person id, never a
## name. Created By Shane BlackbuRn
class_name CameraFollow
extends RefCounted

## How quickly the gap closes: it shrinks by e^-SETTLE_RATE a second (about 0.4 s to a tenth).
const SETTLE_RATE := 8.0
## The fastest the gap may close, in world pixels a second (a whole plot width in about a second).
const MAX_CATCHUP := 2400.0
## A gap smaller than this is closed at once (sub-pixel).
const SNAP := 0.5

## The person followed (0: nobody).
var person_id: int = 0
## Camera centre minus the person's drawn position; valid while `_on_target`.
var _offset: Vector2 = Vector2.ZERO
## Whether the person was drawn last frame (the offset then still holds).
var _on_target: bool = false


func start(pid: int) -> void:
	person_id = pid
	_on_target = false
	_offset = Vector2.ZERO


func stop() -> void:
	person_id = 0
	_on_target = false
	_offset = Vector2.ZERO


func is_following() -> bool:
	return person_id != 0


## The camera centre for this frame: `target` is where the person is drawn now (null while they
## are not drawn), `centre` where the camera centre is now, `delta` the frame time in seconds.
func step(target: Variant, centre: Vector2, delta: float) -> Vector2:
	if person_id == 0 or target == null:
		_on_target = false
		return centre
	var t: Vector2 = target
	if not _on_target:
		_offset = centre - t
		_on_target = true
	var gap := _offset.length()
	if gap <= SNAP:
		_offset = Vector2.ZERO
	else:
		var closed := minf(gap - gap * exp(-SETTLE_RATE * maxf(delta, 0.0)), MAX_CATCHUP * maxf(delta, 0.0))
		var left := gap - closed
		_offset = Vector2.ZERO if left <= SNAP else _offset * (left / gap)
	return t + _offset
