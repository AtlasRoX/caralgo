extends Node2D
## Headless neural network checks. Run: godot --headless --path . res://tests/nn_test.tscn

var failures: int = 0


func _ready() -> void:
	_run.call_deferred()


func _check(name: String, ok: bool, info: String = "") -> void:
	print(("PASS " if ok else "FAIL ") + name + "  " + info)
	if not ok:
		failures += 1


func _run() -> void:
	# Forward pass vs hand calculation: 2 -> 2 (tanh) -> 1 (linear).
	var net := NeuralNetwork.create(PackedInt32Array([2, 2, 1]), NeuralLayer.Activation.TANH, NeuralLayer.Activation.LINEAR, -1)
	net.set_weights(0, PackedFloat32Array([0.5, -1.0, 2.0, 0.25]))
	net.set_biases(0, PackedFloat32Array([0.1, -0.2]))
	net.set_weights(1, PackedFloat32Array([1.5, -0.5]))
	net.set_biases(1, PackedFloat32Array([0.3]))
	var out: float = net.forward(PackedFloat32Array([0.8, -0.4]))[0]
	var h0: float = tanh(0.5 * 0.8 - 1.0 * -0.4 + 0.1)
	var h1: float = tanh(2.0 * 0.8 + 0.25 * -0.4 - 0.2)
	var expect: float = 1.5 * h0 - 0.5 * h1 + 0.3
	_check("forward matches hand calc", absf(out - expect) < 1e-5, "%.6f vs %.6f" % [out, expect])
	var sig := NeuralNetwork.create(PackedInt32Array([1, 1]), NeuralLayer.Activation.TANH, NeuralLayer.Activation.SIGMOID, -1)
	sig.set_weights(0, PackedFloat32Array([1.0]))
	_check("sigmoid activation", absf(sig.forward(PackedFloat32Array([0.0]))[0] - 0.5) < 1e-6)

	# Architecture / parameter count.
	var a := NeuralNetwork.create(PackedInt32Array([11, 12, 8, 4]), NeuralLayer.Activation.TANH, NeuralLayer.Activation.TANH, 42)
	var expected_params: int = 11 * 12 + 12 + 12 * 8 + 8 + 8 * 4 + 4
	_check("configurable architecture", a.get_layer_sizes() == PackedInt32Array([11, 12, 8, 4]) and a.parameter_count() == expected_params, a.describe())
	var deep := NeuralNetwork.create(PackedInt32Array([5, 16, 16, 16, 3]), NeuralLayer.Activation.RELU, NeuralLayer.Activation.TANH, 1)
	_check("arbitrary depth", deep.forward(PackedFloat32Array([1, 0, 1, 0, 1])).size() == 3, deep.describe())

	# Seeds.
	var b := NeuralNetwork.create(PackedInt32Array([11, 12, 8, 4]), NeuralLayer.Activation.TANH, NeuralLayer.Activation.TANH, 42)
	var c := NeuralNetwork.create(PackedInt32Array([11, 12, 8, 4]), NeuralLayer.Activation.TANH, NeuralLayer.Activation.TANH, 43)
	_check("same seed reproducible", a.get_parameters() == b.get_parameters())
	_check("different seed differs", a.get_parameters() != c.get_parameters())
	var bounded: bool = true
	for l in a.layers:
		var lim: float = sqrt(6.0 / float(l.input_size + l.output_size)) + 1e-6
		for v in l.weights:
			bounded = bounded and absf(v) <= lim
		for v in l.biases:
			bounded = bounded and absf(v) <= 0.1 + 1e-6
	_check("init bounded (Xavier per layer)", bounded)

	# Determinism + valid output range over random inputs.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var inp := PackedFloat32Array()
	inp.resize(11)
	var in_range: bool = true
	var deterministic: bool = true
	for t in 200:
		for i in 11:
			inp[i] = rng.randf_range(-1.0, 1.0)
		var o1: PackedFloat32Array = a.forward(inp).duplicate()
		var o2: PackedFloat32Array = b.forward(inp)
		deterministic = deterministic and o1 == o2
		for v in o1:
			in_range = in_range and v >= -1.0 and v <= 1.0
	_check("deterministic forward", deterministic)
	_check("outputs within tanh range", in_range)

	# Get/set parameters, clone independence, serialization.
	var p: PackedFloat32Array = a.get_parameters()
	var z := NeuralNetwork.create(a.get_layer_sizes(), NeuralLayer.Activation.TANH, NeuralLayer.Activation.TANH, -1)
	z.set_parameters(p)
	_check("set_parameters round trip", z.get_parameters() == p)
	var cl: NeuralNetwork = a.clone()
	var mutated: PackedFloat32Array = cl.get_parameters()
	mutated[0] += 1.0
	cl.set_parameters(mutated)
	cl.layers[1].weights[0] = 99.0
	_check("clone is deep", a.get_parameters() == p and cl.get_parameters() != p)
	var w: PackedFloat32Array = a.get_weights(0)
	w[0] = 123.0
	_check("get_weights returns copy", a.get_weights(0)[0] != 123.0)
	var restored: NeuralNetwork = NeuralNetwork.from_json(a.to_json())
	_check("JSON round trip", restored.get_parameters() == p and restored.get_layer_sizes() == a.get_layer_sizes() and restored.forward(inp) == a.forward(inp))
	var path := "user://nn_test.json"
	a.save(path)
	var loaded: NeuralNetwork = NeuralNetwork.load_from(path)
	_check("save/load file", loaded != null and loaded.get_parameters() == p)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	# Perf: forward pass cost.
	var t0: int = Time.get_ticks_usec()
	for t in 2000:
		a.forward(inp)
	var us: float = (Time.get_ticks_usec() - t0) / 2000.0
	_check("forward < 50 us", us < 50.0, "%.1f us/forward (%d params)" % [us, a.parameter_count()])

	await _cars_test()
	print("RESULT: %s (%d failures)" % ["OK" if failures == 0 else "FAILED", failures])
	get_tree().quit(1 if failures else 0)


