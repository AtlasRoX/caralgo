class_name GenerationManager
extends Node2D
## Training session: generations, multi-track trials, validation, model
## evaluation, checkpoints, statistics. UI talks to this node through its
## signals and public methods only.
##
## Simulation speed: the native backend runs N fixed 1/60 s ticks per physics
## frame (batched stepping), so speed changes never change dt. The GDScript
## backend falls back to Engine.time_scale (dt still fixed, more physics steps
## per frame, capped by Engine.max_physics_steps_per_frame).
##
## Determinism: GA, initial networks and track choice come from seeded RNGs;
## cars do not interact; every trial starts from the same pose. Native results
## are bit-identical for the same seed on the same machine/build regardless of
## sim speed or thread count. GDScript-backend runs depend on Godot physics and
## frame pacing, so use --fixed-fps 60 for repeatable headless runs.

enum State { IDLE, RUNNING, PAUSED, STOPPED, EVALUATING }
const STATE_NAMES: Array[String] = ["Idle", "Running", "Paused", "Stopped", "Evaluating"]
const SPEEDS: Array[float] = [0.5, 1.0, 2.0, 5.0, 10.0, 25.0, 50.0, 100.0]
const DT := 1.0 / 60.0

signal state_changed(state: int)
signal generation_started(generation: int, track_names: Array)
signal trial_started(kind: String, track_name: String, index: int, total: int)
signal generation_finished(stats: Dictionary)
signal car_event(index: int, status: int)
signal log_event(kind: String, text: String)
signal validation_finished(summary: Dictionary)
signal evaluation_finished(results: Array)
signal speed_changed(speed: float)

@export var track: Track
@export var autostart: bool = false
@export var verbose: bool = true

var config := TrainingConfig.new()
var backend: SimBackend
var ga := GeneticAlgorithm.new()
var state: int = State.IDLE
var sim_speed: float = 1.0
var generation: int = 0
var experiment: Dictionary = {}
var history: Array[Dictionary] = []
var genomes: Array[PackedFloat32Array] = []
var origins := PackedInt32Array()
var last_fitness := PackedFloat32Array()
var best_ever_fitness: float = 0.0
var best_ever_genome := PackedFloat32Array()
var best_ever_generation: int = 0
var record_lap_time: float = -1.0
var training_seconds: float = 0.0 ## Simulated seconds spent training.
var wall_seconds: float = 0.0 ## Real seconds while running.
var progressive_level: int = 1
var layer_sizes := PackedInt32Array()

var current_track_name: String = ""
var job_kind: String = ""
var job_elapsed: float = 0.0
var job_time_limit: float = 60.0
var job_count: int = 0
var alive: int = 0

var _jobs: Array[Dictionary] = []
var _job: Dictionary = {}
var _train_results: Array = [] ## [track_index][car] -> result dict
var _train_tracks: Array = [] ## [{id, name, time_limit}]
var _eval_results: Array = []
var _prev_status := PackedInt32Array()
var _tick_accum: float = 0.0
var _track_rng := RandomNumberGenerator.new()
var _backend_key: String = ""
var _max_speed: float = 900.0


func _ready() -> void:
	process_physics_priority = 10
	Storage.ensure_dirs()
	Engine.physics_jitter_fix = 0.0
	if autostart:
		var cfg := TrainingConfig.new()
		var gens: int = 0
		for arg in OS.get_cmdline_user_args():
			var kv: PackedStringArray = arg.trim_prefix("--").split("=")
			if kv.size() != 2:
				continue
			match kv[0]:
				"generations": gens = int(kv[1])
				"seed": cfg.seed = int(kv[1])
				"population": cfg.population_size = int(kv[1])
				"tracks": cfg.training_tracks = Array(kv[1].split(","))
				"validation": cfg.validation_tracks = Array(kv[1].split(","))
				"strategy": cfg.strategy = int(kv[1])
				"speed": set_speed(float(kv[1]))
				"model": cfg.init_model_id = kv[1]
		cfg.max_generations = gens
		if cfg.strategy == TrainingConfig.Strategy.SINGLE and cfg.training_tracks.size() > 1:
			cfg.strategy = TrainingConfig.Strategy.FIXED_MULTI
		if not Array(OS.get_cmdline_user_args()).any(func(a: String) -> bool: return a.begins_with("--speed")):
			set_speed(100.0)
		start_session.call_deferred(cfg, "CLI run")


