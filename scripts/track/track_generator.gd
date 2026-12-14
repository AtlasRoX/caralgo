class_name TrackGenerator
extends RefCounted
## Converts TrackData (control points) into TrackGeometry (dense, evenly spaced loop).


static func build(data: TrackData) -> TrackGeometry:
	var geometry := TrackGeometry.new()
	if data == null or data.control_points.size() < 3:
		push_warning("TrackGenerator: TrackData needs at least 3 control points.")
		return geometry
	var control: PackedVector2Array = data.control_points
	for k in data.smoothing:
		control = chaikin_closed(control)
	var dense: PackedVector2Array = sample_closed_spline(control, data.subdivisions)
	var center: PackedVector2Array = resample_closed(dense, data.sample_spacing)
	geometry.build_from_centerline(center, data.road_width)
	geometry.set_start(data.start_progress)
	return geometry


## One Chaikin corner-cutting pass on a closed polygon (rounds sharp corners).
static func chaikin_closed(points: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n: int = points.size()
	for i in n:
		var a: Vector2 = points[i]
		var b: Vector2 = points[(i + 1) % n]
		out.append(a.lerp(b, 0.25))
		out.append(a.lerp(b, 0.75))
	return out


## Closed centripetal Catmull-Rom spline (no cusps or loops on uneven spacing).
static func sample_closed_spline(points: PackedVector2Array, subdivisions: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n: int = points.size()
	for i in n:
		var p0: Vector2 = points[(i - 1 + n) % n]
		var p1: Vector2 = points[i]
		var p2: Vector2 = points[(i + 1) % n]
		var p3: Vector2 = points[(i + 2) % n]
		for s in subdivisions:
			out.append(_centripetal(p0, p1, p2, p3, float(s) / subdivisions))
	return out


## Resample a closed polyline to evenly spaced points.
static func resample_closed(points: PackedVector2Array, spacing: float) -> PackedVector2Array:
	var n: int = points.size()
	var cum := PackedFloat32Array()
	cum.resize(n + 1)
	cum[0] = 0.0
	for i in n:
		cum[i + 1] = cum[i] + points[i].distance_to(points[(i + 1) % n])
	var total: float = cum[n]
	var count: int = maxi(3, int(round(total / maxf(spacing, 1.0))))
	var step: float = total / count
	var out := PackedVector2Array()
	var seg: int = 0
	for k in count:
		var d: float = k * step
		while seg < n - 1 and cum[seg + 1] < d:
			seg += 1
		var seg_len: float = cum[seg + 1] - cum[seg]
		var t: float = (d - cum[seg]) / seg_len if seg_len > 0.0 else 0.0
		out.append(points[seg].lerp(points[(seg + 1) % n], t))
	return out


static func _centripetal(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, u: float) -> Vector2:
	var t0: float = 0.0
	var t1: float = t0 + sqrt(maxf(p0.distance_to(p1), 0.001))
	var t2: float = t1 + sqrt(maxf(p1.distance_to(p2), 0.001))
	var t3: float = t2 + sqrt(maxf(p2.distance_to(p3), 0.001))
	var t: float = lerpf(t1, t2, u)
	var a1: Vector2 = _lerp_t(p0, p1, t0, t1, t)
	var a2: Vector2 = _lerp_t(p1, p2, t1, t2, t)
	var a3: Vector2 = _lerp_t(p2, p3, t2, t3, t)
	var b1: Vector2 = _lerp_t(a1, a2, t0, t2, t)
	var b2: Vector2 = _lerp_t(a2, a3, t1, t3, t)
	return _lerp_t(b1, b2, t1, t2, t)


static func _lerp_t(a: Vector2, b: Vector2, ta: float, tb: float, t: float) -> Vector2:
	return a.lerp(b, (t - ta) / (tb - ta))
