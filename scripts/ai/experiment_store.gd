class_name ExperimentStore
extends RefCounted
## Experiments (user://experiments/<id>.json) and full-population checkpoints
## (user://checkpoints/<experiment_id>/gen_XXXXXX.json).

const FORMAT := "caralgo.experiment"
const CHECKPOINT_FORMAT := "caralgo.checkpoint"
const ARCHIVE_FORMAT := "caralgo.archive"
const FORMAT_VERSION := 1

static var last_error: String = ""


static func path_for(id: String) -> String:
	return Storage.DIR_EXPERIMENTS.path_join(id + ".json")


static func new_experiment(exp_name: String, config: Dictionary) -> Dictionary:
	var id: String = Storage.new_id("exp")
	return {
		"format": FORMAT, "version": FORMAT_VERSION, "id": id,
		"name": exp_name if exp_name != "" else "Experiment " + Storage.now(),
		"created": Storage.now(), "modified": Storage.now(),
		"config": config,
		"tracks": {"training": config.get("training_tracks", []), "validation": config.get("validation_tracks", []), "test": []},
		"history": [], "best_model_id": "", "best_fitness": 0.0,
		"checkpoints": [], "validation_results": [], "test_results": [],
	}


static func save(exp: Dictionary) -> bool:
	exp.modified = Storage.now()
	if not Storage.write_json(path_for(exp.id), exp):
		last_error = Storage.last_error
		return false
	return true


## Refuses to create a new experiment over an existing id.
static func create(exp: Dictionary) -> bool:
	if FileAccess.file_exists(path_for(exp.id)):
		last_error = "Experiment %s already exists." % exp.id
		return false
	return save(exp)


static func load_experiment(id: String) -> Dictionary:
	var d: Variant = Storage.read_json(path_for(id))
	if not d is Dictionary or d.get("format", "") != FORMAT:
		last_error = Storage.last_error if d == null else "Not an experiment file."
		return {}
	if int(d.get("version", 0)) > FORMAT_VERSION:
		last_error = "Experiment version %d is newer than supported (%d)." % [int(d.version), FORMAT_VERSION]
		return {}
	return d


static func list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for path in Storage.list_files(Storage.DIR_EXPERIMENTS):
		var d: Variant = Storage.read_json(path)
		if d is Dictionary and d.get("format", "") == FORMAT:
			out.append({"id": d.id, "name": d.name, "created": d.created, "modified": d.modified,
				"generations": d.history.size(), "best_fitness": d.get("best_fitness", 0.0),
				"checkpoints": d.checkpoints.size(), "best_model_id": d.get("best_model_id", ""),
				"strategy": int(d.config.get("strategy", 0)), "tracks": d.tracks})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.modified > b.modified)
	return out


static func rename(id: String, new_name: String) -> bool:
	var e: Dictionary = load_experiment(id)
	if e.is_empty():
		return false
	e.name = new_name
	return save(e)


static func delete_experiment(id: String) -> bool:
	Storage.delete_dir_recursive(Storage.DIR_CHECKPOINTS.path_join(id))
	return Storage.delete_file(path_for(id))


# --- Checkpoints --------------------------------------------------------------

static func save_checkpoint(exp: Dictionary, cp: Dictionary) -> String:
	cp.format = CHECKPOINT_FORMAT
	cp.version = FORMAT_VERSION
	cp.saved = Storage.now()
	var path: String = Storage.DIR_CHECKPOINTS.path_join(exp.id).path_join("gen_%06d.json" % int(cp.generation))
	if not Storage.write_json(path, cp):
		last_error = Storage.last_error
		return ""
	var list_cp: Array = exp.get("checkpoints", [])
	if not path in list_cp:
		list_cp.append(path)
	exp.checkpoints = list_cp
	save(exp)
	return path


static func list_checkpoints(exp_id: String) -> PackedStringArray:
	return Storage.list_files(Storage.DIR_CHECKPOINTS.path_join(exp_id))


static func load_checkpoint(path: String) -> Dictionary:
	var d: Variant = Storage.read_json(path)
	if d == null:
		last_error = Storage.last_error
		return {}
	var err: String = validate_checkpoint(d)
	if err != "":
		last_error = err
		return {}
	return d


