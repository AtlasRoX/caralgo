class_name TrainingDashboard
extends Node2D
## Training dashboard root: simulation view (world) + docked UI.
## Panels only use the GenerationManager's public API and signals.

enum CameraMode { OVERVIEW, FOLLOW_BEST, FOLLOW_SELECTED, FREE }
const CAMERA_NAMES: Array[String] = ["Full track", "Follow best", "Follow selected", "Free"]
const UI_REFRESH := 0.2
const SIDEBAR_WIDTH := 430

@onready var track: Track = $Track
@onready var session: GenerationManager = $Session
@onready var camera: CameraController = $Camera
@onready var overlay: Node2D = $Overlay

var selected_car: int = -1
var camera_mode: int = CameraMode.OVERVIEW
var show_sensors: bool = false
var show_labels: bool = false
var show_debug: bool = false
var render_enabled: bool = true

var ui: Control
var tabs: TabContainer
var stats_panel: StatisticsPanel
var controls: ControlsPanel
var analytics: AnalyticsPanel
var inspector: CarInspector
var logger: EventLogger
var config_panel: ConfigPanel
var tracks_panel: TracksPanel
var models_panel: ModelsPanel
var _refresh_timer: float = 0.0
var _press_pos: Vector2 = Vector2.INF


func _ready() -> void:
	Storage.ensure_dirs()
	var cleaned: int = Storage.cleanup_temp_files()
	track.track_data = TrackLibrary.load_selected()
	camera.fit_margin = 0.04
	track.track_built.connect(func(_g: TrackGeometry) -> void:
		if camera_mode == CameraMode.OVERVIEW:
			_fit_view())
	_build_ui()
	overlay.set_script(preload("res://scripts/ui/sim_overlay.gd"))
	overlay.dash = self
	session.state_changed.connect(func(_s: int) -> void: controls.refresh())
	session.generation_finished.connect(func(_st: Dictionary) -> void: analytics.refresh(); tracks_panel.refresh_breakdown())
	logger.add_line("info", "Dashboard ready. Native core: %s. Data folder: %s" % [
		"yes" if NativeBackend.is_available() else "NO (GDScript fallback)", ProjectSettings.globalize_path("user://")])
	if cleaned > 0:
		logger.add_line("info", "Removed %d leftover temporary file(s) from an interrupted save." % cleaned)
	if ModelLibrary.list().is_empty() and ExperimentStore.list().is_empty():
		logger.add_line("help", "First run: set population and tracks in Config / Tracks, then press Start. Click a car to inspect it; mouse wheel zooms, drag pans.")
	_fit_view.call_deferred()


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	ui = Control.new()
	ui.theme = UITheme.get_theme()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui)
	controls = ControlsPanel.new()
	controls.setup(self)
	ui.add_child(controls)
	controls.anchor_left = 0.0
	controls.anchor_right = 1.0
	controls.anchor_top = 0.0
	controls.anchor_bottom = 0.0
	controls.offset_left = 0.0
	controls.offset_top = 0.0
	controls.offset_right = -SIDEBAR_WIDTH
	controls.offset_bottom = 46.0
	var side := PanelContainer.new()
	ui.add_child(side)
	side.anchor_left = 1.0
	side.anchor_right = 1.0
	side.anchor_top = 0.0
	side.anchor_bottom = 1.0
	side.offset_left = -SIDEBAR_WIDTH
	side.offset_right = 0.0
	side.offset_top = 0.0
	side.offset_bottom = 0.0
	tabs = TabContainer.new()
	side.add_child(tabs)
	var overview := VBoxContainer.new()
	overview.name = "Overview"
	stats_panel = StatisticsPanel.new()
	stats_panel.setup(self)
	inspector = CarInspector.new()
	inspector.setup(self)
	overview.add_child(UITheme.scroll(UITheme.vbox([stats_panel, inspector])))
	tabs.add_child(overview)
	analytics = AnalyticsPanel.new()
	analytics.name = "Analytics"
	analytics.setup(self)
	tabs.add_child(UITheme.scroll(analytics))
	tabs.get_child(1).name = "Analytics"
	config_panel = ConfigPanel.new()
	config_panel.setup(self)
	var cs := UITheme.scroll(config_panel)
	cs.name = "Config"
	tabs.add_child(cs)
	tracks_panel = TracksPanel.new()
	tracks_panel.setup(self)
	var ts := UITheme.scroll(tracks_panel)
	ts.name = "Tracks"
	tabs.add_child(ts)
	models_panel = ModelsPanel.new()
	models_panel.setup(self)
	var ms := UITheme.scroll(models_panel)
	ms.name = "Models"
	tabs.add_child(ms)
	logger = EventLogger.new()
	logger.name = "Log"
	logger.setup(self)
	tabs.add_child(logger)


func _process(delta: float) -> void:
	_refresh_timer += delta
	if _refresh_timer >= UI_REFRESH:
		_refresh_timer = 0.0
		stats_panel.refresh()
		inspector.refresh()
		controls.refresh_live()
		_update_camera()
		overlay.queue_redraw()


