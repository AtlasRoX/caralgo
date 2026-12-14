extends Node2D
## World-space overlay: selected/best car markers, sensor rays, labels.
## Purely visual; redrawn at the UI refresh rate, not per physics tick.

var dash: TrainingDashboard


func _draw() -> void:
	if dash == null or dash.session.backend == null or dash.session.job_count == 0:
		return
	var s: GenerationManager = dash.session
	var be: SimBackend = s.backend
	var zoom: float = dash.camera.zoom.x
	var best: int = s.best_live_car()
	var font: Font = ThemeDB.fallback_font
	if dash.show_sensors:
		var range_px: float = 600.0
		var angles := PackedFloat32Array([0, -20, 20, -45, 45, -90, 90, -140, 140])
		var targets: Array[int] = []
		if dash.selected_car >= 0:
			targets.append(dash.selected_car)
		if best >= 0 and best != dash.selected_car:
			targets.append(best)
		for i in targets:
			var p: Vector2 = be.car_position(i)
			var rot: float = be.car_rotation(i)
			var r: PackedFloat32Array = be.sensors(i)
			for k in mini(r.size(), angles.size()):
				var dir: Vector2 = Vector2.from_angle(rot + deg_to_rad(angles[k]))
				var hit: bool = r[k] < 0.999
				var end: Vector2 = p + dir * r[k] * range_px
				var col: Color = UITheme.BAD.lerp(UITheme.WARN, r[k]) if hit else Color(UITheme.GOOD, 0.5)
				draw_line(p, end, col, 1.5 / zoom)
				draw_circle(end, 4.0 / zoom, col)
				draw_string(font, p + dir * r[k] * range_px * 0.55, "%.2f" % r[k], HORIZONTAL_ALIGNMENT_LEFT, -1, int(12.0 / zoom), Color.WHITE)
	if best >= 0:
		draw_arc(be.car_position(best), 30.0, 0.0, TAU, 32, UITheme.WARN, 2.5 / zoom)
	if dash.selected_car >= 0 and dash.selected_car < s.job_count:
		draw_arc(be.car_position(dash.selected_car), 36.0, 0.0, TAU, 32, UITheme.ACCENT, 2.5 / zoom)
	if dash.show_labels and be is NativeBackend:
		var st: PackedInt32Array = be.statuses()
		for i in mini(s.job_count, 400):
			if st[i] == 0:
				draw_string(font, be.car_position(i) + Vector2(14, -14) / zoom, str(i), HORIZONTAL_ALIGNMENT_LEFT, -1, int(11.0 / zoom), Color.WHITE)
