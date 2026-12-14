class_name ConfigPanel
extends VBoxContainer
## Population / genetics / evaluation settings. "Live" settings apply to the
## next generation; settings marked ↻ require a new session.

var dash: TrainingDashboard
var _f: Dictionary = {}
var _status: Label


func setup(d: TrainingDashboard) -> void:
	dash = d
	var c := TrainingConfig.new()
	add_child(UITheme.heading("Population (↻ = needs new session)"))
	_grid([
		["population_size", "↻ Population size", UITheme.spin(2, 20000, 1, c.population_size)],
		["hidden_layers", "↻ Hidden layers", _line("12,8")],
		["seed", "↻ Random seed", UITheme.spin(0, 2147483647, 1, c.seed)],
		["sensor_interval", "↻ Sensor every N ticks", UITheme.spin(1, 10, 1, 1)],
		["decision_interval", "↻ Decide every N ticks", UITheme.spin(1, 10, 1, 1)],
	])
	add_child(UITheme.heading("Genetics (live)"))
	_grid([
		["elite_fraction", "Elite %", UITheme.spin(0, 50, 0.5, c.elite_fraction * 100.0, "%")],
		["selection", "Selection", UITheme.options(["Tournament", "Fitness-proportionate"], c.selection)],
		["tournament_size", "Tournament size", UITheme.spin(2, 50, 1, c.tournament_size)],
		["crossover_method", "Crossover", UITheme.options(["Uniform", "Arithmetic"], c.crossover_method)],
		["crossover_rate", "Crossover rate", UITheme.spin(0, 1, 0.05, c.crossover_rate)],
		["mutation_rate", "Mutation rate", UITheme.spin(0, 1, 0.01, c.mutation_rate)],
		["mutation_strength", "Mutation strength", UITheme.spin(0.01, 5, 0.01, c.mutation_strength)],
		["adaptive_mutation", "Adaptive mutation", _check(c.adaptive_mutation)],
		["immigrant_fraction", "Random immigrants %", UITheme.spin(0, 30, 1, c.immigrant_fraction * 100.0, "%")],
	])
	add_child(UITheme.heading("Evaluation (live)"))
	_grid([
		["generation_time_limit", "Max generation time", UITheme.spin(5, 3600, 5, c.generation_time_limit, " s")],
		["stuck_time", "Stuck after", UITheme.spin(0.5, 60, 0.5, c.stuck_time, " s")],
		["stuck_min_progress", "…with progress below", UITheme.spin(1, 1000, 5, c.stuck_min_progress, " px")],
		["crash_impact", "Crash impact", UITheme.spin(10, 2000, 10, c.crash_impact, " px/s")],
		["off_track_limit", "Off-track limit", UITheme.spin(0.1, 30, 0.1, c.off_track_limit, " s")],
		["checkpoint_interval", "Auto checkpoint every", UITheme.spin(0, 1000, 1, c.checkpoint_interval, " gens")],
		["max_generations", "Stop after (0 = never)", UITheme.spin(0, 100000, 1, 0, " gens")],
	])
	_status = UITheme.label("", UITheme.MUTED, 12)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	add_child(UITheme.hbox([UITheme.button("Apply to running session", _apply), UITheme.button("Defaults", _defaults)]))
	add_child(_status)


func _grid(rows: Array) -> void:
	var g := GridContainer.new()
	g.columns = 2
	for r in rows:
		var l := UITheme.label(r[1], UITheme.MUTED, 12)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g.add_child(l)
		g.add_child(r[2])
		_f[r[0]] = r[2]
	add_child(UITheme.card(g))


func _line(text: String) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.custom_minimum_size.x = 110
	return e


func _check(on: bool) -> CheckBox:
	var b := CheckBox.new()
	b.button_pressed = on
	return b


## Builds a TrainingConfig from the form + Tracks tab.
func read_config() -> TrainingConfig:
	var c := TrainingConfig.new()
	for k in _f:
		var w: Control = _f[k]
		var v: Variant
		if w is SpinBox:
			v = w.value
		elif w is OptionButton:
			v = w.selected
		elif w is CheckBox:
			v = w.button_pressed
		elif w is LineEdit:
			var arr := PackedInt32Array()
			for p in w.text.split(",", false):
				arr.append(int(p.strip_edges()))
			v = arr
		if k in ["elite_fraction", "immigrant_fraction"]:
			v = float(v) / 100.0
		c.apply_dict({k: v})
	dash.tracks_panel.write_into(c)
	return c


func _apply() -> void:
	var cfg: TrainingConfig = read_config()
	var res: Dictionary = dash.session.apply_config(cfg)
	if not res.errors.is_empty():
		_status.text = "Rejected:\n• " + "\n• ".join(res.errors)
		_status.add_theme_color_override("font_color", UITheme.BAD)
		return
	_status.add_theme_color_override("font_color", UITheme.GOOD)
	_status.text = "Applied now: %s\nNeeds new session: %s" % [
		", ".join(res.applied) if res.applied.size() > 0 else "nothing",
		", ".join(res.deferred) if res.deferred.size() > 0 else "nothing"]


func _defaults() -> void:
	var c := TrainingConfig.new()
	(_f.population_size as SpinBox).value = c.population_size
	(_f.hidden_layers as LineEdit).text = "12,8"
	(_f.elite_fraction as SpinBox).value = c.elite_fraction * 100.0
	(_f.mutation_rate as SpinBox).value = c.mutation_rate
	(_f.mutation_strength as SpinBox).value = c.mutation_strength
	(_f.crossover_rate as SpinBox).value = c.crossover_rate
	(_f.generation_time_limit as SpinBox).value = c.generation_time_limit
	(_f.stuck_time as SpinBox).value = c.stuck_time
	_status.text = "Defaults restored in the form (not applied yet)."
