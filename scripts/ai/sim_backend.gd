class_name SimBackend
extends RefCounted
## Common interface for running a population of AI cars.
##   NativeBackend: C++ SimCore (batched, multi-threaded, thousands of cars).
##   NodeBackend:   Car/CarSensors/AIController nodes (GDScript reference path).
## Result dictionaries use the same keys in both (see SimCore::get_car).

signal car_collided(index: int, impact: float)

var population_size: int = 0
var layer_sizes := PackedInt32Array()
var track: Track


static func create_best(parent: Node2D) -> SimBackend:
	if NativeBackend.is_available() and not "--gdscript-backend" in OS.get_cmdline_user_args():
		return NativeBackend.new(parent)
	push_warning("Native SimCore not found (bin/caralgo.gdextension). Using slower GDScript backend.")
	return NodeBackend.new(parent)


func backend_name() -> String:
	return "base"


## Build or rebuild cars. Params: physics + evaluation settings.
func setup(_size: int, _sizes: PackedInt32Array, _track: Track, _params: Dictionary) -> void:
	pass


## Call after the track's geometry changed.
func sync_track() -> void:
	pass


func set_params(_params: Dictionary) -> void:
	pass


func load_genomes(_genomes: Array[PackedFloat32Array]) -> void:
	pass


## Reset all cars at the start line; only the first `count` take part.
func reset(_count: int) -> void:
	pass


## Advance the simulation (native: `ticks` fixed steps now; node: engine does it).
func step(_dt: float, _ticks: int) -> int:
	return 0


## Batched stepping supported (sim speed without Engine.time_scale)?
func supports_batch() -> bool:
	return false


func progress_array() -> PackedFloat32Array:
	return PackedFloat32Array()


func statuses() -> PackedInt32Array:
	return PackedInt32Array()


func result(_i: int) -> Dictionary:
	return {}


func sensors(_i: int) -> PackedFloat32Array:
	return PackedFloat32Array()


func outputs(_i: int) -> PackedFloat32Array:
	return PackedFloat32Array()


func car_position(_i: int) -> Vector2:
	return Vector2.ZERO


func car_rotation(_i: int) -> float:
	return 0.0


func set_visible(_on: bool) -> void:
	pass


func set_debug(_sensors: bool, _vectors: bool) -> void:
	pass


func shutdown() -> void:
	pass


static func physics_params(cp: CarPhysics) -> Dictionary:
	var d: Dictionary = {}
	for prop in cp.get_property_list():
		if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and (prop.type == TYPE_FLOAT or prop.type == TYPE_INT):
			d[prop.name] = cp.get(prop.name)
	return d
