class_name LineChart
extends Control
## Lightweight multi-series line chart. Redraws only when data or hover change.
## Shows: highlighted current point, best point marker, linear trend line,
## hover readout for comparing generations.

@export var title: String = ""
@export var value_format: String = "%.1f"
## Higher is better (for "best" marker); false for lap times.
@export var higher_is_better: bool = true

var series: Array[Dictionary] = [] ## {name, color, values: PackedFloat32Array (NAN = gap)}
var _hover: int = -1


func _init() -> void:
	custom_minimum_size = Vector2(200, 130)
	mouse_filter = Control.MOUSE_FILTER_PASS


func set_series(data: Array[Dictionary]) -> void:
	series = data
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var n: int = _count()
		if n > 0:
			var r: Rect2 = _plot_rect()
			var h: int = clampi(int(round((event.position.x - r.position.x) / maxf(r.size.x, 1.0) * maxi(n - 1, 1))), 0, n - 1)
			if h != _hover:
				_hover = h
				queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_hover = -1
		queue_redraw()


func _count() -> int:
	var n: int = 0
	for s in series:
		n = maxi(n, s.values.size())
	return n


func _plot_rect() -> Rect2:
	return Rect2(Vector2(44, 22), size - Vector2(54, 40))


func _draw() -> void:
	var font: Font = get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, size), UITheme.BG)
	draw_rect(Rect2(Vector2.ZERO, size), UITheme.BORDER, false, 1.0)
	draw_string(font, Vector2(8, 15), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UITheme.MUTED)
	var n: int = _count()
	var r: Rect2 = _plot_rect()
	if n == 0:
		draw_string(font, r.get_center() - Vector2(40, 0), "No data yet", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UITheme.MUTED)
		return
	var lo: float = INF
	var hi: float = -INF
	for s in series:
		for v in s.values:
			if not is_nan(v):
				lo = minf(lo, v)
				hi = maxf(hi, v)
	if lo == INF:
		draw_string(font, r.get_center() - Vector2(40, 0), "No data yet", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UITheme.MUTED)
		return
	if hi - lo < 1e-6:
		hi = lo + 1.0
	var pad: float = (hi - lo) * 0.08
	lo -= pad
	hi += pad
	# Grid + y labels.
	for k in 4:
		var y: float = r.position.y + r.size.y * k / 3.0
		draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Color(UITheme.BORDER, 0.6), 1.0)
		draw_string(font, Vector2(4, y + 4), value_format % lerpf(hi, lo, k / 3.0), HORIZONTAL_ALIGNMENT_LEFT, 38, 10, UITheme.MUTED)
	var to_px := func(i: int, v: float) -> Vector2:
		return Vector2(r.position.x + r.size.x * (float(i) / maxi(n - 1, 1)), r.end.y - (v - lo) / (hi - lo) * r.size.y)
	for si in series.size():
		var s: Dictionary = series[si]
		var vals: PackedFloat32Array = s.values
		var pts := PackedVector2Array()
		for i in vals.size():
			if is_nan(vals[i]):
				if pts.size() > 1:
					draw_polyline(pts, s.color, 2.0, true)
				pts.clear()
				continue
			pts.append(to_px.call(i, vals[i]))
		if pts.size() > 1:
			draw_polyline(pts, s.color, 2.0, true)
		elif pts.size() == 1:
			draw_circle(pts[0], 2.5, s.color)
		if si == 0:
			_draw_trend(vals, to_px, s.color)
			_draw_best(vals, to_px, font)
		# Current (latest) point.
		for i in range(vals.size() - 1, -1, -1):
			if not is_nan(vals[i]):
				draw_circle(to_px.call(i, vals[i]), 4.0, s.color)
				break
	# Legend.
	var lx: float = size.x - 8
	for si in range(series.size() - 1, -1, -1):
		var nm: String = series[si].name
		var w: float = font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		lx -= w
		draw_string(font, Vector2(lx, 15), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, series[si].color)
		lx -= 12
	# Hover readout (generation comparison).
	if _hover >= 0:
		var x: float = r.position.x + r.size.x * (float(_hover) / maxi(n - 1, 1))
		draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), Color(1, 1, 1, 0.25), 1.0)
		var txt: String = "Gen %d" % (_hover + 1)
		for s in series:
			if _hover < s.values.size() and not is_nan(s.values[_hover]):
				txt += "  %s %s" % [s.name, value_format % s.values[_hover]]
		draw_string(font, Vector2(r.position.x, size.y - 4), txt, HORIZONTAL_ALIGNMENT_LEFT, size.x - 50, 11, UITheme.TEXT)


func _draw_trend(vals: PackedFloat32Array, to_px: Callable, color: Color) -> void:
	var xs: Array[float] = []
	var ys: Array[float] = []
	for i in vals.size():
		if not is_nan(vals[i]):
			xs.append(float(i))
			ys.append(vals[i])
	if xs.size() < 3:
		return
	var mx: float = 0.0
	var my: float = 0.0
	for k in xs.size():
		mx += xs[k]
		my += ys[k]
	mx /= xs.size()
	my /= ys.size()
	var num: float = 0.0
	var den: float = 0.0
	for k in xs.size():
		num += (xs[k] - mx) * (ys[k] - my)
		den += (xs[k] - mx) * (xs[k] - mx)
	var slope: float = num / den if den > 0.0 else 0.0
	var a: Vector2 = to_px.call(int(xs[0]), my + slope * (xs[0] - mx))
	var b: Vector2 = to_px.call(int(xs[-1]), my + slope * (xs[-1] - mx))
	draw_dashed_line(a, b, Color(color, 0.45), 1.0, 5.0)


func _draw_best(vals: PackedFloat32Array, to_px: Callable, font: Font) -> void:
	var best: int = -1
	for i in vals.size():
		if is_nan(vals[i]):
			continue
		if best < 0 or (vals[i] > vals[best] if higher_is_better else vals[i] < vals[best]):
			best = i
	if best >= 0:
		var p: Vector2 = to_px.call(best, vals[best])
		draw_arc(p, 6.0, 0.0, TAU, 16, UITheme.WARN, 1.5)
		draw_string(font, p + Vector2(6, -6), "best g%d" % (best + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UITheme.WARN)