# ============================================================ public API ====

func start_session(cfg: TrainingConfig, exp_name: String = "") -> bool:
	var errors: Array[String] = cfg.validate()
	if not errors.is_empty():
		_log("error", "Config invalid: " + "; ".join(errors))
		return false
	_abort_jobs()
	config = cfg.copy()
	layer_sizes = PackedInt32Array([9 + AIController.STATE_INPUTS])
	layer_sizes.append_array(config.hidden_layers)
	layer_sizes.append(AIController.OUTPUT_COUNT)
	_configure_ga()
	ga.set_seed(config.seed)
	_track_rng.seed = config.seed + 7919
	history.clear()
	generation = 0
	best_ever_fitness = 0.0
	best_ever_genome = PackedFloat32Array()
	record_lap_time = -1.0
	training_seconds = 0.0
	wall_seconds = 0.0
	progressive_level = 1
	# Initial population: random, or derived from a saved model (transfer).
	genomes.clear()
	var init_net: NeuralNetwork = null
	if config.init_model_id != "":
		init_net = ModelLibrary.load_network(config.init_model_id)
		if init_net == null:
			_log("error", "Cannot load model %s: %s" % [config.init_model_id, ModelLibrary.last_error])
			return false
		if init_net.get_layer_sizes() != layer_sizes:
			layer_sizes = init_net.get_layer_sizes()
			_log("info", "Using model architecture %s." % init_net.describe())
	for i in config.population_size:
		if init_net:
			var g: PackedFloat32Array = init_net.get_parameters()
			if i > 0:
				ga.mutate(g)
			genomes.append(g)
		else:
			genomes.append(_random_genome())
	origins.resize(config.population_size)
	origins.fill(1)
	experiment = ExperimentStore.new_experiment(exp_name, config.to_dict())
	experiment.parent_model_id = config.init_model_id
	ExperimentStore.create(experiment)
	_ensure_backend(config.population_size, layer_sizes)
	_set_state(State.RUNNING)
	_log("session", "Experiment '%s' started: %d cars, net %s, strategy %s, backend %s." % [
		experiment.name, config.population_size, _sizes_str(layer_sizes),
		TrainingConfig.STRATEGY_NAMES[config.strategy], backend.backend_name()])
	_begin_generation()
	return true


func pause() -> void:
	if state == State.RUNNING:
		_set_state(State.PAUSED)
		_log("state", "Training paused (generation %d)." % generation)


func resume() -> void:
	if state == State.PAUSED:
		_set_state(State.RUNNING)
		_log("state", "Training resumed.")
	elif state == State.STOPPED and not genomes.is_empty():
		_ensure_backend(genomes.size(), layer_sizes)
		_set_state(State.RUNNING)
		_log("state", "Training resumed from generation %d." % (generation + 1))
		_begin_generation()


func stop() -> void:
	if state in [State.RUNNING, State.PAUSED, State.EVALUATING]:
		var was_eval: bool = state == State.EVALUATING
		_abort_jobs()
		if not was_eval and _train_results.size() > 0:
			generation -= 1 # Unfinished generation is discarded, not scored.
		_set_state(State.STOPPED)
		_log("state", "Stopped. Completed generations: %d." % maxi(generation, 0))


func restart_generation() -> void:
	if state in [State.RUNNING, State.PAUSED] and generation > 0:
		_abort_jobs()
		generation -= 1
		_set_state(State.RUNNING)
		_log("state", "Restarting generation %d with the same networks." % (generation + 1))
		_begin_generation()


func reset_session() -> void:
	_abort_jobs()
	history.clear()
	genomes.clear()
	generation = 0
	experiment = {}
	_set_state(State.IDLE)
	_log("state", "Session reset.")


func set_speed(value: float) -> void:
	sim_speed = clampf(value, 0.1, 1000.0)
	if backend == null or not backend.supports_batch():
		Engine.time_scale = sim_speed
		Engine.max_physics_steps_per_frame = clampi(int(ceil(sim_speed * 1.25)) + 1, 8, 128)
	else:
		Engine.time_scale = 1.0
		Engine.max_physics_steps_per_frame = 8
	speed_changed.emit(sim_speed)


