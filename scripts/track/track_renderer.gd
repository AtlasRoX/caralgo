@tool
class_name TrackRenderer
extends Node2D
## Draws a TrackGeometry. Purely visual: knows nothing about collision or data.

@export_group("Grass")
@export var grass_margin: float = 900.0
@export var grass_color: Color = Color(0.20, 0.45, 0.17)
@export var grass_stripe_color: Color = Color(0.23, 0.50, 0.19)
@export var grass_stripe_width: float = 140.0

@export_group("Road")
@export var asphalt_color: Color = Color(0.22, 0.22, 0.24)
@export var edge_line_color: Color = Color(0.95, 0.95, 0.95)
@export var edge_line_width: float = 4.0
@export var center_line_color: Color = Color(1, 1, 1, 0.45)
@export var dash_samples: int = 3

@export_group("Curbs")
@export var curb_width: float = 14.0
@export var curb_colors: PackedColorArray = PackedColorArray([Color(0.85, 0.1, 0.1), Color(0.95, 0.95, 0.95)])
@export var curb_block_samples: int = 2
@export var curb_min_curvature: float = 0.0025

@export_group("Markings")
@export var start_line_columns: int = 8
@export var start_line_rows: int = 2
@export var arrow_spacing: float = 450.0
@export var arrow_color: Color = Color(1, 1, 1, 0.35)

@export_group("Barriers")
@export var barrier_color: Color = Color(0.92, 0.92, 0.92)
@export var barrier_shade: Color = Color(0.1, 0.1, 0.12)
@export var barrier_width: float = 8.0

var geometry: TrackGeometry
## Distance from road edge to barrier; negative disables barrier drawing.
var barrier_offset: float = -1.0
## Debug: draw the exact collision segments in red.
var show_collision: bool = false:
	set(value):
		show_collision = value
		queue_redraw()


func set_geometry(value: TrackGeometry) -> void:
	geometry = value
	queue_redraw()


func _draw() -> void:
	if geometry == null or not geometry.is_valid():
		return
	_draw_grass()
	_draw_barriers()
	_draw_curbs()
	_draw_asphalt()
	_draw_edge_lines()
	_draw_center_line()
	_draw_direction_arrows()
	_draw_start_line()
	if show_collision and barrier_offset >= 0.0:
		var d: float = geometry.road_width * 0.5 + barrier_offset
		_draw_closed(geometry.get_offset_line(d), Color(1, 0.1, 0.1, 0.9), 2.0)
		_draw_closed(geometry.get_offset_line(-d), Color(1, 0.1, 0.1, 0.9), 2.0)


func _draw_grass() -> void:
	var rect: Rect2 = geometry.get_bounds(grass_margin)
	draw_rect(rect, grass_color)
	var x: float = rect.position.x
	var i: int = 0
	while x < rect.end.x:
		if i % 2 == 0:
			draw_rect(Rect2(x, rect.position.y, minf(grass_stripe_width, rect.end.x - x), rect.size.y), grass_stripe_color)
		x += grass_stripe_width
		i += 1


func _draw_barriers() -> void:
	if barrier_offset < 0.0:
		return
	var d: float = geometry.road_width * 0.5 + barrier_offset
	for line in [geometry.get_offset_line(d), geometry.get_offset_line(-d)]:
		_draw_closed(line, barrier_shade, barrier_width + 4.0)
		_draw_closed(line, barrier_color, barrier_width)


func _draw_asphalt() -> void:
	var l: PackedVector2Array = geometry.left_boundary
	var r: PackedVector2Array = geometry.right_boundary
	var n: int = l.size()
	for i in n:
		var j: int = (i + 1) % n
		_quad(l[i], l[j], r[j], r[i], asphalt_color)


func _draw_curbs() -> void:
	var n: int = geometry.point_count()
	for i in n:
		if absf(geometry.curvature[i]) < curb_min_curvature:
			continue
		var j: int = (i + 1) % n
		var col: Color = curb_colors[(i / maxi(curb_block_samples, 1)) % curb_colors.size()]
		var ni: Vector2 = geometry.normals[i] * curb_width
		var nj: Vector2 = geometry.normals[j] * curb_width
		_quad(geometry.left_boundary[i], geometry.left_boundary[j], geometry.left_boundary[j] + nj, geometry.left_boundary[i] + ni, col)
		_quad(geometry.right_boundary[i], geometry.right_boundary[j], geometry.right_boundary[j] - nj, geometry.right_boundary[i] - ni, col)


func _draw_edge_lines() -> void:
	_draw_closed(geometry.left_boundary, edge_line_color, edge_line_width)
	_draw_closed(geometry.right_boundary, edge_line_color, edge_line_width)


func _draw_center_line() -> void:
	var c: PackedVector2Array = geometry.centerline
	var n: int = c.size()
	for i in n:
		if (i / maxi(dash_samples, 1)) % 2 == 0:
			draw_line(c[i], c[(i + 1) % n], center_line_color, 3.0)


func _draw_direction_arrows() -> void:
	var n: int = geometry.point_count()
	var next_d: float = arrow_spacing * 0.5
	for i in n:
		var d: float = fposmod(geometry.cumulative[i] - geometry.cumulative[geometry.start_index], geometry.length)
		if d < next_d or d > geometry.length - arrow_spacing * 0.5:
			continue
		next_d = d + arrow_spacing
		var p: Vector2 = geometry.centerline[i]
		var t: Vector2 = geometry.tangents[i]
		var s: Vector2 = geometry.normals[i] * geometry.road_width * 0.22
		var size: float = geometry.road_width * 0.2
		draw_polyline(PackedVector2Array([p - t * size + s, p + t * size * 0.4, p - t * size - s]), arrow_color, 8.0, true)


func _draw_start_line() -> void:
	var idx: int = geometry.start_index
	var p: Vector2 = geometry.centerline[idx]
	var t: Vector2 = geometry.tangents[idx]
	var nrm: Vector2 = geometry.normals[idx]
	var cols: int = maxi(start_line_columns, 1)
	var cell: float = geometry.road_width / cols
	var origin: Vector2 = p - nrm * geometry.road_width * 0.5 - t * cell * start_line_rows * 0.5
	for r in start_line_rows:
		for c in cols:
			var a: Vector2 = origin + nrm * cell * c + t * cell * r
			var col: Color = Color.WHITE if (r + c) % 2 == 0 else Color.BLACK
			_quad(a, a + nrm * cell, a + nrm * cell + t * cell, a + t * cell, col)


func _draw_closed(points: PackedVector2Array, color: Color, width: float) -> void:
	var closed: PackedVector2Array = points.duplicate()
	closed.append(points[0])
	draw_polyline(closed, color, width, true)


## Two triangles: avoids polygon triangulation failures on tight corners.
func _quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, color: Color) -> void:
	var cols := PackedColorArray([color, color, color])
	draw_primitive(PackedVector2Array([a, b, c]), cols, PackedVector2Array())
	draw_primitive(PackedVector2Array([a, c, d]), cols, PackedVector2Array())
