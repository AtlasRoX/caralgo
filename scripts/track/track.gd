@tool
class_name Track
extends Node2D
## Track root: builds geometry from TrackData, then rendering, walls and start marker.
## Other systems should talk to this node (geometry, start transform, walls),
## never to the TrackData internals.

signal track_built(geometry: TrackGeometry)

const WALLS_GROUP := &"track_walls"
const GROUP := &"race_track"

@export var track_data: TrackData:
	set(value):
		if track_data and track_data.changed.is_connected(rebuild):
			track_data.changed.disconnect(rebuild)
		track_data = value
		if track_data:
			track_data.changed.connect(rebuild)
		if is_node_ready():
			rebuild()

@export var build_collision: bool = true
@export_flags_2d_physics var wall_collision_layer: int = 1
## Grass run-off between the road edge and the barrier (px).
@export_range(0.0, 300.0) var wall_offset: float = 55.0:
	set(value):
		wall_offset = value
		if is_node_ready():
			rebuild()

var geometry: TrackGeometry = TrackGeometry.new()

var _renderer: TrackRenderer
var _walls: StaticBody2D
var _start_marker: Marker2D


func _ready() -> void:
	add_to_group(GROUP)
	rebuild()


func rebuild() -> void:
	geometry = TrackGenerator.build(track_data)
	_ensure_children()
	_renderer.barrier_offset = wall_offset
	_renderer.set_geometry(geometry)
	_build_walls()
	_start_marker.transform = geometry.get_start_transform()
	track_built.emit(geometry)


func set_collision_debug(on: bool) -> void:
	_ensure_children()
	_renderer.show_collision = on


func get_start_transform() -> Transform2D:
	return global_transform * geometry.get_start_transform()


func get_bounds(margin: float = 0.0) -> Rect2:
	return global_transform * geometry.get_bounds(margin)


func _ensure_children() -> void:
	if _renderer == null:
		_renderer = TrackRenderer.new()
		_renderer.name = "Renderer"
		add_child(_renderer)
	if _walls == null:
		_walls = StaticBody2D.new()
		_walls.name = "Walls"
		_walls.add_to_group(WALLS_GROUP)
		add_child(_walls)
	if _start_marker == null:
		_start_marker = Marker2D.new()
		_start_marker.name = "StartPoint"
		add_child(_start_marker)


func _build_walls() -> void:
	for child in _walls.get_children():
		_walls.remove_child(child)
		child.queue_free()
	_walls.collision_layer = wall_collision_layer
	_walls.collision_mask = 0
	if not build_collision or not geometry.is_valid():
		return
	var d: float = geometry.road_width * 0.5 + wall_offset
	_walls.add_child(_make_wall("LeftWall", geometry.get_offset_line(d)))
	_walls.add_child(_make_wall("RightWall", geometry.get_offset_line(-d)))


func _make_wall(wall_name: String, boundary: PackedVector2Array) -> CollisionShape2D:
	var segments := PackedVector2Array()
	var n: int = boundary.size()
	for i in n:
		segments.append(boundary[i])
		segments.append(boundary[(i + 1) % n])
	var shape := ConcavePolygonShape2D.new()
	shape.segments = segments
	var node := CollisionShape2D.new()
	node.name = wall_name
	node.shape = shape
	return node
