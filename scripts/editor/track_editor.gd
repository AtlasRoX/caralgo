extends Node2D
## Interactive track editor + procedural generator.
## Mouse: left-click empty = add point (inserted into the nearest edge when close
## to it), drag point = move, right-click point = delete, middle-drag = pan,
## wheel = zoom. Ctrl+Z / Ctrl+Y = undo / redo.

const PICK_RADIUS := 14.0

@onready var track: Track = $Track
@onready var camera: CameraController = $Camera

var data: TrackData
var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []
var _drag: int = -1
var _drag_moved: bool = false
var _hover: int = -1
var _validation: Dictionary = {}

var _ui: Control
var _name: LineEdit
var _width: HSlider
var _smooth: HSlider
var _start: HSlider
var _meta: Label
var _status: Label
var _library: ItemList
var _lib_ids: Array[String] = []
var _gen: Dictionary = {}
var _dialog_host: TrainingDashboard


func _ready() -> void:
	Storage.ensure_dirs()
	camera.drag_buttons = [MOUSE_BUTTON_MIDDLE]
	track.z_index = -1
	_build_ui()
	_load(TrackLibrary.load_selected())


# ---------------------------------------------------------------- editing ----

func _snapshot() -> Dictionary:
	return {"points": data.control_points.duplicate(), "width": data.road_width, "smoothing": data.smoothing,
		"start": data.start_progress, "name": data.track_name}


func _push_undo() -> void:
	_undo.append(_snapshot())
	if _undo.size() > 200:
		_undo.pop_front()
	_redo.clear()


func _restore(s: Dictionary) -> void:
	data.road_width = s.width
	data.smoothing = s.smoothing
	data.start_progress = s.start
	data.track_name = s.name
	data.control_points = s.points.duplicate()
	_sync_widgets()


func undo() -> void:
	if _undo.is_empty():
		return
	_redo.append(_snapshot())
	_restore(_undo.pop_back())


func redo() -> void:
	if _redo.is_empty():
		return
	_undo.append(_snapshot())
	_restore(_redo.pop_back())


func _load(t: TrackData) -> void:
	data = t.copy() if t else TrackData.new()
	if t:
		data.track_id = t.track_id
	track.track_data = data
	data.changed.connect(_on_changed)
	_undo.clear()
	_redo.clear()
	_sync_widgets()
	_on_changed()
	_fit()


func _fit() -> void:
	if data.control_points.size() >= 3 and track.geometry.is_valid():
		var rect: Rect2 = track.get_bounds(60.0)
		var view: Vector2 = get_viewport_rect().size - Vector2(380, 0)
		camera._target_zoom = clampf(minf(view.x / rect.size.x, view.y / rect.size.y), camera.min_zoom, camera.max_zoom)
		camera._target_position = rect.get_center() + Vector2(190, 0) / camera._target_zoom


func _new_track() -> void:
	var t := TrackData.new()
	t.track_name = "New track"
	t.control_points = PackedVector2Array()
	_load(t)
	_status.text = "Click on the canvas to place control points in driving order (at least 4). The loop closes automatically."


func _on_changed() -> void:
	if data.control_points.size() >= 3:
		_validation = TrackValidator.validate(data, track.wall_offset)
	else:
		_validation = {"valid": false, "errors": ["Add at least 4 control points."], "warnings": [], "stats": {}}
	_update_status()
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	var world: Vector2 = get_global_mouse_position()
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				var i: int = _pick(world)
				if i >= 0:
					_push_undo()
					_drag = i
					_drag_moved = false
				else:
					_add_point(world)
			else:
				if _drag >= 0 and not _drag_moved:
					_undo.pop_back()
				_drag = -1
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			var i: int = _pick(world)
			if i >= 0:
				_push_undo()
				var p: PackedVector2Array = data.control_points.duplicate()
				p.remove_at(i)
				data.control_points = p
	elif event is InputEventMouseMotion:
		if _drag >= 0:
			var p: PackedVector2Array = data.control_points.duplicate()
			p[_drag] = world
			data.control_points = p
			_drag_moved = true
		else:
			var h: int = _pick(world)
			if h != _hover:
				_hover = h
				queue_redraw()
	elif event is InputEventKey and event.pressed and event.ctrl_pressed:
		if event.keycode == KEY_Z:
			if event.shift_pressed:
				redo()
			else:
				undo()
		elif event.keycode == KEY_Y:
			redo()
		elif event.keycode == KEY_S:
			_save()


