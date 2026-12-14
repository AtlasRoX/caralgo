class_name TrackLibrary
extends RefCounted
## Track storage (user://tracks/<id>.json) + track sets for training,
## validation and unseen testing. Sets are disjoint by construction.

const BUILTIN_ID := "builtin_default"
const BUILTIN_PATH := "res://resources/tracks/default_track.tres"
const SETS_PATH := "user://settings/track_sets.json"
const SELECTED_PATH := "user://settings/selected_track.json"
const SET_NAMES: Array[String] = ["training", "validation", "test"]

static var last_error: String = ""


static func path_for(id: String) -> String:
	return Storage.DIR_TRACKS.path_join(id + ".json")


## [{id, name, length, corners, difficulty, seed, created, builtin}]
static func list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var b: TrackData = load_track(BUILTIN_ID)
	out.append(_summary(b, true))
	for path in Storage.list_files(Storage.DIR_TRACKS):
		var d: Variant = Storage.read_json(path)
		var t: TrackData = TrackData.from_dict(d)
		if t:
			out.append(_summary(t, false))
	return out


static func _summary(t: TrackData, builtin: bool) -> Dictionary:
	return {"id": t.track_id, "name": t.track_name, "length": t.length, "corners": t.corner_count,
		"difficulty": t.difficulty, "seed": t.generator_seed, "created": t.created_at,
		"road_width": t.road_width, "builtin": builtin}


static func load_track(id: String) -> TrackData:
	last_error = ""
	if id == BUILTIN_ID or id == "":
		var res: TrackData = (load(BUILTIN_PATH) as TrackData).duplicate(true)
		res.track_id = BUILTIN_ID
		res.track_name = "Default Circuit"
		TrackValidator.apply_metadata(res)
		return res
	var d: Variant = Storage.read_json(path_for(id))
	if d == null:
		last_error = Storage.last_error
		return null
	var t: TrackData = TrackData.from_dict(d)
	if t == null:
		last_error = TrackData.last_error
	return t


## Saves a track. New tracks get a fresh id. Refuses to overwrite a different
## track that already uses the same id unless overwrite = true.
static func save_track(t: TrackData, overwrite: bool = false) -> bool:
	last_error = ""
	if t.track_id == BUILTIN_ID:
		last_error = "The built-in track is read-only: use Duplicate."
		return false
	var v: Dictionary = TrackValidator.validate(t)
	if not v.valid:
		last_error = "Track is invalid: " + "; ".join(v.errors)
		return false
	if t.track_id == "":
		t.track_id = Storage.new_id("trk")
		t.created_at = Storage.now()
	elif FileAccess.file_exists(path_for(t.track_id)) and not overwrite:
		last_error = "A track with id %s already exists." % t.track_id
		return false
	TrackValidator.apply_metadata(t)
	return Storage.write_json(path_for(t.track_id), t.to_dict())


static func duplicate_track(id: String, new_name: String = "") -> TrackData:
	var t: TrackData = load_track(id)
	if t == null:
		return null
	var c: TrackData = t.copy()
	c.track_id = ""
	c.track_name = new_name if new_name != "" else t.track_name + " (copy)"
	if save_track(c):
		return c
	return null


static func rename_track(id: String, new_name: String) -> bool:
	var t: TrackData = load_track(id)
	if t == null or id == BUILTIN_ID:
		last_error = "Cannot rename this track."
		return false
	t.track_name = new_name
	return save_track(t, true)


static func delete_track(id: String) -> bool:
	if id == BUILTIN_ID:
		last_error = "The built-in track cannot be deleted."
		return false
	var sets: Dictionary = load_sets()
	for s in SET_NAMES:
		sets[s].erase(id)
	save_sets(sets)
	return Storage.delete_file(path_for(id))


static func export_track(id: String, path: String) -> bool:
	var t: TrackData = load_track(id)
	return t != null and Storage.write_json(path, t.to_dict())


## Validates and imports a JSON track file. Always stored under a new id.
static func import_track(path: String) -> TrackData:
	var d: Variant = Storage.read_json(path)
	if d == null:
		last_error = Storage.last_error
		return null
	var t: TrackData = TrackData.from_dict(d)
	if t == null:
		last_error = TrackData.last_error
		return null
	t.track_id = ""
	if not save_track(t):
		return null
	return t


# --- Track sets -------------------------------------------------------------

static func load_sets() -> Dictionary:
	var d: Variant = Storage.read_json(SETS_PATH)
	var out: Dictionary = {"training": [BUILTIN_ID], "validation": [], "test": []}
	if d is Dictionary:
		for s in SET_NAMES:
			if d.get(s) is Array:
				out[s] = d[s].duplicate()
	return out


static func save_sets(sets: Dictionary) -> bool:
	return Storage.write_json(SETS_PATH, sets)


## Puts a track in exactly one set (or none with set_name = "").
static func assign(id: String, set_name: String) -> void:
	var sets: Dictionary = load_sets()
	for s in SET_NAMES:
		sets[s].erase(id)
	if set_name in SET_NAMES:
		sets[set_name].append(id)
	save_sets(sets)


static func set_of(id: String) -> String:
	var sets: Dictionary = load_sets()
	for s in SET_NAMES:
		if id in sets[s]:
			return s
	return ""


static func get_selected_id() -> String:
	var d: Variant = Storage.read_json(SELECTED_PATH)
	if d is Dictionary and d.get("id", "") != "":
		return d.id
	return BUILTIN_ID


static func set_selected_id(id: String) -> void:
	Storage.write_json(SELECTED_PATH, {"id": id})


static func load_selected() -> TrackData:
	var t: TrackData = load_track(get_selected_id())
	return t if t else load_track(BUILTIN_ID)
