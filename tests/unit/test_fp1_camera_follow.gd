## Follow Person FP1 (approved 8211901247; docs/FOLLOW-PERSON-PROPOSAL.md): the camera-follow rule
## on its own, fed recorded position tracks. It eases from where the view is to the person with a
## bounded step (no snapping), then stays on them exactly however fast they move (a lift at 10x),
## holds still while they are not drawn, resumes smoothly, and behaves the same at any frame rate.
## Created By Shane BlackbuRn
extends TestCase

const DT := 1.0 / 60.0


func test_it_eases_from_the_view_to_the_person_with_a_bounded_step() -> void:
	var f := CameraFollow.new()
	f.start(7)
	check(f.is_following() and f.person_id == 7, "following person 7")
	var centre := Vector2(0, 0)
	var target := Vector2(1200, -300)
	var prev_gap := centre.distance_to(target)
	var largest := 0.0
	var frames := 0
	while centre.distance_to(target) > 0.5 and frames < 600:
		var next := f.step(target, centre, DT)
		var moved := next.distance_to(centre)
		largest = maxf(largest, moved)
		check(next.distance_to(target) < prev_gap + 0.001, "the gap never grows (frame %d)" % frames)
		prev_gap = next.distance_to(target)
		centre = next
		frames += 1
	check(largest <= CameraFollow.MAX_CATCHUP * DT + 0.001, "no step larger than the cap (%.1f px)" % largest)
	check(largest > 0.0, "it moves")
	check(frames > 10, "eased over several frames, not snapped (%d)" % frames)
	check(frames <= 90, "and there within a second and a half (%d frames)" % frames)
	check(f.step(target, centre, DT).distance_to(target) < 0.001, "then exactly on them")


func test_once_caught_up_it_stays_on_a_fast_moving_person() -> void:
	var f := CameraFollow.new()
	f.start(3)
	var target := Vector2(100, 0)
	var centre := f.step(target, target, DT) # already on them
	var worst := 0.0
	for i in 240:
		target += Vector2(0, -60.0) # a lift car at 10x: 3,600 px a second
		centre = f.step(target, centre, DT)
		worst = maxf(worst, centre.distance_to(target))
	check(worst < 0.001, "never falls behind (worst %.3f px)" % worst)


func test_it_holds_still_while_the_person_is_not_drawn_and_resumes_smoothly() -> void:
	var f := CameraFollow.new()
	f.start(5)
	var centre := Vector2(400, -200)
	centre = f.step(Vector2(400, -200), centre, DT)
	var moved := 0
	for i in 120:
		if f.step(null, centre, DT) != centre:
			moved += 1
	check_eq(moved, 0, "held still for two seconds while away")
	# They come back in somewhere else: the camera eases there, never jumps.
	var back := Vector2(2400, -900)
	var largest := 0.0
	for i in 180:
		var next := f.step(back, centre, DT)
		largest = maxf(largest, next.distance_to(centre))
		centre = next
	check(largest <= CameraFollow.MAX_CATCHUP * DT + 0.001, "resumes with bounded steps (%.1f px)" % largest)
	check(centre.distance_to(back) < 0.5, "and reaches them")


func test_the_same_at_any_frame_rate() -> void:
	var ends: Array[float] = []
	for fps: int in [30, 60, 144]:
		var f := CameraFollow.new()
		f.start(1)
		var centre := Vector2.ZERO
		var target := Vector2(300, 0)
		for i in roundi(0.4 * fps):
			centre = f.step(target, centre, 1.0 / fps)
		ends.append(centre.distance_to(target))
	check(absf(ends[0] - ends[2]) < 8.0, "after 0.4 s the gap is about the same at 30, 60 and 144 fps: %s" % [ends])


func test_stop_and_restart() -> void:
	var f := CameraFollow.new()
	check(not f.is_following(), "not following at first")
	f.start(9)
	f.step(Vector2(50, 50), Vector2.ZERO, DT)
	f.stop()
	check(not f.is_following() and f.person_id == 0, "stopped")
	check_eq(f.step(Vector2(500, 500), Vector2(10, 10), DT), Vector2(10, 10), "stopped: the camera is left alone")
	f.start(4)
	var c := f.step(Vector2(500, 0), Vector2.ZERO, DT)
	check(c.length() > 0.0 and c.length() <= CameraFollow.MAX_CATCHUP * DT + 0.001, "a new follow eases from where the view is")
