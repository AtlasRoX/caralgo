extends Node2D
## Rear-tire skid marks while drifting. World-space, capped memory.

@export var max_segments: int = 800
@export var min_drift: float = 0.25
@export var mark_color: Color = Color(0.05, 0.05, 0.05, 0.55)

var _points := PackedVector2Array()
var _colors := PackedColorArray()
var _last: Array[Vector2] = []

@onready var car: Car = get_parent() as Car


func _ready() -> void:
	top_level = true
	global_transform = Transform2D.IDENTITY


func clear() -> void:
	_points.clear()
	_colors.clear()
	_last.clear()
	queue_redraw()


func _physics_process(_delta: float) -> void:
	if car == null:
		return
	var d: float = car.state.drift
	if d < min_drift:
		_last.clear()
		return
	var wheels: Array[Vector2] = [
		car.to_global(Vector2(-14, -12)), car.to_global(Vector2(-14, 12))]
	if _last.size() == wheels.size():
		var col := Color(mark_color, mark_color.a * d)
		for i in wheels.size():
			_points.append(_last[i])
			_points.append(wheels[i])
			_colors.append(col)
	_last = wheels
	var excess: int = _colors.size() - max_segments
	if excess > 0:
		_points = _points.slice(excess * 2)
		_colors = _colors.slice(excess)
	queue_redraw()


func _draw() -> void:
	if _colors.size() > 0:
		draw_multiline_colors(_points, _colors, 5.0)