func _update_camera() -> void:
	match camera_mode:
		CameraMode.FOLLOW_BEST:
			var b: int = session.best_live_car()
			if b >= 0:
				_follow_index(b)
		CameraMode.FOLLOW_SELECTED:
			if selected_car >= 0:
				_follow_index(selected_car)


func _follow_index(i: int) -> void:
	if session.backend == null or i >= session.job_count:
		return
	camera.follow_target = null
	camera._target_position = session.backend.car_position(i)


func set_camera_mode(mode: int) -> void:
	camera_mode = mode
	if mode == CameraMode.OVERVIEW:
		_fit_view()
	elif mode != CameraMode.FREE and camera._target_zoom < 0.5:
		camera._target_zoom = 0.9
	controls.refresh()


func _fit_view() -> void:
	# Fit track into the area left of the sidebar.
	var rect: Rect2 = track.get_bounds(40.0)
	var view: Vector2 = get_viewport_rect().size - Vector2(SIDEBAR_WIDTH, 60)
	var z: float = minf(view.x / rect.size.x, view.y / rect.size.y)
	camera._target_zoom = clampf(z, camera.min_zoom, camera.max_zoom)
	camera._target_position = rect.get_center() + Vector2(SIDEBAR_WIDTH * 0.5, -30) / camera._target_zoom


func select_car(i: int) -> void:
	selected_car = i
	if i >= 0 and camera_mode == CameraMode.OVERVIEW:
		pass
	inspector.refresh()


func set_render(on: bool) -> void:
	render_enabled = on
	track.visible = on
	overlay.visible = on
	if session.backend:
		session.backend.set_visible(on)


func set_debug(on: bool) -> void:
	show_debug = on
	track.set_collision_debug(on)
	if session.backend:
		session.backend.set_debug(show_sensors, on)


func set_labels(on: bool) -> void:
	show_labels = on
	preload("res://scripts/car/car_visual.gd").show_labels = on


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_press_pos = event.position
		elif _press_pos != Vector2.INF and event.position.distance_to(_press_pos) < 5.0:
			_pick_car(get_global_mouse_position())
			_press_pos = Vector2.INF
	elif event is InputEventMouseMotion and event.button_mask != 0 and camera_mode != CameraMode.FREE and _press_pos.distance_to(event.position) > 5.0:
		camera_mode = CameraMode.FREE
		controls.refresh()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				controls.toggle_pause()
			KEY_F:
				set_camera_mode(CameraMode.OVERVIEW)
			KEY_B:
				set_camera_mode(CameraMode.FOLLOW_BEST)
			KEY_PAGEUP:
				controls.change_speed(1)
			KEY_PAGEDOWN:
				controls.change_speed(-1)
			KEY_ESCAPE:
				get_tree().change_scene_to_file("res://scenes/menu.tscn")


func _pick_car(world: Vector2) -> void:
	if session.backend == null:
		return
	var best: int = -1
	var best_d: float = 40.0 / camera.zoom.x
	for i in session.job_count:
		var d: float = session.backend.car_position(i).distance_to(world)
		if d < best_d:
			best_d = d
			best = i
	if best >= 0:
		select_car(best)
		logger.add_line("info", "Selected car #%d." % best)


# --- Dialog helpers -----------------------------------------------------------------

func confirm(text: String, on_ok: Callable) -> void:
	var d := ConfirmationDialog.new()
	d.dialog_text = text
	d.theme = UITheme.get_theme()
	d.confirmed.connect(on_ok)
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	ui.add_child(d)
	d.popup_centered(Vector2i(420, 140))


func notify(text: String, title: String = "Notice") -> void:
	var d := AcceptDialog.new()
	d.title = title
	d.dialog_text = text
	d.theme = UITheme.get_theme()
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	ui.add_child(d)
	d.popup_centered(Vector2i(460, 160))


func prompt(text: String, default: String, on_ok: Callable) -> void:
	var d := ConfirmationDialog.new()
	d.title = text
	d.theme = UITheme.get_theme()
	var e := LineEdit.new()
	e.text = default
	d.add_child(e)
	d.register_text_enter(e)
	d.confirmed.connect(func() -> void: on_ok.call(e.text.strip_edges()))
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	ui.add_child(d)
	d.popup_centered(Vector2i(420, 110))
	e.grab_focus()
	e.select_all()


func pick_file(save: bool, filter: String, on_path: Callable, default_name: String = "") -> void:
	var d := FileDialog.new()
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.file_mode = FileDialog.FILE_MODE_SAVE_FILE if save else FileDialog.FILE_MODE_OPEN_FILE
	d.filters = PackedStringArray([filter])
	d.current_dir = ProjectSettings.globalize_path(Storage.DIR_EXPORTS)
	if default_name != "":
		d.current_file = default_name
	d.use_native_dialog = true
	d.file_selected.connect(on_path)
	d.file_selected.connect(func(_p: String) -> void: d.queue_free())
	d.canceled.connect(d.queue_free)
	ui.add_child(d)
	d.popup_centered(Vector2i(800, 500))
