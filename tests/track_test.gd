extends Node
## Run: godot --headless --path . res://tests/track_test.tscn
var failures: int = 0

func _check(name: String, ok: bool, info: String = "") -> void:
	print(("PASS " if ok else "FAIL ") + name + "  " + info)
	if not ok:
		failures += 1

func _ready() -> void:
	Storage.ensure_dirs()
	var def: TrackData = TrackLibrary.load_track(TrackLibrary.BUILTIN_ID)
	var v: Dictionary = TrackValidator.validate(def)
	_check("default track valid", v.valid, str(v.errors) + " " + str(v.warnings) + " " + str(v.stats))
	var shapes: Array = []
	for s in [3, 11, 27]:
		var p := ProceduralTrackGenerator.Params.new()
		p.rng_seed = s
		p.turns = [8, 12, 16][shapes.size()]
		p.complexity = [0.2, 0.6, 0.9][shapes.size()]
		p.road_width = [180.0, 150.0, 130.0][shapes.size()]
		var r: Dictionary = ProceduralTrackGenerator.generate(p)
		var t: TrackData = r.track
		_check("procedural seed %d" % s, t != null, "attempts=%d %s" % [r.attempts, (" len=%.0f corners=%d diff=%.1f" % [t.length, t.corner_count, t.difficulty]) if t else str(r.errors)])
		shapes.append(t)
	# Invalid: figure-eight / self-overlap.
	var bad := TrackData.new()
	bad.control_points = PackedVector2Array([Vector2(0, 0), Vector2(1000, 1000), Vector2(2000, 0), Vector2(1000, -1000)])
	bad.control_points = PackedVector2Array([Vector2(0, 0), Vector2(2000, 1000), Vector2(2000, 0), Vector2(0, 1000)])
	var bv: Dictionary = TrackValidator.validate(bad)
	_check("self-crossing rejected", not bv.valid, str(bv.errors))
	var tiny := TrackData.new()
	tiny.control_points = PackedVector2Array([Vector2(0, 0), Vector2(300, 0), Vector2(300, 300), Vector2(0, 300)])
	_check("too small rejected", not TrackValidator.validate(tiny).valid, str(TrackValidator.validate(tiny).errors))
	# JSON round trip + import validation.
	var t0: TrackData = shapes[1]
	var rt: TrackData = TrackData.from_dict(JSON.parse_string(JSON.stringify(t0.to_dict())))
	_check("track JSON round trip", rt != null and rt.control_points.size() == t0.control_points.size() and is_equal_approx(rt.road_width, t0.road_width))
	_check("bad format rejected", TrackData.from_dict({"format": "x"}) == null, TrackData.last_error)
	_check("bad version rejected", TrackData.from_dict({"format": TrackData.FORMAT, "version": 99}) == null, TrackData.last_error)
	print("RESULT: %s (%d failures)" % ["OK" if failures == 0 else "FAILED", failures])
	get_tree().quit(1 if failures else 0)