func _pick(world: Vector2) -> int:
	var r: float = PICK_RADIUS / camera.zoom.x
	for i in data.control_points.size():
		if data.control_points[i].distance_to(world) < r:
			return i
	return -1


func _add_point(world: Vector2) -> void:
	_push_undo()
	var p: PackedVector2Array = data.control_points.duplicate()
	var n: int = p.size()
	var best: int = -1
	var best_d: float = 60.0 / camera.zoom.x
	if n >= 3:
		for i in n:
			var c: Vector2 = Geometry2D.get_closest_point_to_segment(world, p[i], p[(i + 1) % n])
			var d: float = c.distance_to(world)
			if d < best_d:
				best_d = d
				best = i
	if best >= 0:
		p.insert(best + 1, world)
	else:
		p.append(world)
	data.control_points = p


func _draw() -> void:
	var pts: PackedVector2Array = data.control_points if data else PackedVector2Array()
	var z: float = camera.zoom.x if camera else 1.0
	if pts.size() >= 2:
		var poly: PackedVector2Array = pts.duplicate()
		poly.append(pts[0])
		draw_polyline(poly, Color(1, 1, 1, 0.35), 1.5 / z)
	for i in pts.size():
		var col: Color = UITheme.ACCENT if i != _hover else UITheme.WARN
		if i == 0:
			col = UITheme.GOOD
		draw_circle(pts[i], 9.0 / z, Color(0, 0, 0, 0.6))
		draw_circle(pts[i], 7.0 / z, col)
		draw_string(ThemeDB.fallback_font, pts[i] + Vector2(10, -10) / z, str(i), HORIZONTAL_ALIGNMENT_LEFT, -1, int(12.0 / z), Color.WHITE)
	if not _validation.get("valid", true) and data and data.control_points.size() >= 4:
		for e in _validation.errors:
			var m := RegEx.create_from_string("\\((-?\\d+), (-?\\d+)\\)").search(e)
			if m:
				draw_arc(Vector2(float(m.get_string(1)), float(m.get_string(2))), 60.0, 0.0, TAU, 32, UITheme.BAD, 4.0 / z)


func _process(_d: float) -> void:
	queue_redraw()


