extends Node2D
## Run: godot --headless --path . res://tests/native_test.tscn
var failures: int = 0

func _check(name: String, ok: bool, info: String = "") -> void:
	print(("PASS " if ok else "FAIL ") + name + "  " + info)
	if not ok:
		failures += 1

func _ready() -> void:
	_check("SimCore class registered", NativeBackend.is_available())
	if not NativeBackend.is_available():
		get_tree().quit(1)
		return
	var track: Track = (load("res://scenes/track/track.tscn") as PackedScene).instantiate()
	add_child(track)
	var sizes := PackedInt32Array([11, 12, 8, 4])
	var params: Dictionary = SimBackend.physics_params(CarPhysics.new())
	params.merge({"time_limit": 60.0}, true)
	var nb := NativeBackend.new(self)
	nb.setup(4, sizes, track, params)
	# Parity: constant-output network (zero weights, biases -> throttle 1, steer 0).
	var net := NeuralNetwork.create(sizes, NeuralLayer.Activation.TANH, NeuralLayer.Activation.TANH, -1)
	net.layers[-1].biases = PackedFloat32Array([0.0, 20.0, -20.0, -20.0])
	var g: Array[PackedFloat32Array] = [net.get_parameters(), net.get_parameters(), net.get_parameters(), net.get_parameters()]
	nb.load_genomes(g)
	nb.reset(1)
	for k in 60:
		nb.step(1.0 / 60.0, 1)
	var cp := CarPhysics.new()
	var st := CarPhysics.State.new()
	st.rotation = track.get_start_transform().get_rotation()
	var ctl := CarPhysics.Controls.new()
	ctl.set_values(1.0, 0.0, 0.0, 0.0)
	for k in 60:
		cp.step(st, ctl, 1.0, 1.0, 1.0 / 60.0)
	var r: Dictionary = nb.result(0)
	_check("physics parity (1 s full throttle)", absf(r.speed - st.velocity.length()) < 2.0, "native %.2f vs gdscript %.2f px/s" % [r.speed, st.velocity.length()])
	_check("sensors normalized", nb.sensors(0).size() == 9, str(nb.sensors(0)))
	# Wall: drive into barrier sideways; must not tunnel.
	var xf: Transform2D = track.get_start_transform()
	nb.core.reset(xf.origin, xf.get_rotation() + PI / 2.0, 1)
	var hit_status: int = 0
	for k in 300:
		nb.step(1.0 / 60.0, 1)
	r = nb.result(0)
	var dist: float = track.geometry.distance_from_centerline(track.to_local(r.position))
	_check("wall stops car (no tunneling)", dist < track.geometry.road_width * 0.5 + track.wall_offset, "dist %.0f status %s crashes %d scrapes %d" % [dist, FitnessEvaluator.STATUS_NAMES[r.status], r.crashes, r.scrapes])
	var b: PackedFloat32Array = nb.benchmark(5000)
	print("  per car-tick (1 thread): physics+collision %.2f us, 9 rays %.2f us, NN %.2f us" % [b[0], b[1], b[2]])
	nb.shutdown()
	# Throughput.
	for n in [100, 1000, 5000]:
		var big := NativeBackend.new(self)
		big.setup(n, sizes, track, params)
		var genomes: Array[PackedFloat32Array] = []
		for i in n:
			genomes.append(NeuralNetwork.create(sizes, NeuralLayer.Activation.TANH, NeuralLayer.Activation.TANH, i).get_parameters())
		big.load_genomes(genomes)
		big.reset(n)
		var t0: int = Time.get_ticks_usec()
		var ticks: int = 120
		var alive: int = big.step(1.0 / 60.0, ticks)
		var ms: float = (Time.get_ticks_usec() - t0) / 1000.0
		print("  %5d cars: %d ticks in %.1f ms = %.3f ms/tick (%.0fx real time), alive %d" % [n, ticks, ms, ms / ticks, (ticks / 60.0) / (ms / 1000.0), alive])
		big.shutdown()
	print("RESULT: %s (%d failures)" % ["OK" if failures == 0 else "FAILED", failures])
	get_tree().quit(1 if failures else 0)
