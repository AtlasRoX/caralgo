extends SceneTree
## Loads every script and scene; prints failures. Run:
## godot --headless --path . --script res://tests/compile_all.gd
func _init() -> void:
	var bad: int = 0
	for dir in ["res://scripts", "res://scenes"]:
		for f in _walk(dir):
			if load(f) == null:
				print("FAILED: ", f)
				bad += 1
	print("compile_all: %d failures" % bad)
	quit(1 if bad else 0)

func _walk(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(dir)
	for f in d.get_files():
		if f.ends_with(".gd") or f.ends_with(".tscn"):
			out.append(dir.path_join(f))
	for s in d.get_directories():
		out.append_array(_walk(dir.path_join(s)))
	return out
