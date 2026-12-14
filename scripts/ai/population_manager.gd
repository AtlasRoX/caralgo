class_name PopulationManager
extends Node2D
## Spawns and owns the AI cars and their controllers. Knows nothing about
## fitness or genetics: it only builds cars, loads genomes and toggles cars.

@export var population_size: int = 100
@export var car_scene: PackedScene = preload("res://scenes/car/car.tscn")
@export var hidden_layers: PackedInt32Array = PackedInt32Array([12, 8])
## Sensors see walls only while training (cars don't collide with each other).
@export_flags_2d_physics var sensor_mask: int = 1
@export_range(1, 10) var sensor_update_interval: int = 1
@export var skid_marks: bool = false
## AI decisions every N physics ticks (cheaper for huge populations).
@export_range(1, 10) var decision_interval: int = 1
@export_range(0.0, 1.0) var inactive_alpha: float = 0.25

signal car_collided(index: int, impact: float)

var cars: Array[Car] = []
var controllers: Array[AIController] = []


## Create cars once; reuse them every generation (no per-generation allocation).
## seed_provider: Callable() -> int, used for each initial network.
func build(seed_provider: Callable) -> void:
	for i in population_size:
		var car: Car = car_scene.instantiate()
		car.name = "Car%03d" % i
		car.body_color = Color.from_hsv(float(i) / population_size, 0.75, 0.95)
		add_child(car)
		car.sensors.collision_mask = sensor_mask
		car.sensors.update_interval = sensor_update_interval
		if not skid_marks:
			var skid: Node = car.get_node_or_null("SkidMarks")
			if skid:
				skid.queue_free()
		var ai := AIController.new()
		ai.name = "AI%03d" % i
		ai.car = car
		ai.hidden_layers = hidden_layers
		ai.rng_seed = seed_provider.call()
		ai.decision_interval = decision_interval
		add_child(ai)
		ai.activate()
		car.collided.connect(func(impact: float) -> void: car_collided.emit(i, impact))
		cars.append(car)
		controllers.append(ai)


## Free all cars (e.g. population size change). Call build() again after.
func clear() -> void:
	for c in cars:
		c.queue_free()
	for a in controllers:
		a.queue_free()
	cars.clear()
	controllers.clear()


func get_layer_sizes() -> PackedInt32Array:
	return controllers[0].network.get_layer_sizes() if controllers.size() > 0 else PackedInt32Array()


func get_genomes() -> Array[PackedFloat32Array]:
	var out: Array[PackedFloat32Array] = []
	for ai in controllers:
		out.append(ai.network.get_parameters())
	return out


## Loads genomes into the first genomes.size() cars.
func apply_genomes(genomes: Array[PackedFloat32Array]) -> void:
	assert(genomes.size() <= controllers.size(), "More genomes than cars.")
	for i in genomes.size():
		controllers[i].network.set_parameters(genomes[i])


## Resets the first `count` cars (all if -1) at xform; the rest are parked.
func reset_all(xform: Transform2D, count: int = -1) -> void:
	if count < 0:
		count = cars.size()
	for i in cars.size():
		cars[i].reset_to(xform)
		set_car_active(i, i < count)
		cars[i].visible = i < count


## Stop or resume one car: physics, sensors and its network all pause.
func set_car_active(index: int, active: bool) -> void:
	var car: Car = cars[index]
	car.set_physics_process(active)
	car.sensors.set_physics_process(active)
	controllers[index].set_physics_process(active)
	car.modulate.a = 1.0 if active else inactive_alpha
	if not active:
		car.velocity = Vector2.ZERO
		car.state.velocity = Vector2.ZERO
		car.set_controls(0.0, 0.0, 0.0, 0.0)


func highlight(index: int, on: bool) -> void:
	cars[index].z_index = 10 if on else 0
