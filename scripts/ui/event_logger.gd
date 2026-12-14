class_name EventLogger
extends VBoxContainer
## Live event log with bounded history. Per-car events are aggregated for
## large populations so the log stays readable and cheap.

const MAX_LINES := 400
const COLORS := {"error": "d9686a", "record": "d9a650", "generation": "5b8def", "evolution": "8a909c",
	"state": "53b8c4", "config": "b07ad9", "checkpoint": "4caf7d", "model": "4caf7d", "eval": "53b8c4",
	"validation": "b07ad9", "car": "8a909c", "info": "8a909c", "help": "d9dce3", "session": "5b8def", "strategy": "b07ad9"}

var dash: TrainingDashboard
var _text: RichTextLabel
var _lines: Array[String] = []
var _dirty: bool = false
var _car_finished: int = 0
var _car_eliminated: int = 0
var _show_cars: CheckButton


func setup(d: TrainingDashboard) -> void:
	dash = d
	_show_cars = UITheme.toggle("Per-car events", func(_on: bool) -> void: pass, false)
	add_child(UITheme.hbox([UITheme.heading("Event log"), _show_cars,
		UITheme.button("Clear", clear, "Clear the log history")]))
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.scroll_following = true
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text.selection_enabled = true
	add_child(_text)
	var s: GenerationManager = d.session
	s.log_event.connect(add_line)
	s.car_event.connect(_on_car_event)
	s.generation_started.connect(func(_g: int, _t: Array) -> void: _flush_car_summary())
	s.trial_started.connect(func(kind: String, tn: String, idx: int, total: int) -> void:
		_flush_car_summary()
		if total > 1:
			add_line("info", "Trial %s %d/%d on %s." % [kind, idx, total, tn]))


func add_line(kind: String, text: String) -> void:
	var t: String = Time.get_time_string_from_system()
	_lines.append("[color=#5c6270]%s[/color] [color=#%s]%s[/color]" % [t, COLORS.get(kind, "d9dce3"), text.replace("[", "[lb]")])
	if _lines.size() > MAX_LINES:
		_lines = _lines.slice(-MAX_LINES)
	_dirty = true


func _on_car_event(i: int, status: int) -> void:
	if status == FitnessEvaluator.Status.FINISHED:
		_car_finished += 1
		if _show_cars.button_pressed or _car_finished <= 3:
			add_line("car", "Car #%d completed the track." % i)
	elif status != FitnessEvaluator.Status.RUNNING and status != FitnessEvaluator.Status.PARKED:
		_car_eliminated += 1
		if _show_cars.button_pressed:
			add_line("car", "Car #%d eliminated: %s." % [i, FitnessEvaluator.STATUS_NAMES[status]])


func _flush_car_summary() -> void:
	if _car_finished + _car_eliminated > 0:
		add_line("car", "Trial summary: %d completed, %d eliminated." % [_car_finished, _car_eliminated])
	_car_finished = 0
	_car_eliminated = 0


func clear() -> void:
	_lines.clear()
	_dirty = true


func _process(_d: float) -> void:
	if _dirty and is_visible_in_tree():
		_dirty = false
		_text.text = "\n".join(_lines)
