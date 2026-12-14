class_name Storage
extends RefCounted
## Filesystem helpers for user data. Everything lives under user://, never in
## the project folder. Writes are atomic: data goes to <file>.tmp first and is
## renamed over the target only after a complete write.

const ROOT := "user://"
const DIR_MODELS := "user://ai_models"
const DIR_EXPERIMENTS := "user://experiments"
const DIR_CHECKPOINTS := "user://checkpoints"
const DIR_EXPORTS := "user://exports"
const DIR_SETTINGS := "user://settings"
const DIR_TRACKS := "user://tracks"

static var last_error: String = ""


static func ensure_dirs() -> void:
	for d in [DIR_MODELS, DIR_EXPERIMENTS, DIR_CHECKPOINTS, DIR_EXPORTS, DIR_SETTINGS, DIR_TRACKS]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(d))


static func write_json(path: String, data: Variant) -> bool:
	return write_text(path, JSON.stringify(data, "\t"))


static func write_text(path: String, text: String) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var tmp: String = path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		last_error = "Cannot write %s (%s)" % [path, error_string(FileAccess.get_open_error())]
		push_error(last_error)
		return false
	f.store_string(text)
	f.close()
	var err: Error = DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path))
	if err != OK:
		# Windows cannot rename over an existing file: replace explicitly.
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		err = DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path))
	if err != OK:
		last_error = "Cannot finalize %s (%s)" % [path, error_string(err)]
		push_error(last_error)
		return false
	return true


## Returns parsed JSON or null (last_error set). Never throws on corrupt data.
static func read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		last_error = "File not found: %s" % path
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		last_error = "Cannot open %s" % path
		return null
	var json := JSON.new()
	if json.parse(f.get_as_text()) != OK:
		last_error = "Corrupted JSON in %s (line %d: %s)" % [path.get_file(), json.get_error_line(), json.get_error_message()]
		return null
	return json.data


static func list_files(dir: String, extension: String = "json") -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.get_extension() == extension:
			out.append(dir.path_join(f))
	out.sort()
	return out


static func delete_file(path: String) -> bool:
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK


static func delete_dir_recursive(dir: String) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		delete_dir_recursive(dir.path_join(sub))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))


## Removes stale *.tmp files left by interrupted writes.
static func cleanup_temp_files(dir: String = ROOT) -> int:
	var removed: int = 0
	var d := DirAccess.open(dir)
	if d == null:
		return 0
	for f in d.get_files():
		if f.ends_with(".tmp"):
			d.remove(f)
			removed += 1
	for sub in d.get_directories():
		if not sub.begins_with("."):
			removed += cleanup_temp_files(dir.path_join(sub))
	return removed


static func new_id(prefix: String) -> String:
	var t: int = int(Time.get_unix_time_from_system() * 1000.0)
	return "%s_%x%04x" % [prefix, t, randi() & 0xffff]


static func now() -> String:
	return Time.get_datetime_string_from_system(false, true)


## True if every value in the array is a finite number.
static func all_finite(values: Array) -> bool:
	for v in values:
		if not (v is float or v is int) or is_nan(float(v)) or is_inf(float(v)):
			return false
	return true