## Applies a new config. Live keys apply from the next generation; restart keys
## are stored and reported. Returns {applied: [], deferred: [], errors: []}.
func apply_config(cfg: TrainingConfig) -> Dictionary:
	var errors: Array[String] = cfg.validate()
	if not errors.is_empty():
		return {"applied": [], "deferred": [], "errors": errors}
	var changed: Array[String] = config.diff(cfg)
	var applied: Array[String] = []
	var deferred: Array[String] = []
	for k in changed:
		if k in TrainingConfig.RESTART_KEYS and state != State.IDLE:
			deferred.append(k)
		else:
			config.set(k, cfg.get(k))
			applied.append(k)
	_configure_ga()
	if backend:
		backend.set_params(_backend_params(_max_speed))
	if not applied.is_empty():
		_log("config", "Applied: %s." % ", ".join(applied))
	if not deferred.is_empty():
		_log("config", "Needs session reset: %s." % ", ".join(deferred))
	return {"applied": applied, "deferred": deferred, "errors": []}


## Runs saved networks on tracks without any training (testing / comparison).
## models: [{label, network: NeuralNetwork, model_id}]. Never touches the GA.
func evaluate_models(models: Array, track_ids: Array, purpose: String = "test") -> bool:
	if state in [State.RUNNING, State.PAUSED, State.EVALUATING]:
		_log("error", "Stop training before running an evaluation.")
		return false
	if models.is_empty() or track_ids.is_empty():
		_log("error", "Evaluation needs at least one model and one track.")
		return false
	_abort_jobs()
	_eval_results.clear()
	var groups: Dictionary = {}
	for i in models.size():
		var key: String = _sizes_str(models[i].network.get_layer_sizes())
		if not groups.has(key):
			groups[key] = []
		groups[key].append(i)
	for key in groups:
		var idx: Array = groups[key]
		var g: Array[PackedFloat32Array] = []
		for i in idx:
			g.append(models[i].network.get_parameters())
		for tid in track_ids:
			_jobs.append({"kind": "eval", "track_id": tid, "genomes": g, "model_index": idx,
				"sizes": models[idx[0]].network.get_layer_sizes(), "models": models, "purpose": purpose})
	_set_state(State.EVALUATING)
	_log("eval", "Evaluating %d model(s) on %d track(s) [%s]." % [models.size(), track_ids.size(), purpose])
	_start_next_job()
	return true


func save_best_model(model_name: String, description: String = "") -> Dictionary:
	if best_ever_genome.is_empty():
		_log("error", "No trained network yet.")
		return {}
	var net := NeuralNetwork.create(layer_sizes, NeuralLayer.Activation.TANH, NeuralLayer.Activation.TANH, -1)
	net.set_parameters(best_ever_genome)
	var last: Dictionary = history[-1] if history.size() > 0 else {}
	var rec: Dictionary = ModelLibrary.save_new(net, {
		"name": model_name, "description": description, "generation": best_ever_generation,
		"best_fitness": best_ever_fitness, "best_lap_time": record_lap_time,
		"completion_rate": last.get("completion_rate", 0.0), "config": config.to_dict(),
		"experiment_id": experiment.get("id", ""), "seed": config.seed,
		"parent_id": config.init_model_id, "tracks": config.training_tracks})
	if rec.is_empty():
		_log("error", "Model save failed: " + ModelLibrary.last_error)
		return {}
	if not experiment.is_empty():
		experiment.best_model_id = rec.id
		ExperimentStore.save(experiment)
	_log("model", "Saved model '%s' (%s)%s." % [rec.name, rec.id, (" derived from " + config.init_model_id) if config.init_model_id != "" else ""])
	return rec


