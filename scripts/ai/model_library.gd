class_name ModelLibrary
extends RefCounted
## Saved AI models: user://ai_models/<id>.json. Every save creates a new id,
## so existing models are never overwritten. Derived models record parent_id.

const FORMAT := "caralgo.model"
const FORMAT_VERSION := 1
const MAX_ABS_PARAM := 1.0e4

static var last_error: String = ""


static func path_for(id: String) -> String:
	return Storage.DIR_MODELS.path_join(id + ".json")


## Creates a model record. network: NeuralNetwork. meta keys: name, description,
## generation, best_fitness, best_lap_time, completion_rate, config, experiment_id,
## seed, parent_id, tracks.
static func save_new(network: NeuralNetwork, meta: Dictionary) -> Dictionary:
	var id: String = Storage.new_id("mdl")
	while FileAccess.file_exists(path_for(id)):
		id = Storage.new_id("mdl")
	var rec: Dictionary = {
		"format": FORMAT,
		"version": FORMAT_VERSION,
		"id": id,
		"name": str(meta.get("name", "Model " + id.right(6))),
		"description": str(meta.get("description", "")),
		"created": Storage.now(),
		"generation": int(meta.get("generation", 0)),
		"best_fitness": float(meta.get("best_fitness", 0.0)),
		"best_lap_time": float(meta.get("best_lap_time", -1.0)),
		"completion_rate": float(meta.get("completion_rate", 0.0)),
		"training_config": meta.get("config", {}),
		"experiment_id": str(meta.get("experiment_id", "")),
		"seed": int(meta.get("seed", 0)),
		"parent_id": str(meta.get("parent_id", "")),
		"tracks": meta.get("tracks", []),
		"favorite": false,
		"evaluations": [],
		"network": network.to_dict(),
	}
	if not Storage.write_json(path_for(id), rec):
		last_error = Storage.last_error
		return {}
	return rec


static func load_record(id: String) -> Dictionary:
	var d: Variant = Storage.read_json(path_for(id))
	if d == null:
		last_error = Storage.last_error
		return {}
	var err: String = validate_record(d)
	if err != "":
		last_error = err
		return {}
	return d


static func load_network(id: String) -> NeuralNetwork:
	var rec: Dictionary = load_record(id)
	if rec.is_empty():
		return null
	return NeuralNetwork.from_dict(rec.network)


## Empty string = valid. Checks format, version, architecture, sizes, numbers.
static func validate_record(d: Variant) -> String:
	if not d is Dictionary:
		return "Not a JSON object."
	if d.get("format", "") != FORMAT:
		return "Not a model file (format '%s')." % str(d.get("format", "?"))
	var v: int = int(d.get("version", 0))
	if v < 1 or v > FORMAT_VERSION:
		return "Unsupported model version %d (supported 1..%d)." % [v, FORMAT_VERSION]
	if str(d.get("id", "")) == "":
		return "Model has no id."
	return validate_network_dict(d.get("network"))


static func validate_network_dict(n: Variant) -> String:
	if not n is Dictionary:
		return "Missing network section."
	var sizes: Variant = n.get("sizes")
	if not sizes is Array or sizes.size() < 2:
		return "Network needs at least 2 layer sizes."
	var expected: int = 0
	for i in sizes.size():
		if not (sizes[i] is float or sizes[i] is int) or int(sizes[i]) < 1 or int(sizes[i]) > 4096:
			return "Invalid layer size: %s." % str(sizes[i])
		if i > 0:
			expected += int(sizes[i - 1]) * int(sizes[i]) + int(sizes[i])
	if int(sizes[-1]) != AIController.OUTPUT_COUNT:
		return "Network has %d outputs; cars need %d." % [int(sizes[-1]), AIController.OUTPUT_COUNT]
	var params: Variant = n.get("parameters")
	if not params is Array:
		return "Missing parameters."
	if params.size() != expected:
		return "Weight dimensions wrong: %d values, architecture needs %d." % [params.size(), expected]
	if not Storage.all_finite(params):
		return "Parameters contain NaN/Inf or non-numbers."
	for p in params:
		if absf(float(p)) > MAX_ABS_PARAM:
			return "Parameter magnitude out of range (%.3g)." % float(p)
	return ""