static func validate_checkpoint(d: Variant) -> String:
	if not d is Dictionary or d.get("format", "") != CHECKPOINT_FORMAT:
		return "Not a checkpoint file."
	if int(d.get("version", 0)) < 1 or int(d.get("version", 0)) > FORMAT_VERSION:
		return "Unsupported checkpoint version."
	var sizes: Array = d.get("layer_sizes", [])
	if sizes.size() < 2:
		return "Checkpoint has no network architecture."
	var expected: int = 0
	for i in range(1, sizes.size()):
		expected += int(sizes[i - 1]) * int(sizes[i]) + int(sizes[i])
	var pop: Variant = d.get("population")
	if not pop is Array or pop.is_empty():
		return "Checkpoint has no population."
	for g in pop:
		if not g is Array or g.size() != expected:
			return "A genome has the wrong size for the architecture."
		if not Storage.all_finite(g):
			return "A genome contains invalid numbers."
	if not d.get("config") is Dictionary or not d.get("ga") is Dictionary:
		return "Checkpoint is missing config or GA state."
	return ""


## Keep the newest `keep` checkpoints of an experiment.
static func prune_checkpoints(exp: Dictionary, keep: int) -> int:
	var files: PackedStringArray = list_checkpoints(exp.id)
	var removed: int = 0
	for i in maxi(files.size() - keep, 0):
		Storage.delete_file(files[i])
		removed += 1
	exp.checkpoints = Array(list_checkpoints(exp.id))
	save(exp)
	return removed


# --- Archives -----------------------------------------------------------------

## Experiment + latest checkpoint + its models + its tracks in one file.
static func export_archive(exp_id: String, dest: String) -> bool:
	var e: Dictionary = load_experiment(exp_id)
	if e.is_empty():
		return false
	var cps: PackedStringArray = list_checkpoints(exp_id)
	var models: Array = []
	for m in ModelLibrary.list("", exp_id):
		models.append(ModelLibrary.load_record(m.id))
	var tracks: Array = []
	for set_name in ["training", "validation", "test"]:
		for tid in e.tracks.get(set_name, []):
			var t: TrackData = TrackLibrary.load_track(tid)
			if t and tid != TrackLibrary.BUILTIN_ID:
				tracks.append(t.to_dict())
	var arc: Dictionary = {"format": ARCHIVE_FORMAT, "version": FORMAT_VERSION, "experiment": e,
		"checkpoint": load_checkpoint(cps[-1]) if cps.size() > 0 else {}, "models": models, "tracks": tracks}
	return Storage.write_json(dest, arc)


## Imports as a NEW experiment id (never overwrites). Returns the new experiment.
static func import_archive(path: String) -> Dictionary:
	var d: Variant = Storage.read_json(path)
	if not d is Dictionary or d.get("format", "") != ARCHIVE_FORMAT:
		last_error = Storage.last_error if d == null else "Not an experiment archive."
		return {}
	if int(d.get("version", 0)) > FORMAT_VERSION:
		last_error = "Archive version too new."
		return {}
	var e: Dictionary = d.get("experiment", {})
	if e.get("format", "") != FORMAT:
		last_error = "Archive has no valid experiment."
		return {}
	for t in d.get("tracks", []):
		var td: TrackData = TrackData.from_dict(t)
		if td and not FileAccess.file_exists(TrackLibrary.path_for(td.track_id)):
			TrackLibrary.save_track(td)
	var old_id: String = e.id
	e.id = Storage.new_id("exp")
	e.name = str(e.name) + " (imported)"
	e.checkpoints = []
	var id_map: Dictionary = {}
	for m in d.get("models", []):
		if ModelLibrary.validate_record(m) == "":
			var meta: Dictionary = m.duplicate(true)
			meta.experiment_id = e.id
			meta.config = m.get("training_config", {})
			var rec: Dictionary = ModelLibrary.save_new(NeuralNetwork.from_dict(m.network), meta)
			id_map[m.id] = rec.get("id", "")
	e.best_model_id = id_map.get(e.get("best_model_id", ""), "")
	if not create(e):
		return {}
	var cp: Variant = d.get("checkpoint", {})
	if cp is Dictionary and validate_checkpoint(cp) == "":
		cp.experiment_id = e.id
		save_checkpoint(e, cp)
	print("Imported experiment %s as %s" % [old_id, e.id])
	return e
