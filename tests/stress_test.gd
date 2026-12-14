extends Node2D
## Stress / performance benchmark. Prints a table you can paste into
## PERFORMANCE_REPORT.md. Usage:
##   godot --headless --path . res://tests/stress_test.tscn -- --cars=10,50,100,250,500,1000,2500,5000 [--gdscript-backend]
## Measures per configuration: ms per physics tick (all cars), speed vs real
## time, per-component cost (native micro-benchmark), memory, and the time
## for one full generation at maximum speed.

func _ready() -> void:
	var counts := PackedInt32Array([10, 50, 100, 250, 500, 1000])
	var gd: bool = "--gdscript-backend" in OS.get_cmdline_user_args()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cars="):
			counts = PackedInt32Array(Array(a.trim_prefix("--cars=").split(",")).map(func(x: String) -> int: return int(x)))
	var track: Track = (load("res://scenes/track/track.tscn") as PackedScene).instantiate()
	add_child(track)
	await get_tree().process_frame
	var sizes := PackedInt32Array([11, 12, 8, 4])
	print("Backend: %s | CPU threads: %d | %s" % ["GDScript nodes" if gd else "native C++", OS.get_processor_count(), OS.get_processor_name()])
	print("| cars | ms/tick | x real time | gen time (s) | sim s/gen | mem MB |")
	print("|---:|---:|---:|---:|---:|---:|")
	for n in counts:
		var session := GenerationManager.new()
		session.track = track
		session.verbose = false
		add_child(session)
		var cfg := TrainingConfig.new()
		cfg.population_size = n
		cfg.max_generations = 0
		cfg.checkpoint_interval = 0
		cfg.tournament_size = mini(3, n)
		session.set_speed(1000.0 if not gd else 50.0)
		var t0: int = Time.get_ticks_usec()
		session.start_session(cfg, "stress %d" % n)
		var start_ticks: float = session.training_seconds
		while session.history.size() < 1:
			await get_tree().physics_frame
		var real_s: float = (Time.get_ticks_usec() - t0) / 1e6
		var sim_s: float = session.history[0].training_seconds
		var ms_tick: float = real_s * 1000.0 / maxf(sim_s * 60.0, 1.0)
		var mem: float = Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
		print("| %d | %.3f | %.1f | %.2f | %.1f | %.0f |" % [n, ms_tick, sim_s / real_s, real_s, sim_s, mem])
		var exp_id: String = session.experiment.id
		session.stop()
		if session.backend is NativeBackend and n == counts[-1]:
			var b: PackedFloat32Array = (session.backend as NativeBackend).benchmark(5000)
			print("\nPer car per tick, single thread: physics+collision+track %.2f us | 9 sensor rays %.2f us | neural net %.2f us" % [b[0], b[1], b[2]])
		session.backend.shutdown()
		session.queue_free()
		ExperimentStore.delete_experiment(exp_id)
		await get_tree().process_frame
	get_tree().quit()
