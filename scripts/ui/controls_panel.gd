class_name ControlsPanel
extends PanelContainer
## Top bar: session controls, speed, camera mode, view toggles.

var dash: TrainingDashboard
var _state: Label
var _start: Button
var _pause: Button
var _stop: Button
var _restart: Button
var _reset: Button
var _speed: OptionButton
var _cam: OptionButton
var _live: Label


func setup(d: TrainingDashboard) -> void:
	dash = d
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	add_child(row)
	var title := UITheme.label("CARALGO", UITheme.TEXT, 15)
	row.add_child(title)
	_state = UITheme.label("Idle", UITheme.MUTED)
	_state.custom_minimum_size.x = 80
	row.add_child(_state)
	_start = UITheme.button("Start", _on_start, "Start a new training session with the Config tab settings")
	_pause = UITheme.button("Pause", toggle_pause, "Pause / resume (Space)")
	_stop = UITheme.button("Stop", func() -> void: dash.session.stop(), "Stop after discarding the unfinished generation")
	_restart = UITheme.button("Restart gen", func() -> void: dash.session.restart_generation(), "Re-run the current generation with the same networks")
	_reset = UITheme.button("Reset", func() -> void: dash.confirm("Reset the session? Unsaved progress since the last checkpoint is lost (saved models and experiments stay).", dash.session.reset_session), "Clear the session")
	for b in [_start, _pause, _stop, _restart, _reset]:
		row.add_child(b)
	row.add_child(VSeparator.new())
	row.add_child(UITheme.button("−", func() -> void: change_speed(-1), "Slower (PgDn)"))
	var names: Array = []
	for s in GenerationManager.SPEEDS:
		names.append(("%sx" % str(s)).replace(".0x", "x"))
	_speed = UITheme.options(names, 1)
	_speed.item_selected.connect(func(i: int) -> void: dash.session.set_speed(GenerationManager.SPEEDS[i]))
	row.add_child(_speed)
	row.add_child(UITheme.button("+", func() -> void: change_speed(1), "Faster (PgUp)"))
	row.add_child(VSeparator.new())
	_cam = UITheme.options(TrainingDashboard.CAMERA_NAMES, 0)
	_cam.item_selected.connect(func(i: int) -> void: dash.set_camera_mode(i))
	row.add_child(_cam)
	var view := MenuButton.new()
	view.text = "View ▾"
	view.flat = false
	var pm: PopupMenu = view.get_popup()
	pm.add_check_item("Sensor rays", 0)
	pm.add_check_item("Car labels", 1)
	pm.add_check_item("Collision / debug", 2)
	pm.add_check_item("Render simulation", 3)
	pm.set_item_checked(3, true)
	pm.hide_on_checkable_item_selection = false
	pm.id_pressed.connect(_on_view.bind(pm))
	row.add_child(view)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_live = UITheme.label("", UITheme.MUTED, 12)
	row.add_child(_live)
	row.add_child(UITheme.button("Menu", func() -> void: dash.get_tree().change_scene_to_file("res://scenes/menu.tscn"), "Back to main menu (Esc)"))
	refresh()


func _on_view(id: int, pm: PopupMenu) -> void:
	pm.toggle_item_checked(id)
	var on: bool = pm.is_item_checked(id)
	if id == 0:
		dash.show_sensors = on
	elif id == 1:
		dash.set_labels(on)
	elif id == 2:
		dash.set_debug(on)
	elif id == 3:
		dash.set_render(on)


func _on_start() -> void:
	var s: GenerationManager = dash.session
	if s.state in [GenerationManager.State.RUNNING, GenerationManager.State.PAUSED]:
		return
	var cfg: TrainingConfig = dash.config_panel.read_config()
	var errs: Array[String] = cfg.validate()
	if not errs.is_empty():
		dash.notify("Cannot start:\n• " + "\n• ".join(errs), "Invalid configuration")
		return
	dash.prompt("Experiment name", "Run " + Storage.now().replace("T", " "), func(n: String) -> void:
		if s.start_session(cfg, n):
			dash.select_car(-1)
			dash.analytics.refresh())


func toggle_pause() -> void:
	var s: GenerationManager = dash.session
	if s.state == GenerationManager.State.RUNNING:
		s.pause()
	elif s.state in [GenerationManager.State.PAUSED, GenerationManager.State.STOPPED]:
		s.resume()


func change_speed(dir: int) -> void:
	var i: int = clampi(_speed.selected + dir, 0, GenerationManager.SPEEDS.size() - 1)
	_speed.select(i)
	dash.session.set_speed(GenerationManager.SPEEDS[i])


func refresh() -> void:
	var s: GenerationManager = dash.session
	var st: int = s.state
	_state.text = GenerationManager.STATE_NAMES[st]
	_state.add_theme_color_override("font_color", {0: UITheme.MUTED, 1: UITheme.GOOD, 2: UITheme.WARN, 3: UITheme.BAD, 4: UITheme.ACCENT}[st])
	var active: bool = st in [GenerationManager.State.RUNNING, GenerationManager.State.PAUSED]
	_start.disabled = active or st == GenerationManager.State.EVALUATING
	_pause.disabled = not (active or (st == GenerationManager.State.STOPPED and not s.genomes.is_empty()))
	_pause.text = "Pause" if st == GenerationManager.State.RUNNING else "Resume"
	_stop.disabled = not (active or st == GenerationManager.State.EVALUATING)
	_restart.disabled = not active
	_reset.disabled = st == GenerationManager.State.IDLE
	_cam.select(dash.camera_mode)


func refresh_live() -> void:
	var s: GenerationManager = dash.session
	var fps: int = Engine.get_frames_per_second()
	_live.text = "%s  •  %s  •  %d fps" % [s.current_track_name, s.job_kind if s.job_kind != "" else "—", fps]
