class_name NativeBackend
extends SimBackend
## Runs the population inside the C++ SimCore (native/src/sim_core.cpp).
## Cars are drawn with one MultiMesh; no per-car nodes exist.

var core: RefCounted
var renderer: CarSwarmRenderer
var _parent: Node2D


static func is_available() -> bool:
	return ClassDB.class_exists(&"SimCore")


func _init(parent: Node2D) -> void:
	_parent = parent
	core = ClassDB.instantiate(&"SimCore")
	renderer = CarSwarmRenderer.new()
	renderer.backend = self
	parent.add_child(renderer)


func backend_name() -> String:
	return "native C++ (%d threads)" % OS.get_processor_count()


func setup(size: int, sizes: PackedInt32Array, p_track: Track, params: Dictionary) -> void:
	population_size = size
	layer_sizes = sizes
	track = p_track
	var acts := PackedInt32Array()
	for i in sizes.size() - 1:
		acts.append(NeuralLayer.Activation.TANH)
	core.set_params(params)
	core.set_network_layout(sizes, acts)
	core.set_population(size)
	sync_track()
	renderer.setup(size)


func sync_track() -> void:
	var g: TrackGeometry = track.geometry
	var d: float = g.road_width * 0.5 + track.wall_offset
	var xf: Transform2D = track.global_transform
	core.set_track(xf * g.centerline, _rotate(g.normals, xf), g.cumulative, g.length, g.road_width,
		xf * g.get_offset_line(d), xf * g.get_offset_line(-d))


func set_params(params: Dictionary) -> void:
	core.set_params(params)


func load_genomes(genomes: Array[PackedFloat32Array]) -> void:
	for i in mini(genomes.size(), population_size):
		core.set_genome(i, genomes[i])


func reset(count: int) -> void:
	var xf: Transform2D = track.get_start_transform()
	core.reset(xf.origin, xf.get_rotation(), count)
	renderer.snap()
	renderer.refresh()


func step(dt: float, ticks: int) -> int:
	var alive: int = core.step(dt, ticks)
	renderer.capture()
	return alive


func supports_batch() -> bool:
	return true


func progress_array() -> PackedFloat32Array:
	return core.get_progress()


func statuses() -> PackedInt32Array:
	return core.get_statuses()


func result(i: int) -> Dictionary:
	return core.get_car(i)


func sensors(i: int) -> PackedFloat32Array:
	return core.get_sensors(i)


func outputs(i: int) -> PackedFloat32Array:
	return core.get_outputs(i)


func car_position(i: int) -> Vector2:
	if renderer.visible:
		return renderer.interpolated_position(i) # Matches what is drawn.
	return core.get_car(i).position


func car_rotation(i: int) -> float:
	return core.get_car(i).rotation


func set_visible(on: bool) -> void:
	renderer.visible = on


func shutdown() -> void:
	if is_instance_valid(renderer):
		renderer.queue_free()


func benchmark(iterations: int = 2000) -> PackedFloat32Array:
	return core.benchmark(iterations)


static func _rotate(v: PackedVector2Array, xf: Transform2D) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(v.size())
	for i in v.size():
		out[i] = xf.basis_xform(v[i])
	return out
