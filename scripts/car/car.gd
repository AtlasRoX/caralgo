class_name Car
extends CharacterBody2D
## Physical car body. Controlled ONLY through set_controls(); any source
## (keyboard, AI, replay) drives it the same way. Dynamics live in CarPhysics.

signal off_track_changed(is_off_track: bool)
signal collided(impact_speed: float)

@export var physics: CarPhysics
@export var body_color: Color = Color(0.9, 0.2, 0.15)

@export_group("Surface")
@export var offroad_grip: float = 0.55
@export var offroad_drag: float = 5.0

@export_group("Walls")
## Fraction of tangential speed kept after scraping a wall.
@export_range(0.0, 1.0) var wall_friction: float = 0.85
## Fraction of normal impact speed bounced back.
@export_range(0.0, 1.0) var wall_restitution: float = 0.25

@export_group("Debug")
@export var debug_draw: bool = false

var controls := CarPhysics.Controls.new()
var state := CarPhysics.State.new()
var is_off_track: bool = false
var track: Track
## Controller currently allowed to drive (keyboard, AI, ...). Controllers check
## this before calling set_controls so two never drive at once.
var active_controller: Object

var _track_index: int = -1

@onready var sensors: CarSensors = get_node_or_null("Sensors") as CarSensors


func _ready() -> void:
	if physics == null:
		physics = CarPhysics.new()
	motion_mode = MOTION_MODE_FLOATING
	if track == null:
		track = get_tree().get_first_node_in_group(Track.GROUP) as Track
	state.rotation = rotation


## The single control interface. throttle/steering -1..1, brake/handbrake 0..1.
func set_controls(throttle: float, steering: float, brake: float = 0.0, handbrake: float = 0.0) -> void:
	controls.set_values(throttle, steering, brake, handbrake)


## Hand control to one controller; neutral controls on switch.
func claim_control(controller: Object) -> void:
	if active_controller == controller:
		return
	active_controller = controller
	controls.set_values(0.0, 0.0, 0.0, 0.0)


func reset_to(xform: Transform2D) -> void:
	global_transform = xform
	state = CarPhysics.State.new()
	state.rotation = rotation
	velocity = Vector2.ZERO
	controls.set_values(0.0, 0.0, 0.0, 0.0)
	_track_index = -1
	_update_track_state()


func get_speed() -> float:
	return state.velocity.length()


func get_drift_intensity() -> float:
	return state.drift


## Heading in radians (world), 0 = +X.
func get_heading() -> float:
	return global_rotation


## Normalized distance sensor values (0 = touching, 1 = clear). Empty if no sensors.
func get_sensor_readings() -> PackedFloat32Array:
	return sensors.get_sensor_readings() if sensors else PackedFloat32Array()


## Distance (px) from car center to the left and right road edges, measured
## across the track. Negative = beyond that edge. Zero vector if no track.
func get_boundary_distances() -> Vector2:
	if track == null or not track.geometry.is_valid() or _track_index < 0:
		return Vector2.ZERO
	var g: TrackGeometry = track.geometry
	var local: Vector2 = track.to_local(global_position)
	var lateral: float = (local - g.centerline[_track_index]).dot(g.normals[_track_index])
	var half: float = g.road_width * 0.5
	return Vector2(half - lateral, half + lateral)


## Index of the centerline segment the car is tracked on (-1 = unknown).
func get_track_index() -> int:
	return _track_index


func _physics_process(delta: float) -> void:
	var grip: float = offroad_grip if is_off_track else 1.0
	var drag: float = offroad_drag if is_off_track else 1.0
	state.rotation = rotation
	physics.step(state, controls, grip, drag, delta)
	rotation = state.rotation
	velocity = state.velocity

	var pre_velocity: Vector2 = velocity
	if move_and_slide():
		var normal: Vector2 = get_last_slide_collision().get_normal()
		var impact: float = maxf(-pre_velocity.dot(normal), 0.0)
		velocity = velocity * wall_friction + normal * impact * wall_restitution
		state.angular_velocity *= 0.5
		collided.emit(impact)
	state.velocity = velocity
	_update_track_state()


func _update_track_state() -> void:
	if track == null or not track.geometry.is_valid():
		return
	var local: Vector2 = track.to_local(global_position)
	_track_index = track.geometry.find_closest_segment(local, _track_index)
	var off: bool = track.geometry.distance_to_segment(local, _track_index) > track.geometry.road_width * 0.5
	if off != is_off_track:
		is_off_track = off
		off_track_changed.emit(off)
