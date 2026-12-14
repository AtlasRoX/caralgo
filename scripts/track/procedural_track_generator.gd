class_name ProceduralTrackGenerator
extends RefCounted
## Generates random closed-loop circuits and keeps only valid ones.
## Method: perturbed polar loop (irregular radius, stretched for straights),
## optional inward "pinch" points (hairpins, S-curves), optional collinear
## points (long straights), scaled to the target length, then validated.

class Params:
	var target_length: float = 7000.0
	var road_width: float = 150.0
	var turns: int = 10 ## Control points around the loop.
	var sharpness: float = 0.5 ## 0..1: how often corners are pushed tight.
	var complexity: float = 0.5 ## 0..1: inward pinches (S-curves, hairpins).
	var irregularity: float = 0.5 ## 0..1: radius/angle noise.
	var min_corner_radius: float = 110.0
	var stretch: float = 0.4 ## 0..1: elongation (longer straights).
	var rng_seed: int = 1
	var max_attempts: int = 60

	func to_dict() -> Dictionary:
		return {"target_length": target_length, "road_width": road_width, "turns": turns,
			"sharpness": sharpness, "complexity": complexity, "irregularity": irregularity,
			"min_corner_radius": min_corner_radius, "stretch": stretch, "seed": rng_seed}


## Effective length is at least turns * (450 + 2 * road_width) px.
## Returns {track: TrackData or null, attempts: int, errors: Array}.
static func generate(p: Params) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = p.rng_seed
	var last_errors: Array = []
	for attempt in p.max_attempts:
		var data := _candidate(p, rng)
		if data == null:
			continue
		var res: Dictionary = TrackValidator.validate(data)
		var min_r: float = res.stats.get("min_radius", 0.0)
		if res.valid and min_r >= p.min_corner_radius:
			data.track_name = "Procedural %d" % p.rng_seed
			data.generator_seed = p.rng_seed
			data.created_at = Storage.now()
			TrackValidator.apply_metadata(data)
			return {"track": data, "attempts": attempt + 1, "errors": []}
		last_errors = res.errors.duplicate()
		if res.valid:
			last_errors.append("Min corner radius %.0f < requested %.0f." % [min_r, p.min_corner_radius])
	return {"track": null, "attempts": p.max_attempts, "errors": last_errors}


static func _candidate(p: Params, rng: RandomNumberGenerator) -> TrackData:
	var n: int = clampi(p.turns, 4, 40)
	var pts := PackedVector2Array()
	var stretch_x: float = 1.0 + p.stretch * rng.randf_range(0.3, 1.2)
	var rot: float = rng.randf_range(0.0, TAU)
	for i in n:
		var a: float = TAU * i / n + rng.randf_range(-0.35, 0.35) * p.irregularity * TAU / n
		var r: float = 1.0 + rng.randf_range(-0.35, 0.35) * p.irregularity
		if rng.randf() < p.complexity * 0.35:
			r *= rng.randf_range(0.45, 0.7) # Pinch: creates S-curves / hairpins.
		elif rng.randf() < p.sharpness * 0.4:
			r *= rng.randf_range(1.15, 1.35) # Bulge: tighter corner either side.
		var v := Vector2(cos(a) * stretch_x, sin(a)) * r
		pts.append(v.rotated(rot))
		# Long straight: add a collinear midpoint toward the next point.
		if rng.randf() < (1.0 - p.complexity) * 0.3 and i < n - 1:
			var a2: float = TAU * (i + 1) / n
			var v2 := Vector2(cos(a2) * stretch_x, sin(a2)).rotated(rot)
			pts.append(v.lerp(v2, 0.5))
	# Rough pre-scale so the resampler works at real size, then exact scale below.
	var pre: float = p.target_length / (TAU * (1.0 + stretch_x) * 0.5)
	for i in pts.size():
		pts[i] *= pre
	var data := TrackData.new()
	data.road_width = p.road_width
	data.smoothing = 1 if p.sharpness < 0.5 else 0
	data.control_points = pts
	# Scale to target length.
	var g: TrackGeometry = TrackGenerator.build(data)
	if not g.is_valid() or g.length <= 0.0:
		return null
	# Each control point needs room for its corner: enforce a minimum length.
	var length_goal: float = maxf(p.target_length, n * (450.0 + p.road_width * 2.0))
	var scale: float = length_goal / g.length
	var scaled := PackedVector2Array()
	for q in pts:
		scaled.append(q * scale + Vector2(4000, 3000))
	data.control_points = scaled
	data.start_progress = _straightest(TrackGenerator.build(data))
	return data


## Lap fraction of the straightest stretch (for the start line).
static func _straightest(g: TrackGeometry) -> float:
	var n: int = g.point_count()
	var best: int = 0
	var best_sum: float = INF
	for i in n:
		var s: float = 0.0
		for k in range(-6, 12):
			s += absf(g.curvature[(i + k + n) % n])
		if s < best_sum:
			best_sum = s
			best = i
	return float(best) / n