func save_checkpoint() -> String:
	if experiment.is_empty() or genomes.is_empty():
		_log("error", "Nothing to checkpoint.")
		return ""
	var pop: Array = []
	for g in genomes:
		pop.append(Array(g))
	var cp: Dictionary = {
		"experiment_id": experiment.id, "generation": generation, "config": config.to_dict(),
		"layer_sizes": Array(layer_sizes), "population": pop, "fitness": Array(last_fitness),
		"origins": Array(origins), "ga": ga.get_state(),
		"strategy_state": {"progressive_level": progressive_level, "track_rng_seed": _track_rng.seed, "track_rng_state": str(_track_rng.state)},
		"history": history, "best_genome": Array(best_ever_genome), "best_fitness": best_ever_fitness,
		"best_generation": best_ever_generation, "record_lap_time": record_lap_time,
		"training_seconds": training_seconds,
	}
	var path: String = ExperimentStore.save_checkpoint(experiment, cp)
	if path != "":
		_log("checkpoint", "Checkpoint saved: generation %d (%d genomes)." % [generation, pop.size()])
	return path


## Restores a full checkpoint; training continues with the next generation.
func restore_checkpoint(path: String) -> bool:
	var cp: Dictionary = ExperimentStore.load_checkpoint(path)
	if cp.is_empty():
		_log("error", "Checkpoint restore failed: " + ExperimentStore.last_error)
		return false
	_abort_jobs()
	config = TrainingConfig.from_dict(cp.config)
	layer_sizes = PackedInt32Array(cp.layer_sizes)
	_configure_ga()
	ga.set_state(cp.ga)
	genomes.clear()
	for g in cp.population:
		genomes.append(PackedFloat32Array(g))
	origins = PackedInt32Array(cp.get("origins", []))
	if origins.size() != genomes.size():
		origins.resize(genomes.size())
	last_fitness = PackedFloat32Array(cp.get("fitness", []))
	generation = int(cp.generation)
	history.clear()
	for h in cp.get("history", []):
		history.append(h)
	best_ever_genome = PackedFloat32Array(cp.get("best_genome", []))
	best_ever_fitness = float(cp.get("best_fitness", 0.0))
	best_ever_generation = int(cp.get("best_generation", 0))
	record_lap_time = float(cp.get("record_lap_time", -1.0))
	training_seconds = float(cp.get("training_seconds", 0.0))
	var ss: Dictionary = cp.get("strategy_state", {})
	progressive_level = int(ss.get("progressive_level", 1))
	_track_rng.seed = int(ss.get("track_rng_seed", config.seed + 7919))
	_track_rng.state = int(str(ss.get("track_rng_state", "0")))
	experiment = ExperimentStore.load_experiment(cp.experiment_id)
	if experiment.is_empty():
		experiment = ExperimentStore.new_experiment("Restored " + str(cp.experiment_id), config.to_dict())
		experiment.history = history
		ExperimentStore.create(experiment)
	_ensure_backend(genomes.size(), layer_sizes)
	_set_state(State.STOPPED)
	_log("checkpoint", "Restored generation %d of '%s' (%d genomes). Press Resume." % [generation, experiment.name, genomes.size()])
	return true


## Live counts from the running trial: {alive, finished, eliminated, total}.
func live_counts() -> Dictionary:
	var finished: int = 0
	var running: int = 0
	if backend:
		var st: PackedInt32Array = backend.statuses()
		for i in mini(st.size(), job_count):
			if st[i] == FitnessEvaluator.Status.RUNNING:
				running += 1
			elif st[i] == FitnessEvaluator.Status.FINISHED:
				finished += 1
	return {"alive": running, "finished": finished, "eliminated": job_count - running - finished, "total": job_count}


## Index of the car with the most progress (alive preferred), or -1.
func best_live_car() -> int:
	if backend == null or job_count == 0:
		return -1
	var p: PackedFloat32Array = backend.progress_array()
	var st: PackedInt32Array = backend.statuses()
	var best: int = -1
	var best_v: float = -INF
	for i in mini(p.size(), job_count):
		var v: float = p[i] + (100000.0 if st[i] == FitnessEvaluator.Status.RUNNING else 0.0)
		if v > best_v:
			best_v = v
			best = i
	return best


func live_fitness(i: int) -> float:
	if backend == null or i < 0 or i >= job_count:
		return 0.0
	return FitnessEvaluator.score(backend.result(i), _max_speed, job_time_limit)


func origin_of(i: int) -> int:
	if _job.get("kind", "") == "train" and i < origins.size():
		return origins[i]
	return 0


# ============================================================== internals ===

