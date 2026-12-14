class_name FitnessEvaluator
extends RefCounted
## Tracks one car during one generation and scores it.
## Progress uses the track-distance coordinate (arc length along the
## centerline), unwrapped per tick, so circling a small section earns nothing.
##
## Ranking guarantee: finished laps score >= 1600, unfinished <= 1050.

enum Status { RUNNING, FINISHED, CRASHED, OFF_TRACK, STUCK, WRONG_WAY, TIMEOUT, PARKED }
const STATUS_NAMES: Array[String] = ["running", "finished", "crashed", "off-track", "stuck", "wrong way", "timeout", "parked"]

const FINISH_BASE := 2000.0
const FINISH_MAX_PENALTY := 400.0
const PROGRESS_SCORE := 1000.0
const SPEED_SCORE := 50.0
const MAX_SCORE := 3100.0 ## Upper bound (finished, instant lap, perfectly smooth).

# Config (set by GenerationManager).
var time_limit: float = 60.0
var stuck_time: float = 3.0
var stuck_min_progress: float = 60.0
var crash_impact: float = 150.0
var off_track_limit: float = 1.5
var wrong_way_limit: float = 250.0

var status: int = Status.RUNNING
var progress: float = 0.0 ## Net distance along track (px).
var max_progress: float = 0.0
var time: float = 0.0
var lap_time: float = -1.0
var off_track_time: float = 0.0
var crashes: int = 0
var scrapes: int = 0
var steer_oscillation: float = 0.0
var speed_sum: float = 0.0
var ticks: int = 0

var _car: Car
var _track: Track
var _last_s: float = 0.0
var _off_streak: float = 0.0
var _stuck_ref: float = 0.0
var _stuck_timer: float = 0.0
var _last_steer: float = 0.0


func begin(car: Car, track: Track) -> void:
	_car = car
	_track = track
	_last_s = _track_distance()


func is_running() -> bool:
	return status == Status.RUNNING


func on_collision(impact: float) -> void:
	if status != Status.RUNNING:
		return
	if impact >= crash_impact:
		crashes += 1
		status = Status.CRASHED
	else:
		scrapes += 1


## Advance one tick; returns true while the car may continue.
func update(dt: float) -> bool:
	if status != Status.RUNNING:
		return false
	time += dt
	ticks += 1
	var length: float = _track.geometry.length
	var s: float = _track_distance()
	var delta: float = s - _last_s
	if delta > length * 0.5:
		delta -= length
	elif delta < -length * 0.5:
		delta += length
	_last_s = s
	progress += delta
	max_progress = maxf(max_progress, progress)

	speed_sum += _car.get_speed()
	var steer: float = _car.controls.steering
	steer_oscillation += absf(steer - _last_steer)
	_last_steer = steer

	if _car.is_off_track:
		off_track_time += dt
		_off_streak += dt
	else:
		_off_streak = 0.0

	if max_progress >= _stuck_ref + stuck_min_progress:
		_stuck_ref = max_progress
		_stuck_timer = 0.0
	else:
		_stuck_timer += dt

	if progress >= length:
		status = Status.FINISHED
		lap_time = time
	elif _off_streak > off_track_limit:
		status = Status.OFF_TRACK
	elif max_progress - progress > wrong_way_limit:
		status = Status.WRONG_WAY
	elif _stuck_timer > stuck_time:
		status = Status.STUCK
	elif time >= time_limit:
		status = Status.TIMEOUT
	return status == Status.RUNNING


func progress_fraction() -> float:
	return clampf(max_progress / _track.geometry.length, 0.0, 1.0)


func average_speed() -> float:
	return speed_sum / ticks if ticks > 0 else 0.0


## Steering change per second (0 = perfectly smooth).
func oscillation_rate() -> float:
	return steer_oscillation / time if time > 0.0 else 0.0


func compute_fitness() -> float:
	return score(to_result(), _car.physics.max_forward_speed, time_limit)


## Same keys as SimCore::get_car.
func to_result() -> Dictionary:
	return {"status": status, "progress": progress, "max_progress": max_progress, "time": time,
		"lap_time": lap_time, "off_track_time": off_track_time, "crashes": crashes, "scrapes": scrapes,
		"steer_osc": steer_oscillation, "avg_speed": average_speed(), "length": _track.geometry.length}


## Fitness from a result dictionary. Finished laps always score >= 1600,
## unfinished at most 1050, so a completed lap always outranks a partial one.
static func score(r: Dictionary, max_speed: float, p_time_limit: float) -> float:
	var length: float = maxf(float(r.length), 1.0)
	var frac: float = clampf(float(r.max_progress) / length, 0.0, 1.0)
	var t: float = float(r.time)
	var osc_rate: float = float(r.steer_osc) / t if t > 0.0 else 0.0
	var st: int = int(r.status)
	if st == Status.FINISHED:
		var time_bonus: float = 1000.0 * clampf(1.0 - float(r.lap_time) / p_time_limit, 0.0, 1.0)
		var smooth: float = 100.0 * clampf(1.0 - osc_rate / 4.0, 0.0, 1.0)
		var penalty: float = minf(int(r.scrapes) * 5.0 + float(r.off_track_time) * 20.0, FINISH_MAX_PENALTY)
		return FINISH_BASE + time_bonus + smooth - penalty
	var f: float = frac * PROGRESS_SCORE
	f += SPEED_SCORE * frac * clampf(float(r.avg_speed) / max_speed, 0.0, 1.0) # Speed only counts with progress.
	f -= float(r.off_track_time) * 10.0
	f -= maxf(float(r.max_progress) - float(r.progress), 0.0) * 0.05 # Backward driving.
	f -= minf(osc_rate, 10.0) * 2.0 * frac
	if st == Status.CRASHED:
		f -= 25.0
	return clampf(f, 0.0, PROGRESS_SCORE + SPEED_SCORE)


func _track_distance() -> float:
	var g: TrackGeometry = _track.geometry
	var i: int = _car.get_track_index()
	if i < 0:
		i = g.get_closest_segment(_track.to_local(_car.global_position))
	return g.get_track_distance(_track.to_local(_car.global_position), i)
