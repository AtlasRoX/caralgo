class_name StatisticsPanel
extends VBoxContainer
## Live training metrics, all read from the session.

var dash: TrainingDashboard
var _values: Dictionary = {}
const KEYS: Array[String] = ["Generation", "Population", "Active cars", "Eliminated", "Completed laps",
	"Best fitness (last gen)", "Average fitness (last gen)", "Best lap (last gen)", "Record lap",
	"Best ever fitness", "Sim time trained", "Real time", "Effective speed", "Trial", "Backend", "Experiment"]


func setup(d: TrainingDashboard) -> void:
	dash = d
	add_child(UITheme.heading("Training statistics"))
	var grid := GridContainer.new()
	grid.columns = 2
	for k in KEYS:
		grid.add_child(UITheme.label(k, UITheme.MUTED, 12))
		var v := UITheme.label("—", UITheme.TEXT, 13)
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(v)
		_values[k] = v
	add_child(UITheme.card(grid))


var _last_sim: float = 0.0
var _last_real: float = 0.0
var _eff: float = 0.0


func refresh() -> void:
	var s: GenerationManager = dash.session
	var live: Dictionary = s.live_counts()
	var last: Dictionary = s.history[-1] if s.history.size() > 0 else {}
	var now: float = Time.get_ticks_msec() / 1000.0
	if now - _last_real > 1.0:
		_eff = (s.training_seconds - _last_sim) / (now - _last_real) if _last_real > 0.0 else 0.0
		_last_sim = s.training_seconds
		_last_real = now
	_put("Generation", str(s.generation))
	_put("Population", str(s.genomes.size()))
	_put("Active cars", "%d / %d" % [live.alive, live.total])
	_put("Eliminated", str(live.eliminated))
	_put("Completed laps", "%d (this trial)  •  %s (last gen)" % [live.finished, str(last.get("completed_laps", "—"))])
	_put("Best fitness (last gen)", "%.1f" % last.best_fitness if last else "—")
	_put("Average fitness (last gen)", "%.1f" % last.average_fitness if last else "—")
	_put("Best lap (last gen)", UITheme.fmt_time(last.get("best_lap_time", -1.0)) if last else "—")
	_put("Record lap", UITheme.fmt_time(s.record_lap_time))
	_put("Best ever fitness", "%.1f (gen %d)" % [s.best_ever_fitness, s.best_ever_generation] if s.best_ever_fitness > 0 else "—")
	_put("Sim time trained", UITheme.fmt_time(s.training_seconds))
	_put("Real time", UITheme.fmt_time(s.wall_seconds))
	_put("Effective speed", "%.1fx (target %sx)" % [_eff, str(s.sim_speed)] if s.state == GenerationManager.State.RUNNING else "—")
	_put("Trial", "%s %s (%.1f / %.0f s)" % [s.job_kind, s.current_track_name, s.job_elapsed, s.job_time_limit] if s.job_count > 0 else "—")
	_put("Backend", s.backend.backend_name() if s.backend else ("native C++" if NativeBackend.is_available() else "GDScript"))
	_put("Experiment", str(s.experiment.get("name", "—")))


func _put(k: String, v: String) -> void:
	_values[k].text = v