func _physics_process(delta: float) -> void:
	if not (state == State.RUNNING or state == State.EVALUATING) or _job.is_empty():
		return
	var ticks: int = 1
	if backend.supports_batch():
		_tick_accum += sim_speed
		ticks = int(_tick_accum)
		_tick_accum -= ticks
		if ticks <= 0:
			return
		alive = backend.step(DT, ticks)
	else:
		alive = backend.step(delta, 1)
	var sim_dt: float = DT * ticks
	job_elapsed += sim_dt
	if job_kind == "train":
		training_seconds += sim_dt
		wall_seconds += delta / maxf(Engine.time_scale, 0.001)
	_emit_car_events()
	if alive == 0 or job_elapsed > job_time_limit + 1.0:
		_finish_job()


func _emit_car_events() -> void:
	var st: PackedInt32Array = backend.statuses()
	for i in mini(st.size(), job_count):
		if st[i] != _prev_status[i]:
			_prev_status[i] = st[i]
			car_event.emit(i, st[i])


func _begin_generation() -> void:
	if state != State.RUNNING:
		return
	generation += 1
	_train_tracks.clear()
	_train_results.clear()
	_ensure_backend(genomes.size(), layer_sizes)
	var names: Array = []
	for tid in _pick_tracks():
		var t: TrackData = TrackLibrary.load_track(tid)
		if t == null:
			_log("error", "Training track %s missing (%s) — skipped." % [tid, TrackLibrary.last_error])
			continue
		_train_tracks.append({"id": tid, "name": t.track_name})
		_jobs.append({"kind": "train", "track_id": tid, "genomes": genomes})
		names.append(t.track_name)
	if _jobs.is_empty():
		_log("error", "No usable training tracks.")
		stop()
		return
	generation_started.emit(generation, names)
	_log("generation", "Generation %d started on %s." % [generation, ", ".join(names)])
	_start_next_job()


func _pick_tracks() -> Array:
	var all: Array = config.training_tracks.duplicate()
	match config.strategy:
		TrainingConfig.Strategy.SINGLE:
			return [all[0]]
		TrainingConfig.Strategy.RANDOM:
			var out: Array = []
			var pool: Array = all.duplicate()
			for k in mini(config.tracks_per_generation, pool.size()):
				out.append(pool.pop_at(_track_rng.randi_range(0, pool.size() - 1)))
			return out
		TrainingConfig.Strategy.PROGRESSIVE:
			all.sort_custom(func(a: String, b: String) -> bool:
				var ta: TrackData = TrackLibrary.load_track(a)
				var tb: TrackData = TrackLibrary.load_track(b)
				return (ta.difficulty if ta else 99.0) < (tb.difficulty if tb else 99.0))
			return all.slice(0, clampi(progressive_level, 1, all.size()))
	return all


func _start_next_job() -> void:
	if _jobs.is_empty():
		_job = {}
		return
	_job = _jobs.pop_front()
	job_kind = _job.kind
	var t: TrackData = TrackLibrary.load_track(_job.track_id)
	if t == null:
		_log("error", "Track %s missing: %s" % [_job.track_id, TrackLibrary.last_error])
		_job_results_empty()
		return
	# Switch track: geometry, walls, start pose and progress coordinate all
	# rebuild from the new TrackData; the backend copies them (no stale data).
	track.track_data = t
	current_track_name = t.track_name
	var sizes: PackedInt32Array = _job.get("sizes", layer_sizes)
	var g: Array[PackedFloat32Array] = _job.genomes
	_ensure_backend(maxi(g.size(), genomes.size() if job_kind == "train" else g.size()), sizes)
	job_time_limit = minf(config.generation_time_limit, maxf(20.0, track.geometry.length / 90.0))
	backend.set_params(_backend_params(_max_speed))
	backend.sync_track()
	backend.load_genomes(g)
	job_count = g.size()
	backend.reset(job_count)
	_prev_status = backend.statuses()
	job_elapsed = 0.0
	alive = job_count
	var total: int = _job_total()
	trial_started.emit(job_kind, current_track_name, total - _jobs_of_kind(job_kind), total)


func _job_total() -> int:
	if job_kind == "train":
		return _train_tracks.size()
	return _jobs_of_kind(job_kind) + 1 + (_eval_results.size() if job_kind != "train" else 0)


