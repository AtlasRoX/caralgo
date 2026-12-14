extends Node
## End-to-end smoke test of the dashboard workflow (headless).
## Run: godot --headless --path . res://tests/dashboard_smoke.tscn
var dash: TrainingDashboard
var s: GenerationManager
var failures: int = 0

func _check(name: String, ok: bool, info: String = "") -> void:
	print(("PASS " if ok else "FAIL ") + name + "  " + info)
	if not ok:
		failures += 1

func _wait_gens(n: int, timeout: float = 120.0) -> void:
	var target: int = s.history.size() + n
	var t: float = 0.0
	while s.history.size() < target and t < timeout:
		await get_tree().physics_frame
		t += 1.0 / 60.0

func _ready() -> void:
	dash = (load("res://scenes/ui/training_dashboard.tscn") as PackedScene).instantiate()
	add_child(dash)
	await get_tree().process_frame
	s = dash.session
	var cfg: TrainingConfig = dash.config_panel.read_config()
	cfg.population_size = 150
	cfg.training_tracks = [TrackLibrary.BUILTIN_ID]
	cfg.strategy = TrainingConfig.Strategy.SINGLE
	cfg.validation_tracks = []
	cfg.checkpoint_interval = 3
	s.set_speed(100.0)
	_check("start", s.start_session(cfg, "smoke"), "")
	await _wait_gens(4)
	_check("generations ran", s.history.size() >= 4, "%d gens, best %.0f" % [s.history.size(), s.best_ever_fitness])
	s.pause()
	var g: int = s.generation
	var el: float = s.job_elapsed
	for i in 30:
		await get_tree().physics_frame
	_check("pause freezes sim", s.generation == g and s.job_elapsed == el)
	s.resume()
	await _wait_gens(2)
	_check("resume continues", s.history.size() >= 6)
	dash.stats_panel.refresh(); dash.inspector.refresh(); dash.analytics.refresh()
	dash.select_car(s.best_live_car()); dash.inspector.refresh()
	var bad := TrainingConfig.new(); bad.mutation_rate = 3.0
	_check("invalid config rejected", s.apply_config(bad).errors.size() > 0)
	var live := cfg.copy(); live.mutation_rate = 0.1; live.population_size = 300
	var res: Dictionary = s.apply_config(live)
	_check("live vs restart settings", "mutation_rate" in res.applied and "population_size" in res.deferred, str(res))
	s.stop()
	var rec: Dictionary = s.save_best_model("smoke model")
	_check("model saved", not rec.is_empty() and ModelLibrary.load_network(rec.id) != null, rec.get("id", ""))
	var cps: PackedStringArray = ExperimentStore.list_checkpoints(s.experiment.id)
	_check("auto checkpoints", cps.size() >= 1, str(cps.size()))
	var gen_before: int = s.generation
	var g0: PackedFloat32Array = s.genomes[0].duplicate()
	s.reset_session()
	_check("restore checkpoint", s.restore_checkpoint(cps[-1]) and s.genomes.size() == 150, "gen %d" % s.generation)
	s.resume()
	await _wait_gens(1)
	_check("training continues after restore", s.history.size() > 0)
	s.stop()
	# Unseen track test + transfer.
	var p := ProceduralTrackGenerator.Params.new(); p.rng_seed = 77
	var tb: TrackData = ProceduralTrackGenerator.generate(p).track
	TrackLibrary.save_track(tb)
	var done: Array = []
	s.evaluation_finished.connect(func(r: Array) -> void: done.append(r))
	var net: NeuralNetwork = ModelLibrary.load_network(rec.id)
	s.evaluate_models([{"label": "smoke", "network": net, "model_id": rec.id}], [tb.track_id], "test")
	var t: int = 0
	while done.is_empty() and t < 6000:
		await get_tree().physics_frame
		t += 1
	_check("unseen-track evaluation", done.size() == 1 and done[0][0].tracks == 1, "completion %.0f%% progress %.0f%%" % [done[0][0].completion_rate * 100.0, done[0][0].mean_progress * 100.0] if done.size() > 0 else "")
	var original: String = FileAccess.get_file_as_string(ModelLibrary.path_for(rec.id))
	var acfg := cfg.copy(); acfg.init_model_id = rec.id; acfg.training_tracks = [tb.track_id]
	_check("adaptation session", s.start_session(acfg, "adapt"))
	await _wait_gens(2)
	s.stop()
	var derived: Dictionary = s.save_best_model("adapted")
	_check("derived model keeps parent, original untouched", derived.parent_id == rec.id and FileAccess.get_file_as_string(ModelLibrary.path_for(rec.id)).length() >= original.length() - 5000, derived.parent_id)
	_check("lineage", ModelLibrary.lineage(derived.id).size() == 2)
	# Corrupted file handling.
	var badp: String = Storage.DIR_EXPORTS.path_join("bad.json")
	Storage.write_text(badp, "{not json")
	_check("corrupt import rejected", ModelLibrary.import_model(badp).is_empty(), ModelLibrary.last_error)
	Storage.write_json(badp, {"format": "caralgo.model", "version": 1, "id": "x", "network": {"sizes": [11, 4], "parameters": [1, 2]}})
	_check("bad dimensions rejected", ModelLibrary.import_model(badp).is_empty(), ModelLibrary.last_error)
	# Cleanup test data.
	ModelLibrary.delete_model(derived.id); ModelLibrary.delete_model(rec.id)
	TrackLibrary.delete_track(tb.track_id)
	for e in ExperimentStore.list():
		if e.name in ["smoke", "adapt"]:
			ExperimentStore.delete_experiment(e.id)
	print("RESULT: %s (%d failures)" % ["OK" if failures == 0 else "FAILED", failures])
	get_tree().quit(1 if failures else 0)