# --------------------------------------------------------------------- UI ----

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_ui = Control.new()
	_ui.theme = UITheme.get_theme()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_ui)
	var side := PanelContainer.new()
	side.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	side.offset_left = -380
	_ui.add_child(side)
	var v := VBoxContainer.new()
	side.add_child(UITheme.scroll(v))
	v.add_child(UITheme.hbox([UITheme.label("TRACK EDITOR", UITheme.TEXT, 15), UITheme.button("Menu", func() -> void: get_tree().change_scene_to_file("res://scenes/menu.tscn"))]))
	v.add_child(UITheme.label("Left-click: add/insert • drag: move • right-click: delete\nMiddle-drag: pan • wheel: zoom • Ctrl+Z/Y: undo/redo • Ctrl+S: save", UITheme.MUTED, 11))
	v.add_child(UITheme.hbox([UITheme.button("New", _new_track), UITheme.button("Undo", undo), UITheme.button("Redo", redo), UITheme.button("Fit view", _fit)]))
	v.add_child(UITheme.heading("Geometry"))
	_name = LineEdit.new()
	_name.text_submitted.connect(func(t: String) -> void: _push_undo(); data.track_name = t)
	_name.focus_exited.connect(func() -> void: if data and _name.text != data.track_name: _push_undo(); data.track_name = _name.text)
	_width = _slider(72, 400, 1)
	_width.drag_started.connect(_push_undo)
	_width.value_changed.connect(func(x: float) -> void: data.road_width = x)
	_smooth = _slider(0, 3, 1)
	_smooth.drag_started.connect(_push_undo)
	_smooth.value_changed.connect(func(x: float) -> void: data.smoothing = int(x))
	_start = _slider(0, 1, 0.002)
	_start.drag_started.connect(_push_undo)
	_start.value_changed.connect(func(x: float) -> void: data.start_progress = x)
	var g := GridContainer.new()
	g.columns = 2
	for row in [["Name", _name], ["Road width", _width], ["Corner smoothing", _smooth], ["Start/finish", _start]]:
		g.add_child(UITheme.label(row[0], UITheme.MUTED, 12))
		row[1].size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g.add_child(row[1])
	v.add_child(UITheme.card(g))
	v.add_child(UITheme.button("Reverse driving direction", func() -> void:
		_push_undo()
		var p: PackedVector2Array = data.control_points.duplicate()
		p.reverse()
		data.control_points = p))
	v.add_child(UITheme.heading("Validation & metadata"))
	_status = UITheme.label("", UITheme.TEXT, 12)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(UITheme.card(_status))
	_meta = UITheme.label("", UITheme.MUTED, 12)
	v.add_child(UITheme.card(_meta))
	v.add_child(UITheme.heading("Procedural generator"))
	var gg := GridContainer.new()
	gg.columns = 2
	var defaults := ProceduralTrackGenerator.Params.new()
	for row in [["target_length", "Track length", 2000, 40000, 100, defaults.target_length],
			["road_width", "Road width", 72, 400, 1, defaults.road_width],
			["turns", "Turns (control pts)", 4, 30, 1, defaults.turns],
			["sharpness", "Turn sharpness", 0, 1, 0.05, defaults.sharpness],
			["complexity", "Curve complexity", 0, 1, 0.05, defaults.complexity],
			["irregularity", "Irregularity", 0, 1, 0.05, defaults.irregularity],
			["stretch", "Straightness", 0, 1, 0.05, defaults.stretch],
			["min_corner_radius", "Min corner radius", 40, 800, 5, defaults.min_corner_radius],
			["rng_seed", "Seed", 0, 999999, 1, 1]]:
		gg.add_child(UITheme.label(row[1], UITheme.MUTED, 12))
		var s := UITheme.spin(row[2], row[3], row[4], row[5])
		gg.add_child(s)
		_gen[row[0]] = s
	v.add_child(UITheme.card(gg))
	v.add_child(UITheme.hbox([UITheme.button("Generate", _generate), UITheme.button("Random seed + generate", func() -> void: _gen.rng_seed.value = randi() % 999999; _generate())]))
	v.add_child(UITheme.heading("Library"))
	_library = ItemList.new()
	_library.custom_minimum_size.y = 150
	_library.item_activated.connect(func(i: int) -> void: _load(TrackLibrary.load_track(_lib_ids[i])))
	v.add_child(_library)
	v.add_child(UITheme.hbox([UITheme.button("Save", _save), UITheme.button("Save as new", _save_as), UITheme.button("Open", _open_selected)]))
	v.add_child(UITheme.hbox([UITheme.button("Duplicate", _duplicate), UITheme.button("Rename", _rename), UITheme.button("Delete", _delete)]))
	v.add_child(UITheme.hbox([UITheme.button("Export JSON…", _export), UITheme.button("Import JSON…", _import)]))
	v.add_child(UITheme.button("Use for training / driving", _use))
	# Dialog helpers come from a hidden dashboard-like host.
	_dialog_host = TrainingDashboard.new()
	_dialog_host.ui = _ui
	_refresh_library()


func _slider(a: float, b: float, step: float) -> HSlider:
	var s := HSlider.new()
	s.min_value = a
	s.max_value = b
	s.step = step
	s.custom_minimum_size.x = 160
	return s


func _sync_widgets() -> void:
	if _name == null or data == null:
		return
	_name.text = data.track_name
	_width.set_value_no_signal(data.road_width)
	_smooth.set_value_no_signal(data.smoothing)
	_start.set_value_no_signal(data.start_progress)


func _update_status() -> void:
	if _status == null:
		return
	var v: Dictionary = _validation
	var lines: PackedStringArray = []
	if v.valid:
		lines.append("[OK] Valid track.")
	for e in v.errors:
		lines.append("✗ " + e)
	for w in v.get("warnings", []):
		lines.append("! " + w)
	_status.text = "\n".join(lines)
	_status.add_theme_color_override("font_color", UITheme.GOOD if v.valid else UITheme.BAD)
	var st: Dictionary = v.get("stats", {})
	_meta.text = "ID %s\nCreated %s\nLength %.0f px • corners %d • difficulty %s/10\nMin radius %s • points %d • seed %s • format v%d" % [
		data.track_id if data.track_id != "" else "(unsaved)", data.created_at if data.created_at != "" else "—",
		st.get("length", 0.0), st.get("corners", 0), str(st.get("difficulty", "—")),
		("%.0f px" % st.min_radius) if st.has("min_radius") else "—", data.control_points.size(),
		str(data.generator_seed) if data.generator_seed >= 0 else "hand-made", TrackData.FORMAT_VERSION]