func _jobs_of_kind(kind: String) -> int:
	var n: int = 0
	for j in _jobs:
		if j.kind == kind:
			n += 1
	return n


func _job_results_empty() -> void:
	_start_next_job()


func _finish_job() -> void:
	var results: Array = []
	for i in job_count:
		var r: Dictionary = backend.result(i)
		r.time_limit = job_time_limit
		results.append(r)
	var kind: String = job_kind
	var job: Dictionary = _job
	_job = {}
	match kind:
		"train":
			_train_results.append(results)
			_train_tracks[_train_results.size() - 1].time_limit = job_time_limit
			if _jobs_of_kind("train") == 0:
				_finish_generation()
				return
		"validate":
			_eval_results.append({"track_id": job.track_id, "track_name": current_track_name, "result": results[0], "time_limit": job_time_limit})
			if _jobs_of_kind("validate") == 0:
				var summary: Dictionary = EvaluationMetrics.summarize(_eval_results, _max_speed)
				summary.generation = generation
				summary.split = "validation"
				_eval_results.clear()
				experiment.validation_results.append(summary)
				ExperimentStore.save(experiment)
				validation_finished.emit(summary)
				_log("validation", "Validation (gen %d): completion %.0f%%, mean score %.3f, generalization %.3f." % [generation, summary.completion_rate * 100.0, summary.mean_score, summary.generalization_score])
				_after_generation()
				return
		"eval":
			for k in job.model_index.size():
				var mi: int = job.model_index[k]
				_eval_results.append({"model_index": mi, "track_id": job.track_id, "track_name": current_track_name,
					"result": results[k], "time_limit": job_time_limit})
			if _jobs_of_kind("eval") == 0:
				_finish_evaluation(job.models, job.purpose)
				return
	_start_next_job()


