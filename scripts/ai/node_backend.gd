class_name NodeBackend
extends SimBackend
## Reference/fallback backend: real Car nodes with CharacterBody2D physics,
## CarSensors ray queries and AIController networks, scored by FitnessEvaluator.
## Stepping is done by the engine's physics loop (speed = Engine.time_scale).

var population: PopulationManager
var evaluators: Array[FitnessEvaluator] = []
var _params: Dictionary = {}


func _init(parent: Node2D) -> void:
	population = PopulationManager.new()
	population.name = "Population"
	parent.add_child(population)
	population.car_collided.connect(_on_collided)


func backend_name() -> String:
	return "GDScript nodes"


func setup(size: int, sizes: PackedInt32Array, p_track: Track, params: Dictionary) -> void:
	population_size = size
	layer_sizes = sizes
	track = p_track
	_params = params
	population.clear()
	population.population_size = size
	population.hidden_layers = sizes.slice(1, sizes.size() - 1)
	population.sensor_update_interval = int(params.get("sensor_interval", 1))
	population.decision_interval = int(params.get("decision_interval", 1))
	population.build(func() -> int: return 0)


func set_params(params: Dictionary) -> void:
	_params.merge(params, true)


func load_genomes(genomes: Array[PackedFloat32Array]) -> void:
	population.apply_genomes(genomes)


func reset(count: int) -> void:
	population.reset_all(track.get_start_transform(), count)
	evaluators.clear()
	for i in population_size:
		var ev := FitnessEvaluator.new()
		ev.time_limit = _params.get("time_limit", 60.0)
		ev.stuck_time = _params.get("stuck_time", 3.0)
		ev.stuck_min_progress = _params.get("stuck_min_progress", 60.0)
		ev.crash_impact = _params.get("crash_impact", 150.0)
		ev.off_track_limit = _params.get("off_track_limit", 1.5)
		ev.wrong_way_limit = _params.get("wrong_way_limit", 250.0)
		ev.begin(population.cars[i], track)
		if i >= count:
			ev.status = 7
		evaluators.append(ev)


## Called once per engine physics tick (after cars moved).
func step(dt: float, _ticks: int) -> int:
	var alive: int = 0
	for i in evaluators.size():
		var ev: FitnessEvaluator = evaluators[i]
		if ev.status != FitnessEvaluator.Status.RUNNING:
			continue
		if ev.update(dt):
			alive += 1
		else:
			population.set_car_active(i, false)
	return alive


func progress_array() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for ev in evaluators:
		out.append(ev.max_progress)
	return out


func statuses() -> PackedInt32Array:
	var out := PackedInt32Array()
	for ev in evaluators:
		out.append(ev.status)
	return out


func result(i: int) -> Dictionary:
	var r: Dictionary = evaluators[i].to_result()
	var car: Car = population.cars[i]
	r.position = car.global_position
	r.rotation = car.global_rotation
	r.speed = car.get_speed()
	r.forward_speed = car.state.forward_speed
	r.lateral_speed = car.state.lateral_speed
	r.drift = car.state.drift
	r.steering = car.controls.steering
	r.throttle = car.controls.throttle
	r.brake = car.controls.brake
	r.handbrake = car.controls.handbrake
	r.off_track = car.is_off_track
	return r


func sensors(i: int) -> PackedFloat32Array:
	return population.cars[i].get_sensor_readings()


func outputs(i: int) -> PackedFloat32Array:
	return population.controllers[i].outputs


func car_position(i: int) -> Vector2:
	return population.cars[i].global_position


func car_rotation(i: int) -> float:
	return population.cars[i].global_rotation


func set_visible(on: bool) -> void:
	population.visible = on


func set_debug(show_sensors: bool, vectors: bool) -> void:
	for c in population.cars:
		c.sensors.debug_visible = show_sensors
		c.debug_draw = vectors


func shutdown() -> void:
	population.queue_free()


func _on_collided(index: int, impact: float) -> void:
	if index < evaluators.size() and evaluators[index].is_running():
		evaluators[index].on_collision(impact)
		if not evaluators[index].is_running():
			population.set_car_active(index, false)
		car_collided.emit(index, impact)
