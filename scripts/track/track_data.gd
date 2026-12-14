@tool
class_name TrackData
extends Resource
## Editable description of a closed-loop track.
## Control points define the centerline (closed Catmull-Rom spline, driving
## direction = point order). Swap this resource to replace the track.
## Metadata is kept separate from geometry in the serialized format.

const FORMAT := "caralgo.track"
const FORMAT_VERSION := 1

@export var track_name: String = "Untitled Track"

@export_group("Metadata")
@export var track_id: String = ""
@export var created_at: String = ""
## Seed used by the procedural generator (-1 = hand-made).
@export var generator_seed: int = -1
@export var difficulty: float = 0.0
@export var corner_count: int = 0
@export var length: float = 0.0

@export_group("Geometry")
## Centerline control points, in driving order. The loop closes automatically.
@export var control_points: PackedVector2Array = PackedVector2Array():
	set(value):
		control_points = value
		emit_changed()

## Drivable road width in pixels.
@export_range(40.0, 600.0, 1.0) var road_width: float = 160.0:
	set(value):
		road_width = value
		emit_changed()

## Spline samples per control-point segment before resampling.
@export_range(4, 64, 1) var subdivisions: int = 24:
	set(value):
		subdivisions = value
		emit_changed()

## Distance between final centerline samples, in pixels.
@export_range(5.0, 100.0, 1.0) var sample_spacing: float = 20.0:
	set(value):
		sample_spacing = value
		emit_changed()

## Start/finish line position as fraction of the lap (0..1).
@export_range(0.0, 1.0, 0.001) var start_progress: float = 0.0:
	set(value):
		start_progress = value
		emit_changed()

## Corner rounding: Chaikin passes over the control polygon before the spline.
@export_range(0, 3, 1) var smoothing: int = 0:
	set(value):
		smoothing = value
		emit_changed()


func to_dict() -> Dictionary:
	var pts: Array = []
	for p in control_points:
		pts.append([snappedf(p.x, 0.01), snappedf(p.y, 0.01)])
	return {
		"format": FORMAT,
		"version": FORMAT_VERSION,
		"metadata": {
			"id": track_id,
			"name": track_name,
			"created": created_at,
			"seed": generator_seed,
			"length": snappedf(length, 0.1),
			"road_width": road_width,
			"corners": corner_count,
			"difficulty": snappedf(difficulty, 0.01),
		},
		"geometry": {
			"control_points": pts,
			"road_width": road_width,
			"subdivisions": subdivisions,
			"sample_spacing": sample_spacing,
			"start_progress": start_progress,
			"smoothing": smoothing,
		},
	}


static var last_error: String = ""


## Parses a serialized track. Returns null and sets last_error if invalid.
static func from_dict(d: Variant) -> TrackData:
	last_error = ""
	if not d is Dictionary:
		last_error = "Track file is not a JSON object."
		return null
	if d.get("format", "") != FORMAT:
		last_error = "Not a track file (format '%s')." % str(d.get("format", "?"))
		return null
	if int(d.get("version", 0)) < 1 or int(d.get("version", 0)) > FORMAT_VERSION:
		last_error = "Unsupported track version %s (supported: 1..%d)." % [str(d.get("version")), FORMAT_VERSION]
		return null
	var meta: Dictionary = d.get("metadata", {})
	var geo: Variant = d.get("geometry", null)
	if not geo is Dictionary or not geo.get("control_points") is Array:
		last_error = "Track file has no geometry.control_points."
		return null
	var pts := PackedVector2Array()
	for p in geo.control_points:
		if not p is Array or p.size() != 2 or not Storage.all_finite(p):
			last_error = "Invalid control point: %s" % str(p)
			return null
		pts.append(Vector2(float(p[0]), float(p[1])))
	if pts.size() < 3:
		last_error = "Track needs at least 3 control points."
		return null
	var t := TrackData.new()
	t.track_id = str(meta.get("id", ""))
	t.track_name = str(meta.get("name", "Imported Track"))
	t.created_at = str(meta.get("created", ""))
	t.generator_seed = int(meta.get("seed", -1))
	t.difficulty = float(meta.get("difficulty", 0.0))
	t.corner_count = int(meta.get("corners", 0))
	t.length = float(meta.get("length", 0.0))
	t.road_width = clampf(float(geo.get("road_width", 160.0)), 40.0, 600.0)
	t.subdivisions = clampi(int(geo.get("subdivisions", 24)), 4, 64)
	t.sample_spacing = clampf(float(geo.get("sample_spacing", 20.0)), 5.0, 100.0)
	t.start_progress = clampf(float(geo.get("start_progress", 0.0)), 0.0, 1.0)
	t.smoothing = clampi(int(geo.get("smoothing", 0)), 0, 3)
	t.control_points = pts
	return t


func copy() -> TrackData:
	return TrackData.from_dict(to_dict())
