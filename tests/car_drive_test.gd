extends Node2D
## Headless check of the car through its public control interface only.
## Run: godot --headless --path . res://tests/car_drive_test.tscn

var track: Track
var car: Car
var off_track_events: int = 0
var collisions: int = 0
var failures: int = 0


func _ready() -> void:
	track = (load("res://scenes/track/track.tscn") as PackedScene).instantiate()
	add_child(track)
	car = (load("res://scenes/car/car.tscn") as PackedScene).instantiate()
	add_child(car)
	car.off_track_changed.connect(func(_o: bool) -> void: off_track_events += 1)
	car.collided.connect(func(_i: float) -> void: collisions += 1)
	_run.call_deferred()


func _drive(seconds: float, t: float, s: float, b: float = 0.0, h: float = 0.0) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		car.set_controls(t, s, b, h)
		await get_tree().physics_frame


func _check(name: String, ok: bool, info: String) -> void:
	print(("PASS " if ok else "FAIL ") + name + "  " + info)
	if not ok:
		failures += 1


func _spawn(heading_offset: float = 0.0) -> void:
	var x: Transform2D = track.get_start_transform()
	car.reset_to(Transform2D(x.get_rotation() + heading_offset, x.origin))
	await get_tree().physics_frame


func _run() -> void:
	await _spawn()
	var speeds: Array[float] = []
	for i in 3:
		await _drive(0.8, 1.0, 0.0)
		speeds.append(car.state.forward_speed)
	_check("smooth acceleration", speeds[0] < speeds[1] and speeds[1] < speeds[2] and speeds[0] < car.physics.max_forward_speed * 0.8, str(speeds))
	var before: float = car.state.forward_speed
	await _drive(0.5, 0.0, 0.0)
	_check("coasting decelerates gradually", car.state.forward_speed < before and car.state.forward_speed > before * 0.8, "%.0f -> %.0f" % [before, car.state.forward_speed])
	var frames: int = 0
	while car.state.forward_speed > 1.0 and frames < 600:
		await _drive(1.0 / 60.0, 0.0, 0.0, 1.0)
		frames += 1
	_check("brake stops smoothly", frames > 10 and frames < 120, "%d frames" % frames)
	await _drive(3.0, -1.0, 0.0)
	_check("reverse capped", car.state.forward_speed < -50.0 and car.state.forward_speed >= -car.physics.max_reverse_speed - 1.0, "%.0f" % car.state.forward_speed)

	# Steering vs speed.
	await _spawn()
	await _drive(0.25, 1.0, 0.0)
	await _drive(0.4, 0.0, 1.0)
	var yaw_slow: float = absf(car.state.angular_velocity)
	var v_slow: float = car.state.forward_speed
	await _spawn()
	await _drive(0.6, 1.0, 0.0)
	await _drive(0.4, 0.3, 1.0)
	var yaw_mid: float = absf(car.state.angular_velocity)
	var v_mid: float = car.state.forward_speed
	await _spawn()
	await _drive(2.5, 1.0, 0.0)
	await _drive(0.4, 1.0, 1.0)
	var yaw_fast: float = absf(car.state.angular_velocity)
	var v_fast: float = car.state.forward_speed
	_check("low-speed steering reduced", yaw_slow < yaw_mid, "v=%.0f yaw=%.2f vs v=%.0f yaw=%.2f" % [v_slow, yaw_slow, v_mid, yaw_mid])
	_check("high-speed steering limited", yaw_fast < yaw_mid * 1.2, "v=%.0f yaw=%.2f" % [v_fast, yaw_fast])
	var grip_drift: float = car.state.drift

	# Handbrake drift + recovery.
	await _spawn()
	await _drive(2.0, 1.0, 0.0)
	var peak: float = 0.0
	for i in 30:
		await _drive(1.0 / 60.0, 1.0, 1.0, 0.0, 1.0)
		peak = maxf(peak, car.state.drift)
	await _drive(1.5, 0.6, 0.0)
	_check("handbrake drifts", peak > 0.4 and peak > grip_drift, "peak=%.2f (normal turn %.2f)" % [peak, grip_drift])
	_check("drift recovers", car.state.drift < 0.15, "drift after release=%.2f" % car.state.drift)

	# Wall: drive straight at the barrier.
	off_track_events = 0
	collisions = 0
	await _spawn(PI / 2.0)
	await _drive(3.0, 1.0, 0.0)
	var local: Vector2 = track.to_local(car.global_position)
	var dist: float = track.geometry.distance_from_centerline(local)
	var wall: float = track.geometry.road_width * 0.5 + track.wall_offset
	_check("off-track detected", off_track_events >= 1 and car.is_off_track, "events=%d" % off_track_events)
	_check("wall blocks car", collisions > 0 and dist < wall, "dist=%.0f wall=%.0f hits=%d" % [dist, wall, collisions])

	# Full lap with a test-only pursuit driver (exercises the external control interface).
	await _spawn()
	var geo: TrackGeometry = track.geometry
	var n: int = geo.point_count()
	var idx: int = -1
	var travelled: int = 0
	var last: int = geo.find_closest_segment(track.to_local(car.global_position))
	var wall_hits_before: int = collisions
	var t_lap: float = 0.0
	while travelled < n and t_lap < 90.0:
		var lp: Vector2 = track.to_local(car.global_position)
		idx = geo.find_closest_segment(lp, last)
		travelled += posmod(idx - last, n) if posmod(idx - last, n) < n / 2 else 0
		last = idx
		var look: int = (idx + 6 + int(car.get_speed() / 60.0)) % n
		var target: Vector2 = track.to_global(geo.centerline[look])
		var ang: float = car.global_transform.x.angle_to(target - car.global_position)
		var bend: float = 0.0
		for k in range(1, 30):
			bend = maxf(bend, absf(geo.curvature[(idx + k) % n]))
		var wanted: float = clampf(sqrt(car.physics.max_lateral_acceleration * 0.8 / maxf(bend, 0.0005)), 120.0, 900.0)
		var thr: float = 1.0 if car.get_speed() < wanted else -0.6
		car.set_controls(thr, clampf(ang * 2.5, -1.0, 1.0), 0.0, 0.0)
		await get_tree().physics_frame
		t_lap += 1.0 / Engine.physics_ticks_per_second
	_check("full lap driven", travelled >= n, "%.1fs, wall hits %d" % [t_lap, collisions - wall_hits_before])

	print("RESULT: %s (%d failures)" % ["OK" if failures == 0 else "FAILED", failures])
	get_tree().quit(1 if failures else 0)
