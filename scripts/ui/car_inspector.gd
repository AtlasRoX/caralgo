class_name CarInspector
extends VBoxContainer
## Selected (or best) car details: fitness, speed, progress, sensors, outputs.

var dash: TrainingDashboard
var _title: Label
var _info: Label
var _bars: Control
var _sensors := PackedFloat32Array()
var _outputs := PackedFloat32Array()


func setup(d: TrainingDashboard) -> void:
	dash = d
	add_child(UITheme.heading("Car inspector"))
	var row := UITheme.hbox([
		UITheme.button("Inspect best", func() -> void: dash.select_car(dash.session.best_live_car())),
		UITheme.button("Follow", func() -> void: dash.set_camera_mode(TrainingDashboard.CameraMode.FOLLOW_SELECTED)),
		UITheme.button("Clear", func() -> void: dash.select_car(-1)),
	])
	add_child(row)
	var box := VBoxContainer.new()
	_title = UITheme.label("Click a car in the view to inspect it.", UITheme.MUTED)
	box.add_child(_title)
	_info = UITheme.label("", UITheme.TEXT, 12)
	box.add_child(_info)
	_bars = Control.new()
	_bars.custom_minimum_size = Vector2(0, 120)
	_bars.draw.connect(_draw_bars)
	box.add_child(_bars)
	add_child(UITheme.card(box))


func refresh() -> void:
	var s: GenerationManager = dash.session
	var i: int = dash.selected_car
	if i < 0 or s.backend == null or i >= s.job_count:
		_title.text = "Click a car in the view (or Inspect best)."
		_info.text = ""
		_sensors = PackedFloat32Array()
		_outputs = PackedFloat32Array()
		_bars.queue_redraw()
		return
	var r: Dictionary = s.backend.result(i)
	_sensors = s.backend.sensors(i)
	_outputs = s.backend.outputs(i)
	var st: int = int(r.status)
	_title.text = "Car #%d  •  %s" % [i, FitnessEvaluator.STATUS_NAMES[st]]
	_title.add_theme_color_override("font_color", UITheme.GOOD if st <= 1 else UITheme.BAD)
	var prog: float = float(r.max_progress) / maxf(float(r.length), 1.0)
	var origin: int = s.origin_of(i)
	_info.text = "\n".join([
		"Fitness (live)   %.1f" % s.live_fitness(i),
		"Speed            %.0f px/s   drift %.2f" % [float(r.speed), float(r.drift)],
		"Track progress   %.1f %%" % (prog * 100.0),
		"Lap              %s" % ("completed in " + UITheme.fmt_time(float(r.lap_time)) if st == 1 else "not completed"),
		"Generation origin %s" % (str(origin) if origin > 0 else "—"),
		"Controls  steer %+.2f  thr %.2f  brk %.2f  hb %.2f" % [float(r.steering), float(r.throttle), float(r.brake), float(r.handbrake)],
	])
	_bars.queue_redraw()


func _draw_bars() -> void:
	var font: Font = get_theme_default_font()
	var w: float = _bars.size.x
	if _sensors.is_empty():
		return
	_bars.draw_string(font, Vector2(0, 12), "Sensors", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UITheme.MUTED)
	var bw: float = (w * 0.6) / _sensors.size()
	for k in _sensors.size():
		var h: float = 70.0 * _sensors[k]
		var col: Color = UITheme.BAD.lerp(UITheme.GOOD, _sensors[k])
		_bars.draw_rect(Rect2(k * bw, 90 - h, bw - 3, h), col)
		_bars.draw_string(font, Vector2(k * bw, 104), "%.2f" % _sensors[k], HORIZONTAL_ALIGNMENT_LEFT, bw, 9, UITheme.MUTED)
	var ox: float = w * 0.64
	_bars.draw_string(font, Vector2(ox, 12), "Network outputs", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UITheme.MUTED)
	var names: Array[String] = ["steer", "throttle", "brake", "hbrake"]
	for k in mini(_outputs.size(), 4):
		var y: float = 24 + k * 22
		var v: float = _outputs[k]
		var cx: float = ox + (w - ox) * 0.5
		_bars.draw_rect(Rect2(ox, y, w - ox, 12), UITheme.BG)
		_bars.draw_rect(Rect2(cx, y, (w - ox) * 0.5 * v, 12), UITheme.ACCENT if v >= 0 else UITheme.WARN)
		_bars.draw_string(font, Vector2(ox, y + 22), "%s %+.2f" % [names[k], v], HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.MUTED)