func _finish_generation() -> void:
	var n: int = genomes.size()
	last_fitness.resize(n)
	var per_track: Array = []
	for k in _train_tracks.size():
		per_track.append({"track_id": _train_tracks[k].id, "track_name": _train_tracks[k].name,
			"completed": 0, "best_score": 0.0, "mean_score": 0.0})
	var completed_cars: int = 0
	var best_lap: float = -1.0
	var counts: Dictionary = {}
	for s in FitnessEvaluator.Status.values():
		counts[s] = 0
	for i in n:
		var scores := PackedFloat32Array()
		var all_done: bool = true
		for k in _train_results.size():
			var r: Dictionary = _train_results[k][i]
			var tl: float = _train_tracks[k].time_limit
			var sc: float = FitnessEvaluator.score(r, _max_speed, tl)
			scores.append(sc / FitnessEvaluator.MAX_SCORE)
			counts[int(r.status)] += 1
			per_track[k].mean_score += sc / FitnessEvaluator.MAX_SCORE / n
			per_track[k].best_score = maxf(per_track[k].best_score, sc / FitnessEvaluator.MAX_SCORE)
			if int(r.status) == FitnessEvaluator.Status.FINISHED:
				per_track[k].completed += 1
				var lt: float = float(r.lap_time)
				best_lap = lt if best_lap < 0.0 else minf(best_lap, lt)
			else:
				all_done = false
		if scores.size() == 1:
			last_fitness[i] = scores[0] * FitnessEvaluator.MAX_SCORE
		else:
			last_fitness[i] = EvaluationMetrics.aggregate(scores, config.aggregation) * FitnessEvaluator.MAX_SCORE
		if all_done:
			completed_cars += 1
	var order: PackedInt32Array = GeneticAlgorithm.rank(last_fitness)
	var best_i: int = order[0]
	var sum: float = 0.0
	for f in last_fitness:
		sum += f
	var new_record: bool = false
	if last_fitness[best_i] > best_ever_fitness:
		best_ever_fitness = last_fitness[best_i]
		best_ever_genome = genomes[best_i].duplicate()
		best_ever_generation = generation
		new_record = true
	var lap_record: bool = best_lap > 0.0 and (record_lap_time < 0.0 or best_lap < record_lap_time)
	if lap_record:
		record_lap_time = best_lap
	var trials: int = maxi(_train_tracks.size(), 1)
	var stats: Dictionary = {
		"generation": generation,
		"best_fitness": last_fitness[best_i],
		"average_fitness": sum / n,
		"worst_fitness": last_fitness[order[-1]],
		"best_lap_time": best_lap,
		"record_lap_time": record_lap_time,
		"completed_laps": counts[FitnessEvaluator.Status.FINISHED],
		"completed_all_tracks": completed_cars,
		"completion_rate": float(counts[FitnessEvaluator.Status.FINISHED]) / (n * trials),
		"crashed": counts[FitnessEvaluator.Status.CRASHED],
		"off_track": counts[FitnessEvaluator.Status.OFF_TRACK],
		"stuck": counts[FitnessEvaluator.Status.STUCK],
		"wrong_way": counts[FitnessEvaluator.Status.WRONG_WAY],
		"timeout": counts[FitnessEvaluator.Status.TIMEOUT],
		"eliminated": n * trials - counts[FitnessEvaluator.Status.FINISHED] - counts[FitnessEvaluator.Status.TIMEOUT],
		"population": n,
		"tracks": per_track,
		"best_origin": origins[best_i] if best_i < origins.size() else generation,
		"mutation_strength": ga.mutation_strength,
		"training_seconds": training_seconds,
		"best_parameters": Array(genomes[best_i]),
	}
	history.append(stats)
	if not experiment.is_empty():
		experiment.history = history
		experiment.best_fitness = best_ever_fitness
		ExperimentStore.save(experiment)
	generation_finished.emit(stats)
	if new_record:
		_log("record", "New best AI: fitness %.1f (generation %d)." % [best_ever_fitness, generation])
	if lap_record:
		_log("record", "New lap record: %.2f s." % record_lap_time)
	if verbose:
		print("Gen %4d | best %7.1f avg %7.1f | laps %4d (%.0f%%) best lap %s | elim %d | mut %.3f" % [
			generation, stats.best_fitness, stats.average_fitness, stats.completed_laps,
			stats.completion_rate * 100.0, ("%.2fs" % best_lap) if best_lap > 0.0 else "-",
			stats.eliminated, ga.mutation_strength])
	# Progressive difficulty: unlock the next track once the hardest is learned.
	if config.strategy == TrainingConfig.Strategy.PROGRESSIVE and per_track.size() > 0:
		if float(per_track[-1].completed) / n >= config.progressive_threshold and progressive_level < config.training_tracks.size():
			progressive_level += 1
			_log("strategy", "Progressive: unlocked track %d of %d." % [progressive_level, config.training_tracks.size()])
	# Evolve (training results only: validation/test never reach here).
	var next: Array[PackedFloat32Array] = ga.evolve(genomes, last_fitness, _random_genome)
	var new_origins := PackedInt32Array()
	new_origins.resize(next.size())
	for i in next.size():
		new_origins[i] = origins[order[i]] if i < ga.last_elite_count else generation + 1
	origins = new_origins
	genomes = next
	_log("evolution", "Gen %d evolved: %d elites kept, %d children (crossover %s, mutation %.3f)." % [
		generation, ga.last_elite_count, next.size() - ga.last_elite_count,
		["uniform", "arithmetic"][config.crossover_method], ga.mutation_strength])
	if config.checkpoint_interval > 0 and generation % config.checkpoint_interval == 0:
		save_checkpoint()
	# Validation on held-out tracks with the generation's best network.
	if config.validation_tracks.size() > 0 and config.validation_interval > 0 and generation % config.validation_interval == 0:
		var g: Array[PackedFloat32Array] = [PackedFloat32Array(stats.best_parameters)]
		for tid in config.validation_tracks:
			_jobs.append({"kind": "validate", "track_id": tid, "genomes": g})
		_eval_results.clear()
		_start_next_job()
		return
	_after_generation()


func _after_generation() -> void:
	if config.max_generations > 0 and generation >= config.max_generations:
		_log("session", "Reached %d generations." % generation)
		_set_state(State.STOPPED)
		if autostart:
			print("Done. Data in %s" % ProjectSettings.globalize_path(Storage.DIR_EXPERIMENTS))
			get_tree().quit()
		return
	if state == State.RUNNING:
		_begin_generation.call_deferred()