static func list(query: String = "", experiment_id: String = "", sort_by: String = "created", favorites_only: bool = false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for path in Storage.list_files(Storage.DIR_MODELS):
		var d: Variant = Storage.read_json(path)
		if not d is Dictionary or validate_record(d) != "":
			continue
		if query != "" and not (query.to_lower() in str(d.name).to_lower() or query.to_lower() in str(d.description).to_lower()):
			continue
		if experiment_id != "" and d.experiment_id != experiment_id:
			continue
		if favorites_only and not d.get("favorite", false):
			continue
		d.erase("network")
		out.append(d)
	match sort_by:
		"fitness":
			out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.best_fitness > b.best_fitness)
		"lap_time":
			out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				var la: float = a.best_lap_time if a.best_lap_time > 0 else INF
				var lb: float = b.best_lap_time if b.best_lap_time > 0 else INF
				return la < lb)
		_:
			out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.created > b.created)
	return out


static func _update(id: String, changes: Dictionary) -> bool:
	var rec: Dictionary = load_record(id)
	if rec.is_empty():
		return false
	rec.merge(changes, true)
	return Storage.write_json(path_for(id), rec)


static func rename(id: String, new_name: String) -> bool:
	return _update(id, {"name": new_name})


static func set_description(id: String, text: String) -> bool:
	return _update(id, {"description": text})


static func set_favorite(id: String, on: bool) -> bool:
	return _update(id, {"favorite": on})


static func add_evaluation(id: String, evaluation: Dictionary) -> bool:
	var rec: Dictionary = load_record(id)
	if rec.is_empty():
		return false
	var evals: Array = rec.get("evaluations", [])
	evals.append(evaluation)
	rec.evaluations = evals.slice(-20)
	return Storage.write_json(path_for(id), rec)


static func duplicate_model(id: String) -> Dictionary:
	var rec: Dictionary = load_record(id)
	if rec.is_empty():
		return {}
	var net: NeuralNetwork = NeuralNetwork.from_dict(rec.network)
	var meta: Dictionary = rec.duplicate(true)
	meta.name = str(rec.name) + " (copy)"
	meta.parent_id = id
	meta.config = rec.get("training_config", {})
	return save_new(net, meta)


static func delete_model(id: String) -> bool:
	return Storage.delete_file(path_for(id))


static func export_model(id: String, dest: String) -> bool:
	var rec: Dictionary = load_record(id)
	if rec.is_empty():
		return false
	return Storage.write_json(dest, rec)


## Imports a model file. Always stored under a new id (never overwrites).
static func import_model(path: String) -> Dictionary:
	var d: Variant = Storage.read_json(path)
	if d == null:
		last_error = Storage.last_error
		return {}
	var err: String = validate_record(d)
	if err != "":
		last_error = "Rejected: " + err
		return {}
	var net: NeuralNetwork = NeuralNetwork.from_dict(d.network)
	var meta: Dictionary = d.duplicate(true)
	meta.config = d.get("training_config", {})
	meta.description = "Imported from %s. %s" % [path.get_file(), str(d.get("description", ""))]
	meta.parent_id = str(d.get("parent_id", ""))
	return save_new(net, meta)


## [root, ..., id] following parent_id links (missing parents end the chain).
static func lineage(id: String) -> Array[Dictionary]:
	var chain: Array[Dictionary] = []
	var seen: Dictionary = {}
	var cur: String = id
	while cur != "" and not seen.has(cur):
		seen[cur] = true
		var rec: Dictionary = load_record(cur)
		if rec.is_empty():
			chain.push_front({"id": cur, "name": "(missing)", "best_fitness": 0.0})
			break
		rec.erase("network")
		chain.push_front(rec)
		cur = str(rec.get("parent_id", ""))
	return chain


static func children_of(id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for m in list():
		if m.parent_id == id:
			out.append(m)
	return out
