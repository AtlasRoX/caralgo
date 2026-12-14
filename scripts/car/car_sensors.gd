class_name CarSensors
extends Node2D
## Distance sensors using direct physics-space ray queries (no RayCast2D nodes).
## Readings: 0.0 = hit right at the car, 1.0 = nothing within max_range.
## Calculation is independent of drawing: debug_visible only affects _draw.

signal readings_updated(readings: PackedFloat32Array)

enum Hit { NONE = 0, WALL = 1, CAR = 2, OTHER = 3 }

## Sensor angles in degrees relative to car forward. Negative = left.
@export var angles_degrees: PackedFloat32Array = PackedFloat32Array([0, -20, 20, -45, 45, -90, 90, -140, 140]):
	set(value):
		angles_degrees = value
		_rebuild_directions()
@export_range(10.0, 3000.0) var max_range: float = 600.0
## Layers sensors can see. Default: track walls (1) + cars (2).
@export_flags_2d_physics var collision_mask: int = 0b11
@export_flags_2d_physics var wall_layers: int = 0b01
@export_flags_2d_physics var car_layers: int = 0b10
## Update every N physics frames (1 = every frame). Phase is randomized per car.
@export_range(1, 30) var update_interval: int = 1
@export var debug_visible: bool = false:
	set(value):
		debug_visible = value
		queue_redraw()

var readings := PackedFloat32Array() ## Normalized 0..1 per sensor.
var distances := PackedFloat32Array() ## Pixels per sensor.
var hit_types := PackedByteArray() ## Hit enum per sensor.

var _dirs := PackedVector2Array() ## Local unit directions.
var _hit_points := PackedVector2Array() ## Local hit/end points (for drawing).
var _query := PhysicsRayQueryParameters2D.new()
var _frame: int = 0


func _ready() -> void:
	_rebuild_directions()
	_frame = randi() % update_interval
	var body := get_parent() as CollisionObject2D
	if body:
		_query.exclude = [body.get_rid()]
	_query.collide_with_areas = false
	update_now()


func sensor_count() -> int:
	return _dirs.size()


## Normalized readings, safe to keep (copy).
func get_sensor_readings() -> PackedFloat32Array:
	return readings.duplicate()


func _physics_process(_delta: float) -> void:
	_frame += 1
	if _frame >= update_interval:
		_frame = 0
		update_now()


func update_now() -> void:
	var space := get_world_2d().direct_space_state
	var xf: Transform2D = global_transform
	var origin: Vector2 = xf.origin
	_query.collision_mask = collision_mask
	_query.from = origin
	for i in _dirs.size():
		var world_dir: Vector2 = xf.basis_xform(_dirs[i]).normalized()
		_query.to = origin + world_dir * max_range
		var hit: Dictionary = space.intersect_ray(_query)
		if hit.is_empty():
			distances[i] = max_range
			readings[i] = 1.0
			hit_types[i] = Hit.NONE
			_hit_points[i] = _dirs[i] * max_range
		else:
			var p: Vector2 = hit.position
			var d: float = origin.distance_to(p)
			distances[i] = d
			readings[i] = clampf(d / max_range, 0.0, 1.0)
			hit_types[i] = _classify(hit.collider)
			_hit_points[i] = _dirs[i] * d
	readings_updated.emit(readings)
	if debug_visible:
		queue_redraw()


func _classify(collider: Object) -> int:
	var co := collider as CollisionObject2D
	if co == null:
		return Hit.OTHER
	if co.collision_layer & car_layers:
		return Hit.CAR
	if co.collision_layer & wall_layers:
		return Hit.WALL
	return Hit.OTHER


func _rebuild_directions() -> void:
	var n: int = angles_degrees.size()
	_dirs.resize(n)
	readings.resize(n)
	distances.resize(n)
	hit_types.resize(n)
	_hit_points.resize(n)
	for i in n:
		_dirs[i] = Vector2.from_angle(deg_to_rad(angles_degrees[i]))
		readings[i] = 1.0
		distances[i] = max_range
		_hit_points[i] = _dirs[i] * max_range


func _draw() -> void:
	if not debug_visible:
		return
	var font: Font = ThemeDB.fallback_font
	for i in _dirs.size():
		var end: Vector2 = _dirs[i] * max_range
		var hit: bool = hit_types[i] != Hit.NONE
		if hit:
			var col: Color = Color(1, 0.55, 0.1) if hit_types[i] == Hit.CAR else Color(1, 0.2, 0.2)
			var danger: Color = col.lerp(Color(1, 1, 0.2), readings[i])
			draw_line(Vector2.ZERO, _hit_points[i], danger, 2.0)
			draw_line(_hit_points[i], end, Color(1, 1, 1, 0.12), 1.0)
			draw_circle(_hit_points[i], 5.0, danger)
		else:
			draw_line(Vector2.ZERO, end, Color(0.3, 1, 0.4, 0.5), 1.5)
			draw_arc(end, 4.0, 0.0, TAU, 8, Color(0.3, 1, 0.4, 0.7), 1.5)
		# Label upright regardless of car rotation.
		var label_pos: Vector2 = _hit_points[i] * 0.55
		draw_set_transform(label_pos, -global_rotation)
		draw_string(font, Vector2(-14, -4), "%.2f" % readings[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
		draw_set_transform(Vector2.ZERO)
