class_name EvaluationMetrics
extends RefCounted
## Turns raw per-car, per-track results into comparable metrics.
## Scores are normalized per track (fitness / MAX_SCORE) so long tracks do
## not dominate.


static func normalized(r: Dictionary, max_speed: float, time_limit: float) -> float:
	return FitnessEvaluator.score(r, max_speed, time_limit) / FitnessEvaluator.MAX_SCORE


static func aggregate(values: PackedFloat32Array, mode: int) -> float:
	if values.is_empty():
		return 0.0
	match mode:
		TrainingConfig.Aggregation.MEDIAN:
			return median(values)
		TrainingConfig.Aggregation.MIN:
			var m: float = INF
			for v in values:
				m = minf(m, v)
			return m
		TrainingConfig.Aggregation.MEAN_MINUS_STD:
			return maxf(mean(values) - 0.5 * std(values), 0.0)
	return mean(values)


static func mean(v: PackedFloat32Array) -> float:
	var s: float = 0.0
	for x in v:
		s += x
	return s / v.size() if v.size() > 0 else 0.0


static func std(v: PackedFloat32Array) -> float:
	if v.size() < 2:
		return 0.0
	var m: float = mean(v)
	var s: float = 0.0
	for x in v:
		s += (x - m) * (x - m)
	return sqrt(s / v.size())


static func median(v: PackedFloat32Array) -> float:
	if v.is_empty():
		return 0.0
	var c: PackedFloat32Array = v.duplicate()
	c.sort()
	var n: int = c.size()
	return c[n / 2] if n % 2 == 1 else (c[n / 2 - 1] + c[n / 2]) * 0.5


## One model's results on several tracks -> summary.
## per_track: Array of {track_id, track_name, result: Dictionary, time_limit}
static func summarize(per_track: Array, max_speed: float) -> Dictionary:
	var scores := PackedFloat32Array()
	var progress := PackedFloat32Array()
	var laps := PackedFloat32Array()
	var speeds := PackedFloat32Array()
	var completed: int = 0
	var off_time: float = 0.0
	var collisions: int = 0
	var rows: Array = []
	for item in per_track:
		var r: Dictionary = item.result
		var sc: float = normalized(r, max_speed, item.time_limit)
		var pr: float = clampf(float(r.max_progress) / maxf(float(r.length), 1.0), 0.0, 1.0)
		var fin: bool = int(r.status) == FitnessEvaluator.Status.FINISHED
		scores.append(sc)
		progress.append(pr)
		speeds.append(float(r.avg_speed))
		if fin:
			completed += 1
			laps.append(float(r.lap_time))
		off_time += float(r.off_track_time)
		collisions += int(r.crashes) + int(r.scrapes)
		rows.append({"track_id": item.track_id, "track_name": item.track_name, "score": sc, "progress": pr,
			"finished": fin, "lap_time": float(r.lap_time) if fin else -1.0, "avg_speed": float(r.avg_speed),
			"status": FitnessEvaluator.STATUS_NAMES[int(r.status)], "off_track_time": float(r.off_track_time),
			"collisions": int(r.crashes) + int(r.scrapes)})
	var n: int = maxi(per_track.size(), 1)
	var best_lap: float = -1.0
	for l in laps:
		best_lap = l if best_lap < 0.0 else minf(best_lap, l)
	var consistency: float = clampf(1.0 - std(scores) * 2.0, 0.0, 1.0)
	return {
		"tracks": per_track.size(),
		"completion_rate": float(completed) / n,
		"mean_score": mean(scores),
		"median_score": median(scores),
		"worst_score": aggregate(scores, TrainingConfig.Aggregation.MIN),
		"consistency": consistency,
		"generalization_score": mean(scores) * consistency,
		"mean_progress": mean(progress),
		"average_lap_time": mean(laps) if laps.size() > 0 else -1.0,
		"best_lap_time": best_lap,
		"average_speed": mean(speeds),
		"off_track_time": off_time,
		"collisions": collisions,
		"per_track": rows,
	}
