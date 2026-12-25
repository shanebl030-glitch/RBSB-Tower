extends SceneTree
# Throwaway measurement (not committed): synthetic old-limit tower, lift waits by lift count.
func _init() -> void:
	var rules := GameRules.load_default()
	var extra_lifts := int(OS.get_environment("LIFTS")) - 2
	var s := TowerState.new(rules)
	var n := 1
	var lifts: Array[int] = [0, 57, 60]
	for i in 2 + extra_lifts:
		var r := s.restore_room(RoomInstance.new(n, "lift", lifts[i], -3, 3, 33))
		assert(r.is_ok(), r.message); n += 1
	for b in range(3, 57, 6):
		assert(s.restore_room(RoomInstance.new(n, "lobby", b, 0, 6)).is_ok()); n += 1
	for f in range(1, 30):
		var t := "office" if f <= 9 else "apartment"
		var w := rules.get_type(t).width_bays
		for b in range(3, 3 + (54 / w) * w, w):
			var r := s.restore_room(RoomInstance.new(n, t, b, f, w))
			assert(r.is_ok(), r.message); n += 1
	for f in range(-1, -4, -1):
		for b in range(3, 57, 6):
			var r := s.restore_room(RoomInstance.new(n, "cafe", b, f, 6))
			assert(r.is_ok(), r.message); n += 1
	var interior: Array = []
	for x in OS.get_environment("INTERIOR").split(",", false):
		interior.append(int(x))
	for x: int in interior:
		var r := s.restore_room(RoomInstance.new(n, "lift", x, -3, 3, 33))
		assert(r.is_ok(), r.message); n += 1
	s.restore_counters(rules.starting_balance, 0, 0, n)
	print("built ", s.room_count(), " integrity ", s.verify_integrity())
	var sim := TowerSim.new(s)
	print("sim made")
	sim.stage_full_occupancy()
	print("staged")
	print("interior=%s lifts=%d rooms=%d population=%d" % [OS.get_environment("INTERIOR"), 2 + extra_lifts, s.room_count(), sim.population()])
	var t0 := Time.get_ticks_msec()
	for d in 4:
		var load := {}
		var peak := {}
		for k in 24 * 60:
			sim.run(60)
			for lid: int in sim.cars:
				var c: LiftCar = sim.cars[lid]
				var q := 0
				for fl: int in c.waiting:
					q += (c.waiting[fl] as Array).size()
				load[lid] = int(load.get(lid, 0)) + c.passengers.size()
				peak[lid] = maxi(int(peak.get(lid, 0)), q)
		print("  per lift: avg riders (minute samples) ", load.keys().map(func(k): return "%d:%.1f" % [k, load[k] / 1440.0]), " peak queue ", peak)
		var h: Dictionary = sim.book.history[-1]
		print("day %d: staff %d res %d visitors %d trips %d | wait avg %ds max %ds | ride avg %ds | trip avg %ds | replans %d abandoned %d" % [h.day, h.staff, h.residents, h.visitors, h.trips, h.avg_wait, h.max_wait, h.avg_ride, h.avg_trip, h.replans, h.abandoned])
	print("ms %d" % (Time.get_ticks_msec() - t0))
	quit()