func _finish_evaluation(models: Array, purpose: String) -> void:
	var out: Array = []
	for mi in models.size():
		var per: Array = []
		for e in _eval_results:
			if e.model_index == mi:
				per.append(e)
		var summary: Dictionary = EvaluationMetrics.summarize(per, _max_speed)
		summary.label = models[mi].label
		summary.model_id = models[mi].get("model_id", "")
		summary.purpose = purpose
		summary.date = Storage.now()
		summary.architecture = _sizes_str(models[mi].network.get_layer_sizes())
		out.append(summary)
		if summary.model_id != "":
			ModelLibrary.add_evaluation(summary.model_id, summary)
	_eval_results.clear()
	if purpose == "test" and not experiment.is_empty():
		experiment.test_results.append({"date": Storage.now(), "results": out})
		ExperimentStore.save(experiment)
	_set_state(State.IDLE if genomes.is_empty() else State.STOPPED)
	for s in out:
		_log("eval", "%s: completion %.0f%%, mean score %.3f, worst %.3f, best lap %s." % [
			s.label, s.completion_rate * 100.0, s.mean_score, s.worst_score,
			("%.2fs" % s.best_lap_time) if s.best_lap_time > 0 else "-"])
	evaluation_finished.emit(out)


func _ensure_backend(count: int, sizes: PackedInt32Array) -> void:
	var key: String = "%d|%s" % [count, _sizes_str(sizes)]
	if backend == null:
		backend = SimBackend.create_best(self)
		set_speed(sim_speed)
	if key != _backend_key:
		_max_speed = CarPhysics.new().max_forward_speed
		backend.setup(count, sizes, track, _backend_params(_max_speed))
		_backend_key = key


func _backend_params(_ms: float) -> Dictionary:
	var p: Dictionary = SimBackend.physics_params(CarPhysics.new())
	var car: Car = (load("res://scenes/car/car.tscn") as PackedScene).instantiate()
	p.offroad_grip = car.offroad_grip
	p.offroad_drag = car.offroad_drag
	p.wall_friction = car.wall_friction
	p.wall_restitution = car.wall_restitution
	p.sensor_range = car.get_node("Sensors").max_range
	car.free()
	p.merge({"time_limit": job_time_limit, "stuck_time": config.stuck_time,
		"stuck_min_progress": config.stuck_min_progress, "crash_impact": config.crash_impact,
		"off_track_limit": config.off_track_limit, "wrong_way_limit": 250.0,
		"sensor_interval": config.sensor_interval, "decision_interval": config.decision_interval,
		"lateral_speed_scale": 300.0}, true)
	return p


func _configure_ga() -> void:
	ga.selection = config.selection
	ga.crossover_method = config.crossover_method
	ga.elite_fraction = config.elite_fraction
	ga.tournament_size = config.tournament_size
	ga.crossover_rate = config.crossover_rate
	ga.mutation_rate = config.mutation_rate
	if not ga.adaptive_mutation or absf(ga.base_mutation_strength - config.mutation_strength) > 1e-6:
		ga.mutation_strength = config.mutation_strength
	ga.base_mutation_strength = config.mutation_strength
	ga.adaptive_mutation = config.adaptive_mutation
	ga.random_immigrant_fraction = config.immigrant_fraction


func _random_genome() -> PackedFloat32Array:
	return NeuralNetwork.create(layer_sizes, NeuralLayer.Activation.TANH, NeuralLayer.Activation.TANH, ga.rng.randi()).get_parameters()


func _abort_jobs() -> void:
	_jobs.clear()
	_job = {}
	_eval_results.clear()
	_train_results.clear()
	job_count = 0


func _set_state(s: int) -> void:
	state = s
	if backend is NodeBackend:
		(backend as NodeBackend).population.process_mode = Node.PROCESS_MODE_DISABLED if s == State.PAUSED else Node.PROCESS_MODE_INHERIT
	state_changed.emit(s)


func _log(kind: String, text: String) -> void:
	log_event.emit(kind, text)
	if verbose and kind in ["error", "session", "checkpoint", "record"]:
		print("[%s] %s" % [kind, text])


static func _sizes_str(s: PackedInt32Array) -> String:
	var p: PackedStringArray = []
	for v in s:
		p.append(str(v))
	return "-".join(p)
