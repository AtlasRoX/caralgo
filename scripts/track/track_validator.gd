class_name TrackValidator
extends RefCounted
## Checks that a TrackData produces a usable circuit and computes metadata
## (length, corners, difficulty). Pure: no nodes.

const MIN_WIDTH := 72.0 ## 3x car width.
const MAX_WIDTH := 400.0
const MIN_LENGTH := 1500.0
const CAR_LENGTH := 46.0


## Returns {valid: bool, errors: [], warnings: [], stats: {}}.
static func validate(data: TrackData, wall_offset: float = 55.0) -> Dictionary:
	var errors: Array[String] = []
	var warnings: Array[String] = []
	var stats: Dictionary = {}
	if data == null:
		return {"valid": false, "errors": ["No track data."], "warnings": [], "stats": {}}
	if data.control_points.size() < 4:
		errors.append("Needs at least 4 control points (has %d)." % data.control_points.size())
	for p in data.control_points:
		if not (is_finite(p.x) and is_finite(p.y)):
			errors.append("Control point has an invalid coordinate.")
			break
	if data.road_width < MIN_WIDTH or data.road_width > MAX_WIDTH:
		errors.append("Road width %.0f outside %.0f..%.0f px (car is 24 px wide)." % [data.road_width, MIN_WIDTH, MAX_WIDTH])
	for i in data.control_points.size():
		var j: int = (i + 1) % data.control_points.size()
		if data.control_points[i].distance_to(data.control_points[j]) < 5.0:
			errors.append("Control points %d and %d are on top of each other." % [i, j])
			break
	if not errors.is_empty():
		return {"valid": false, "errors": errors, "warnings": warnings, "stats": stats}

	var g: TrackGeometry = TrackGenerator.build(data)
	if not g.is_valid():
		errors.append("Geometry could not be generated.")
		return {"valid": false, "errors": errors, "warnings": warnings, "stats": stats}
	stats = analyze(g)

	if g.length < MIN_LENGTH:
		errors.append("Track too short: %.0f px (min %.0f)." % [g.length, MIN_LENGTH])

	# Closed loop / degenerate samples.
	var n: int = g.point_count()
	for i in n:
		var d: float = g.centerline[i].distance_to(g.centerline[(i + 1) % n])
		if d < 0.5 or d > data.sample_spacing * 3.0:
			errors.append("Gap or degenerate segment in centerline at sample %d." % i)
			break

	# Corner radius: inner road edge folds when radius < half width.
	var half: float = data.road_width * 0.5
	var max_curv: float = stats.max_curvature
	var min_radius: float = 1.0 / max_curv if max_curv > 0.0 else INF
	if min_radius < half * 1.1:
		var at: int = _argmax_abs(g.curvature)
		errors.append("Corner too tight near (%.0f, %.0f): radius %.0f px, needs >= %.0f for this road width." % [g.centerline[at].x, g.centerline[at].y, min_radius, half * 1.1])
	elif min_radius < half + wall_offset:
		warnings.append("Tight corner (radius %.0f px): inner barrier bends slightly into the run-off." % min_radius)

	# Overlap: non-neighbouring parts of the loop must stay apart (incl. run-off).
	var clearance: float = data.road_width + 2.0 * wall_offset + 10.0
	var window: float = clearance * PI
	var stride: int = 2
	var overlap_at: Vector2 = Vector2.INF
	for i in range(0, n, stride):
		for j in range(i + stride, n, stride):
			var arc: float = absf(g.cumulative[j] - g.cumulative[i])
			arc = minf(arc, g.length - arc)
			if arc < window:
				continue
			if g.centerline[i].distance_squared_to(g.centerline[j]) < clearance * clearance:
				overlap_at = g.centerline[i]
				break
		if overlap_at != Vector2.INF:
			break
	if overlap_at != Vector2.INF:
		errors.append("Track sections overlap or touch near (%.0f, %.0f): need %.0f px between road centers." % [overlap_at.x, overlap_at.y, clearance])

	# Start line: on road, room ahead, preferably on a straight.
	var s: int = g.start_index
	var ahead: float = 0.0
	var k: int = s
	while ahead < CAR_LENGTH * 4.0:
		if absf(g.curvature[k]) > 1.0 / (half * 1.5):
			break
		ahead += g.centerline[k].distance_to(g.centerline[(k + 1) % n])
		k = (k + 1) % n
	if ahead < CAR_LENGTH * 2.0:
		errors.append("Start line is inside a tight corner: move it to a straighter section.")
	elif absf(g.curvature[s]) > 0.002:
		warnings.append("Start line is on a curve.")

	return {"valid": errors.is_empty(), "errors": errors, "warnings": warnings, "stats": stats}


## Length, corner count, curvature profile and a 0..10 difficulty estimate.
static func analyze(g: TrackGeometry) -> Dictionary:
	var n: int = g.point_count()
	var max_curv: float = 0.0
	var corners: int = 0
	var in_corner: bool = false
	var corner_threshold: float = 1.0 / 600.0
	var turning: float = 0.0
	for i in n:
		var c: float = absf(g.curvature[i])
		max_curv = maxf(max_curv, c)
		turning += c * g.centerline[i].distance_to(g.centerline[(i + 1) % n])
		if c > corner_threshold and not in_corner:
			corners += 1
			in_corner = true
		elif c < corner_threshold * 0.6:
			in_corner = false
	var tightness: float = clampf(max_curv * g.road_width * 2.0, 0.0, 1.0) # 1 = radius ~ half width.
	var density: float = clampf(turning / (g.length / 400.0) / TAU, 0.0, 1.0) # Turning per length.
	var narrow: float = clampf((220.0 - g.road_width) / 150.0, 0.0, 1.0)
	var difficulty: float = 10.0 * (0.45 * tightness + 0.35 * density + 0.2 * narrow)
	return {
		"length": g.length,
		"corners": corners,
		"max_curvature": max_curv,
		"min_radius": 1.0 / max_curv if max_curv > 0.0 else INF,
		"total_turning": turning,
		"difficulty": snappedf(difficulty, 0.1),
	}


## Writes analysis results into the track's metadata fields.
static func apply_metadata(data: TrackData) -> void:
	var g: TrackGeometry = TrackGenerator.build(data)
	if not g.is_valid():
		return
	var st: Dictionary = analyze(g)
	data.length = st.length
	data.corner_count = st.corners
	data.difficulty = st.difficulty


static func _argmax_abs(values: PackedFloat32Array) -> int:
	var best: int = 0
	for i in values.size():
		if absf(values[i]) > absf(values[best]):
			best = i
	return best