func _generate() -> void:
	var p := ProceduralTrackGenerator.Params.new()
	for k in _gen:
		var val: float = _gen[k].value
		p.set(k, int(val) if k in ["turns", "rng_seed"] else val)
	var r: Dictionary = ProceduralTrackGenerator.generate(p)
	if r.track == null:
		_dialog_host.notify("No valid layout after %d attempts:\n• %s\nTry a longer track, wider spacing or lower complexity." % [r.attempts, "\n• ".join(r.errors)], "Generation failed")
		return
	_load(r.track)
	_status.text += "\n(generated in %d attempt(s))" % r.attempts


func _save() -> void:
	if not _validation.valid:
		_dialog_host.notify("Track is invalid and was not saved:\n• " + "\n• ".join(_validation.errors), "Validation failed")
		return
	var overwrite: bool = data.track_id != ""
	if overwrite and data.track_id == TrackLibrary.BUILTIN_ID:
		_save_as()
		return
	var do_save := func() -> void:
		if TrackLibrary.save_track(data, true):
			_refresh_library()
			_status.text += "\nSaved as %s." % data.track_id
		else:
			_dialog_host.notify(TrackLibrary.last_error)
	if overwrite:
		_dialog_host.confirm("Overwrite saved track '%s'?" % data.track_name, do_save)
	else:
		do_save.call()


func _save_as() -> void:
	_dialog_host.prompt("Save as new track", data.track_name + (" (copy)" if data.track_id != "" else ""), func(n: String) -> void:
		var c: TrackData = data.copy()
		c.track_id = ""
		c.track_name = n
		if TrackLibrary.save_track(c):
			_load(c)
			_refresh_library()
		else:
			_dialog_host.notify(TrackLibrary.last_error))


func _selected_id() -> String:
	var s: PackedInt32Array = _library.get_selected_items()
	return _lib_ids[s[0]] if s.size() > 0 else ""


func _open_selected() -> void:
	if _selected_id() != "":
		_load(TrackLibrary.load_track(_selected_id()))


func _duplicate() -> void:
	var id: String = _selected_id()
	if id != "" and TrackLibrary.duplicate_track(id) != null:
		_refresh_library()


func _rename() -> void:
	var id: String = _selected_id()
	if id == "":
		return
	_dialog_host.prompt("Rename track", TrackLibrary.load_track(id).track_name, func(n: String) -> void:
		if not TrackLibrary.rename_track(id, n):
			_dialog_host.notify(TrackLibrary.last_error)
		_refresh_library())


func _delete() -> void:
	var id: String = _selected_id()
	if id == "":
		return
	_dialog_host.confirm("Delete track '%s'? Experiments that used it can no longer replay it." % TrackLibrary.load_track(id).track_name, func() -> void:
		if not TrackLibrary.delete_track(id):
			_dialog_host.notify(TrackLibrary.last_error)
		_refresh_library())


func _export() -> void:
	var t: TrackData = data
	_dialog_host.pick_file(true, "*.json ; Track JSON", func(path: String) -> void:
		if Storage.write_json(path, t.to_dict()):
			_status.text += "\nExported to %s" % path, "%s.track.json" % t.track_name.validate_filename())


func _import() -> void:
	_dialog_host.pick_file(false, "*.json ; Track JSON", func(path: String) -> void:
		var t: TrackData = TrackLibrary.import_track(path)
		if t == null:
			_dialog_host.notify(TrackLibrary.last_error, "Import rejected")
		else:
			_load(t)
			_refresh_library())


func _use() -> void:
	if data.track_id == "" or not _validation.valid:
		_dialog_host.notify("Save a valid track first.")
		return
	TrackLibrary.set_selected_id(data.track_id)
	var sets: Dictionary = TrackLibrary.load_sets()
	if TrackLibrary.set_of(data.track_id) == "":
		TrackLibrary.assign(data.track_id, "training")
	_status.text += "\nSelected for training/driving (added to the training set)."


func _refresh_library() -> void:
	_library.clear()
	_lib_ids.clear()
	for t in TrackLibrary.list():
		_library.add_item("%s  •  %.0f px  •  %d corners  •  diff %.1f" % [t.name, t.length, t.corners, t.difficulty])
		_lib_ids.append(t.id)
