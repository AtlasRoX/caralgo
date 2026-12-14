class_name CameraController
extends Camera2D
## Smooth top-down camera: wheel zoom (toward cursor), mouse-drag pan,
## fit-to-track, optional follow target (for future cars).

@export var track_path: NodePath
@export var min_zoom: float = 0.08
@export var max_zoom: float = 4.0
@export var zoom_step: float = 1.15
@export var smoothing: float = 10.0
@export_range(0.0, 0.5) var fit_margin: float = 0.06
## Mouse buttons that pan the view by dragging.
@export var drag_buttons: Array[int] = [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]

var follow_target: Node2D

var _target_zoom: float = 1.0
var _target_position: Vector2 = Vector2.ZERO
var _dragging: bool = false
var _track: Track


func _ready() -> void:
	_target_position = global_position
	_track = get_node_or_null(track_path) as Track
	if _track:
		_track.track_built.connect(_on_track_built)
		fit_to_track(true)


func fit_to_track(instant: bool = false) -> void:
	if _track and _track.geometry.is_valid():
		fit_rect(_track.get_bounds(), instant)


func fit_rect(rect: Rect2, instant: bool = false) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var view: Vector2 = get_viewport_rect().size
	var z: float = minf(view.x / rect.size.x, view.y / rect.size.y) * (1.0 - fit_margin)
	_target_zoom = clampf(z, min_zoom, max_zoom)
	_target_position = rect.get_center()
	follow_target = null
	if instant:
		zoom = Vector2.ONE * _target_zoom
		global_position = _target_position


func follow(target: Node2D, target_zoom: float = -1.0) -> void:
	follow_target = target
	if target_zoom > 0.0:
		_target_zoom = clampf(target_zoom, min_zoom, max_zoom)


func zoom_at(screen_factor: float, world_point: Vector2) -> void:
	var new_zoom: float = clampf(_target_zoom * screen_factor, min_zoom, max_zoom)
	if is_instance_valid(follow_target):
		_target_zoom = new_zoom
		return
	_target_position = world_point + (_target_position - world_point) * (_target_zoom / new_zoom)
	_target_zoom = new_zoom


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_at(zoom_step, get_global_mouse_position())
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_at(1.0 / zoom_step, get_global_mouse_position())
		elif mb.button_index in drag_buttons:
			_dragging = mb.pressed
	elif event is InputEventMouseMotion and _dragging:
		var delta: Vector2 = (event as InputEventMouseMotion).relative / zoom.x
		_target_position -= delta
		global_position -= delta
		follow_target = null
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_F:
				fit_to_track()
			KEY_EQUAL, KEY_KP_ADD:
				zoom_at(zoom_step, _target_position)
			KEY_MINUS, KEY_KP_SUBTRACT:
				zoom_at(1.0 / zoom_step, _target_position)


func _process(delta: float) -> void:
	if is_instance_valid(follow_target):
		_target_position = follow_target.global_position

	var w: float = 1.0 - exp(-smoothing * delta)
	zoom = zoom.lerp(Vector2.ONE * _target_zoom, w)
	global_position = global_position.lerp(_target_position, w)


func _on_track_built(_geometry: TrackGeometry) -> void:
	if not is_instance_valid(follow_target):
		fit_to_track()
