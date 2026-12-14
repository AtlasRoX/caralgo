extends Node2D
## Headless sensor checks. Run: godot --headless --path . res://tests/sensor_test.tscn

var track: Track
var failures: int = 0
var car_scene: PackedScene = load("res://scenes/car/car.tscn")


func _ready() -> void:
	track = (load("res://scenes/track/track.tscn") as PackedScene).instantiate()
	add_child(track)
	_run.call_deferred()


func _check(name: String, ok: bool, info: String) -> void:
	print(("PASS " if ok else "FAIL ") + name + "  " + info)
	if not ok:
		failures += 1


func _new_car(xf: Transform2D) -> Car:
	var c: Car = car_scene.instantiate()
	add_child(c)
	c.reset_to(xf)
	return c


func _at(index: int, heading_offset: float, lateral: float = 0.0) -> Transform2D:
	var g: TrackGeometry = track.geometry
	return Transform2D(g.tangents[index].angle() + heading_offset, g.centerline[index] + g.normals[index] * lateral)


func _settle() -> void:
	for i in 3:
		await get_tree().physics_frame


func _run() -> void:
	var g: TrackGeometry = track.geometry
	var wall: float = g.road_width * 0.5 + track.wall_offset
	var car: Car = _new_car(_at(g.start_index, 0.0))
	await _settle()
	var s: CarSensors = car.sensors
	var r: PackedFloat32Array = car.get_sensor_readings()
	print("readings at start: ", r)
	_check("9 sensors", r.size() == 9, str(r.size()))
	var in_range: bool = true
	for v in r:
		in_range = in_range and v >= 0.0 and v <= 1.0
	_check("normalized 0..1", in_range, "")
	var expect: float = wall / s.max_range
	_check("90L/90R see barriers at expected distance", absf(r[5] - expect) < 0.03 and absf(r[6] - expect) < 0.03, "L=%.3f R=%.3f expect=%.3f" % [r[5], r[6], expect])
	_check("debug off by default", not s.debug_visible, "")

	# Rotate in place: forward sensor now faces a barrier.
	car.reset_to(_at(g.start_index, PI / 2.0))
	await _settle()
	r = car.get_sensor_readings()
	_check("rotation updates readings (front)", absf(r[0] - expect) < 0.03 and s.hit_types[0] == CarSensors.Hit.WALL, "front=%.3f" % r[0])

	# Sweep positions/angles: every wall hit lies on a barrier line; both sides seen.
	var left_hits: int = 0
	var right_hits: int = 0
	var bad: int = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for k in 40:
		var idx: int = rng.randi() % g.point_count()
		car.reset_to(_at(idx, rng.randf_range(-PI, PI), rng.randf_range(-60.0, 60.0)))
		await _settle()
		for i in s.sensor_count():
			if s.hit_types[i] != CarSensors.Hit.WALL:
				continue
			var dir: Vector2 = car.global_transform.basis_xform(Vector2.from_angle(deg_to_rad(s.angles_degrees[i])))
			var p: Vector2 = car.global_position + dir.normalized() * s.distances[i]
			var lp: Vector2 = track.to_local(p)
			var j: int = g.get_closest_segment(lp)
			var lat: float = (lp - g.centerline[j]).dot(g.normals[j])
			# Must be in run-off (never on the road). Inner barriers fold slightly
			# inward on corners tighter than the barrier offset.
			var dc: float = g.distance_from_centerline(lp)
			if dc < g.road_width * 0.5 + 20.0 or dc > wall + 2.0:
				bad += 1
				print("  off-barrier: idx=%d sensor=%d hit=%s dist_from_center=%.1f wall=%.1f curv=%.4f" % [idx, i, lp, g.distance_from_centerline(lp), wall, g.curvature[j]])
			if lat > 0.0:
				left_hits += 1
			else:
				right_hits += 1
	var inner_side: String = "left" if g.inner_is_left else "right"
	_check("hits lie on barriers (in run-off, never on road)", bad == 0, "off-barrier hits=%d" % bad)
	_check("inner+outer boundaries detected", left_hits > 0 and right_hits > 0, "left=%d right=%d (inner=%s)" % [left_hits, right_hits, inner_side])

	# Second car ahead is detected as CAR; cars stay independent.
	car.reset_to(_at(g.start_index, 0.0))
	var other: Car = _new_car(_at((g.start_index + 6) % g.point_count(), 0.0))
	await _settle()
	_check("other car detected", car.sensors.hit_types[0] == CarSensors.Hit.CAR, "front=%.3f type=%d" % [car.sensors.readings[0], car.sensors.hit_types[0]])
	_check("cars independent", other.sensors.hit_types[0] != CarSensors.Hit.CAR and other.get_sensor_readings() != car.get_sensor_readings(), "other front=%.3f" % other.sensors.readings[0])
	other.queue_free()
	await _settle()

	# Visualization does not change values.
	var before: PackedFloat32Array = car.get_sensor_readings()
	car.sensors.debug_visible = true
	await _settle()
	_check("debug view doesn't alter readings", before == car.get_sensor_readings(), "")
	car.sensors.debug_visible = false

	# Moving updates readings.
	before = car.get_sensor_readings()
	for i in 40:
		car.set_controls(1.0, 0.6)
		await get_tree().physics_frame
	_check("readings update while driving", before != car.get_sensor_readings(), str(car.get_sensor_readings()))

	# Perf: 200 cars x 9 rays.
	var many: Array[Car] = []
	for k in 200:
		many.append(_new_car(_at((k * 3) % g.point_count(), 0.0, float(k % 5 - 2) * 20.0)))
	await _settle()
	var t0: int = Time.get_ticks_usec()
	for c in many:
		c.sensors.update_now()
	var ms: float = (Time.get_ticks_usec() - t0) / 1000.0
	var per_ray_us: float = ms * 1000.0 / (200.0 * 9.0)
	print("  perf: 200 cars x 9 rays = %.2f ms (%.2f us/ray); update_interval=3 -> ~%.2f ms/frame" % [ms, per_ray_us, ms / 3.0])
	_check("ray cost < 10 us", per_ray_us < 10.0, "%.2f us/ray" % per_ray_us)

	print("RESULT: %s (%d failures)" % ["OK" if failures == 0 else "FAILED", failures])
	get_tree().quit(1 if failures else 0)