func _cars_test() -> void:
	var track: Track = (load("res://scenes/track/track.tscn") as PackedScene).instantiate()
	add_child(track)
	var car_scene: PackedScene = load("res://scenes/car/car.tscn")
	var cars: Array[Car] = []
	var ais: Array[AIController] = []
	var g: TrackGeometry = track.geometry
	for k in 20:
		var car: Car = car_scene.instantiate()
		add_child(car)
		var idx: int = (g.start_index + k * 15) % g.point_count()
		car.reset_to(Transform2D(g.tangents[idx].angle(), g.centerline[idx]))
		var ai := AIController.new()
		ai.car = car
		ai.rng_seed = 1000 + k
		add_child(ai)
		ai.activate()
		cars.append(car)
		ais.append(ai)
	var kb := KeyboardCarController.new()
	kb.car = cars[0]
	add_child(kb)
	var starts: Array[Vector2] = []
	for car in cars:
		starts.append(car.global_position)
	for f in 120:
		await get_tree().physics_frame
	var moved: int = 0
	var valid: bool = true
	var controls_match: bool = true
	for k in cars.size():
		var car: Car = cars[k]
		var ai: AIController = ais[k]
		if car.global_position.distance_to(starts[k]) > 5.0:
			moved += 1
		var c: CarPhysics.Controls = car.controls
		valid = valid and c.throttle >= 0.0 and c.throttle <= 1.0 and absf(c.steering) <= 1.0 and c.brake >= 0.0 and c.brake <= 1.0 and c.handbrake >= 0.0 and c.handbrake <= 1.0
		controls_match = controls_match and is_equal_approx(c.throttle, ai.throttle) and is_equal_approx(c.steering, ai.steering)
	# Mechanical check: zero weights, output biases = full throttle, no brake.
	var fixed: NeuralNetwork = ais[1].network.clone()
	for l in fixed.layers:
		l.weights.fill(0.0)
		l.biases.fill(0.0)
	fixed.layers[-1].biases = PackedFloat32Array([0.0, 5.0, -5.0, -5.0])
	var c1: Car = cars[1]
	c1.reset_to(Transform2D(g.tangents[g.start_index].angle(), g.centerline[g.start_index]))
	ais[1].set_network(fixed)
	var p0: Vector2 = c1.global_position
	for f in 60:
		await get_tree().physics_frame
	_check("network outputs drive car physics", c1.state.forward_speed > 200.0 and c1.global_position.distance_to(p0) > 100.0, "v=%.0f" % c1.state.forward_speed)
	_check("net reads %d inputs (9 sensors + 2 state)" % ais[0].inputs.size(), ais[0].network.input_size() == 11 and ais[0].inputs[9] != 0.0)
	_check("4 valid controls reach car", valid and controls_match)
	_check("random AI nets move cars", moved >= cars.size() / 2, "%d/%d moved" % [moved, cars.size()])
	_check("independent networks", ais[0].network.get_parameters() != ais[1].network.get_parameters() and ais[0].network != ais[1].network)
	_check("keyboard locked out while AI active", not kb.is_active() and cars[0].active_controller == ais[0])
	kb.activate()
	await get_tree().physics_frame
	_check("switch to keyboard stops AI", not ais[0].is_active() and cars[0].controls.throttle == 0.0)
