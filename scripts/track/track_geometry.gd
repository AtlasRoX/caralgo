class_name TrackGeometry
extends RefCounted
## Pure track geometry (no rendering, no nodes). Produced by TrackGenerator.
## All arrays are closed loops: index i connects to (i + 1) % point_count().

var centerline: PackedVector2Array = PackedVector2Array()
var tangents: PackedVector2Array = PackedVector2Array()
var normals: PackedVector2Array = PackedVector2Array()
var left_boundary: PackedVector2Array = PackedVector2Array()
var right_boundary: PackedVector2Array = PackedVector2Array()
## Signed curvature per sample (radians per pixel).
var curvature: PackedFloat32Array = PackedFloat32Array()
## Distance along centerline from index 0 to each sample.
var cumulative: PackedFloat32Array = PackedFloat32Array()
var length: float = 0.0
var road_width: float = 0.0
var inner_is_left: bool = true
var start_index: int = 0


func build_from_centerline(points: PackedVector2Array, width: float) -> void:
	centerline = points
	road_width = width
	var n: int = points.size()
	var half: float = width * 0.5
	tangents.resize(n)
	normals.resize(n)
	left_boundary.resize(n)
	right_boundary.resize(n)
	curvature.resize(n)
	cumulative.resize(n)

	for i in n:
		var t: Vector2 = (points[(i + 1) % n] - points[(i - 1 + n) % n]).normalized()
		tangents[i] = t
		normals[i] = Vector2(t.y, -t.x) # Points to the driver's left (y-down screen).
		left_boundary[i] = points[i] + normals[i] * half
		right_boundary[i] = points[i] - normals[i] * half

	var dist: float = 0.0
	for i in n:
		cumulative[i] = dist
		dist += points[i].distance_to(points[(i + 1) % n])
	length = dist

	for i in n:
		var a: Vector2 = tangents[(i - 1 + n) % n]
		var b: Vector2 = tangents[(i + 1) % n]
		var ds: float = points[(i - 1 + n) % n].distance_to(points[(i + 1) % n])
		curvature[i] = a.angle_to(b) / ds if ds > 0.0 else 0.0

	inner_is_left = absf(polygon_area(left_boundary)) < absf(polygon_area(right_boundary))


func set_start(progress: float) -> void:
	var n: int = point_count()
	if n == 0:
		return
	start_index = int(round(fposmod(progress, 1.0) * n)) % n


func point_count() -> int:
	return centerline.size()


func is_valid() -> bool:
	return point_count() >= 3


func get_inner_boundary() -> PackedVector2Array:
	return left_boundary if inner_is_left else right_boundary


func get_outer_boundary() -> PackedVector2Array:
	return right_boundary if inner_is_left else left_boundary


## Position + heading for spawning at the start/finish line.
func get_start_transform() -> Transform2D:
	if not is_valid():
		return Transform2D.IDENTITY
	return Transform2D(tangents[start_index].angle(), centerline[start_index])


func get_bounds(margin: float = 0.0) -> Rect2:
	if not is_valid():
		return Rect2()
	var rect := Rect2(left_boundary[0], Vector2.ZERO)
	for p in left_boundary:
		rect = rect.expand(p)
	for p in right_boundary:
		rect = rect.expand(p)
	return rect.grow(margin)


## Index of the centerline segment closest to a point.
func get_closest_segment(point: Vector2) -> int:
	var n: int = point_count()
	var best: int = 0
	var best_d: float = INF
	for i in n:
		var c: Vector2 = Geometry2D.get_closest_point_to_segment(point, centerline[i], centerline[(i + 1) % n])
		var d: float = c.distance_squared_to(point)
		if d < best_d:
			best_d = d
			best = i
	return best


## Closest segment, searching only near a previous result (cheap per-frame tracking).
## hint < 0 or a far-off result falls back to a full search.
func find_closest_segment(point: Vector2, hint: int = -1, window: int = 8) -> int:
	var n: int = point_count()
	if hint < 0 or hint >= n:
		return get_closest_segment(point)
	var best: int = hint
	var best_d: float = INF
	for k in range(-window, window + 1):
		var i: int = (hint + k + n) % n
		var d: float = distance_to_segment(point, i)
		if d < best_d:
			best_d = d
			best = i
	if best_d > road_width * 2.0:
		return get_closest_segment(point)
	return best


## Arc-length coordinate (0..length) of a point projected onto segment index.
func get_track_distance(point: Vector2, index: int) -> float:
	var n: int = point_count()
	var a: Vector2 = centerline[index]
	var b: Vector2 = centerline[(index + 1) % n]
	var ab: Vector2 = b - a
	var len_sq: float = ab.length_squared()
	var t: float = clampf((point - a).dot(ab) / len_sq, 0.0, 1.0) if len_sq > 0.0 else 0.0
	return cumulative[index] + t * sqrt(len_sq)


func distance_to_segment(point: Vector2, index: int) -> float:
	var n: int = point_count()
	return Geometry2D.get_closest_point_to_segment(point, centerline[index], centerline[(index + 1) % n]).distance_to(point)


## Loop offset from the centerline (positive = driver's left).
func get_offset_line(offset: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(point_count())
	for i in point_count():
		out[i] = centerline[i] + normals[i] * offset
	return out


func distance_from_centerline(point: Vector2) -> float:
	if not is_valid():
		return INF
	var i: int = get_closest_segment(point)
	var c: Vector2 = Geometry2D.get_closest_point_to_segment(point, centerline[i], centerline[(i + 1) % point_count()])
	return c.distance_to(point)


func is_on_road(point: Vector2) -> bool:
	return distance_from_centerline(point) <= road_width * 0.5


## Lap progress (0..1) of a point, measured from index 0.
func get_progress(point: Vector2) -> float:
	if not is_valid() or length <= 0.0:
		return 0.0
	var n: int = point_count()
	var i: int = get_closest_segment(point)
	var a: Vector2 = centerline[i]
	var b: Vector2 = centerline[(i + 1) % n]
	var seg: float = a.distance_to(b)
	var t: float = clampf((point - a).dot(b - a) / (seg * seg), 0.0, 1.0) if seg > 0.0 else 0.0
	return (cumulative[i] + t * seg) / length


static func polygon_area(poly: PackedVector2Array) -> float:
	var area: float = 0.0
	var n: int = poly.size()
	for i in n:
		area += poly[i].cross(poly[(i + 1) % n])
	return area * 0.5
