class_name AnalyticsPanel
extends VBoxContainer
## Generation charts built from session.history; updated once per generation.

var dash: TrainingDashboard
var _fitness: LineChart
var _laps: LineChart
var _rate: LineChart
var _val: LineChart
var _summary: Label
var _cmp_a: SpinBox
var _cmp_b: SpinBox
var _cmp: Label


func setup(d: TrainingDashboard) -> void:
	dash = d
	add_child(UITheme.heading("Generation analytics"))
	_fitness = LineChart.new()
	_fitness.title = "Fitness per generation"
	_fitness.custom_minimum_size.y = 170
	_laps = LineChart.new()
	_laps.title = "Best lap time (s)"
	_laps.value_format = "%.2f"
	_laps.higher_is_better = false
	_rate = LineChart.new()
	_rate.title = "Lap completion rate (%)"
	_rate.value_format = "%.0f"
	_val = LineChart.new()
	_val.title = "Validation (held-out tracks)"
	_val.value_format = "%.2f"
	for c in [_fitness, _laps, _rate, _val]:
		add_child(c)
	_summary = UITheme.label("", UITheme.TEXT, 12)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD
	add_child(UITheme.card(_summary))
	add_child(UITheme.heading("Compare generations"))
	_cmp_a = UITheme.spin(1, 1, 1, 1)
	_cmp_b = UITheme.spin(1, 1, 1, 1)
	_cmp_a.value_changed.connect(func(_v: float) -> void: _compare())
	_cmp_b.value_changed.connect(func(_v: float) -> void: _compare())
	add_child(UITheme.hbox([UITheme.label("Gen"), _cmp_a, UITheme.label("vs"), _cmp_b]))
	_cmp = UITheme.label("", UITheme.TEXT, 12)
	add_child(UITheme.card(_cmp))
	dash.session.validation_finished.connect(func(_s: Dictionary) -> void: refresh())
	refresh()


func refresh() -> void:
	var h: Array[Dictionary] = dash.session.history
	var best := PackedFloat32Array()
	var avg := PackedFloat32Array()
	var lap := PackedFloat32Array()
	var rate := PackedFloat32Array()
	for st in h:
		best.append(st.best_fitness)
		avg.append(st.average_fitness)
		lap.append(st.best_lap_time if st.best_lap_time > 0 else NAN)
		rate.append(st.get("completion_rate", 0.0) * 100.0)
	_fitness.set_series([{"name": "best", "color": UITheme.SERIES[0], "values": best},
		{"name": "avg", "color": UITheme.SERIES[1], "values": avg}])
	_laps.set_series([{"name": "lap", "color": UITheme.SERIES[2], "values": lap}])
	_rate.set_series([{"name": "completed", "color": UITheme.SERIES[1], "values": rate}])
	var vgen := PackedFloat32Array()
	var vcomp := PackedFloat32Array()
	vgen.resize(h.size())
	vgen.fill(NAN)
	vcomp.resize(h.size())
	vcomp.fill(NAN)
	for v in dash.session.experiment.get("validation_results", []):
		var g: int = int(v.generation) - 1
		if g >= 0 and g < h.size():
			vgen[g] = v.generalization_score
			vcomp[g] = v.completion_rate
	_val.set_series([{"name": "generalization", "color": UITheme.SERIES[3], "values": vgen},
		{"name": "completion", "color": UITheme.SERIES[5], "values": vcomp}])
	_cmp_a.max_value = maxi(h.size(), 1)
	_cmp_b.max_value = maxi(h.size(), 1)
	if h.size() > 0 and _cmp_b.value < h.size():
		_cmp_b.value = h.size()
	if h.is_empty():
		_summary.text = "Charts update when a generation finishes."
		return
	var bi: int = 0
	for i in h.size():
		if h[i].best_fitness > h[bi].best_fitness:
			bi = i
	var n: int = mini(5, h.size())
	var recent: float = 0.0
	var early: float = 0.0
	for i in n:
		recent += h[h.size() - 1 - i].average_fitness / n
		early += h[i].average_fitness / n
	var trend: String = "improving" if recent > early * 1.05 else ("flat" if recent > early * 0.95 else "declining")
	_summary.text = "Current generation: %d\nBest generation: %d (fitness %.1f)\nAverage fitness trend (first %d vs last %d gens): %.1f → %.1f (%s)\nMutation strength now: %.3f" % [
		h.size(), bi + 1, h[bi].best_fitness, n, n, early, recent, trend, h[-1].mutation_strength]
	_compare()


func _compare() -> void:
	var h: Array[Dictionary] = dash.session.history
	if h.is_empty():
		_cmp.text = ""
		return
	var a: Dictionary = h[clampi(int(_cmp_a.value) - 1, 0, h.size() - 1)]
	var b: Dictionary = h[clampi(int(_cmp_b.value) - 1, 0, h.size() - 1)]
	var rows: PackedStringArray = []
	for k in ["best_fitness", "average_fitness", "completed_laps", "completion_rate", "best_lap_time", "eliminated"]:
		var va: float = float(a.get(k, 0))
		var vb: float = float(b.get(k, 0))
		rows.append("%-16s %10.2f %10.2f   %+.2f" % [k, va, vb, vb - va])
	_cmp.text = "\n".join(rows)
