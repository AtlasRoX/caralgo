class_name TracksPanel
extends VBoxContainer
## Track sets (training / validation / unseen test), strategy, per-track
## breakdown, transfer learning and generalization tests.

var dash: TrainingDashboard
var _list: ItemList
var _ids: Array[String] = []
var _strategy: OptionButton
var _aggregation: OptionButton
var _per_gen: SpinBox
var _val_every: SpinBox
var _breakdown: Label
var _model: OptionButton
var _model_ids: Array[String] = []
var _target: OptionButton
var _results: Tree
var _pending_compare: Dictionary = {}


func setup(d: TrainingDashboard) -> void:
	dash = d
	add_child(UITheme.heading("Track collection"))
	_list = ItemList.new()
	_list.custom_minimum_size.y = 170
	_list.select_mode = ItemList.SELECT_MULTI
	add_child(_list)
	add_child(UITheme.hbox([
		UITheme.button("→ Training", func() -> void: _assign("training")),
		UITheme.button("→ Validation", func() -> void: _assign("validation")),
		UITheme.button("→ Test (unseen)", func() -> void: _assign("test")),
		UITheme.button("Unassign", func() -> void: _assign("")),
	]))
	add_child(UITheme.hbox([
		UITheme.button("Show on map", _preview),
		UITheme.button("Generate 6 diverse", _generate_set, "Procedural: oval, technical, hairpins, S-curves, narrow, long straights"),
		UITheme.button("Track editor", func() -> void: dash.get_tree().change_scene_to_file("res://scenes/editor/track_editor.tscn")),
		UITheme.button("↻", refresh_tracks, "Reload track list"),
	]))
	add_child(UITheme.heading("Training strategy"))
	_strategy = UITheme.options(TrainingConfig.STRATEGY_NAMES, 0)
	_aggregation = UITheme.options(TrainingConfig.AGGREGATION_NAMES, TrainingConfig.Aggregation.MEAN_MINUS_STD)
	_per_gen = UITheme.spin(1, 20, 1, 2)
	_val_every = UITheme.spin(0, 1000, 1, 5, " gens")
	var g := GridContainer.new()
	g.columns = 2
	for row in [["Strategy", _strategy], ["Multi-track score", _aggregation], ["Tracks per gen (random)", _per_gen], ["Validate every", _val_every]]:
		g.add_child(UITheme.label(row[0], UITheme.MUTED, 12))
		g.add_child(row[1])
	add_child(UITheme.card(g))
	add_child(UITheme.heading("Per-track performance (last generation, training only)"))
	_breakdown = UITheme.label("—", UITheme.TEXT, 12)
	add_child(UITheme.card(_breakdown))
	add_child(UITheme.heading("Transfer learning & unseen testing"))
	_model = OptionButton.new()
	_target = OptionButton.new()
	var g2 := GridContainer.new()
	g2.columns = 2
	g2.add_child(UITheme.label("Model", UITheme.MUTED, 12))
	g2.add_child(_model)
	g2.add_child(UITheme.label("Target track", UITheme.MUTED, 12))
	g2.add_child(_target)
	add_child(UITheme.card(g2))
	add_child(UITheme.hbox([
		UITheme.button("Test on target", _test_target, "Run the model on the target track with no training"),
		UITheme.button("Test on unseen set", _test_unseen, "Generalization test on every Test-set track"),
	]))
	add_child(UITheme.hbox([
		UITheme.button("Adapt on target", _adapt, "Start a new session on the target, seeded from a COPY of the model"),
		UITheme.button("Compare before/after", _compare, "Original model vs its newest derived model on the target"),
	]))
	_results = Tree.new()
	_results.custom_minimum_size.y = 200
	_results.columns = 6
	_results.hide_root = true
	for i in 6:
		_results.set_column_title(i, ["Model / track", "Split", "Done", "Score", "Progress", "Best lap"][i])
	_results.column_titles_visible = true
	add_child(_results)
	dash.session.evaluation_finished.connect(_show_results)
	dash.session.validation_finished.connect(func(s: Dictionary) -> void: _show_results([s]))
	refresh_tracks()
	refresh_models()


func refresh_tracks() -> void:
	_list.clear()
	_ids.clear()
	_target.clear()
	var sets: Dictionary = TrackLibrary.load_sets()
	for t in TrackLibrary.list():
		var tag: String = TrackLibrary.set_of(t.id)
		var badge: String = {"training": "[TRAIN] ", "validation": "[VALID] ", "test": "[TEST]  "}.get(tag, "        ")
		_list.add_item("%s%s  •  %.0f px  •  %d corners  •  diff %.1f" % [badge, t.name, t.length, t.corners, t.difficulty])
		_list.set_item_custom_fg_color(_list.item_count - 1, {"training": UITheme.ACCENT, "validation": UITheme.SERIES[3], "test": UITheme.WARN}.get(tag, UITheme.MUTED))
		_ids.append(t.id)
		_target.add_item(t.name)
		_target.set_item_metadata(_target.item_count - 1, t.id)


func refresh_models() -> void:
	_model.clear()
	_model_ids.clear()
	for m in ModelLibrary.list():
		_model.add_item("%s  (%.0f)" % [m.name, m.best_fitness])
		_model_ids.append(m.id)


func write_into(c: TrainingConfig) -> void:
	var sets: Dictionary = TrackLibrary.load_sets()
	c.training_tracks = sets.training if sets.training.size() > 0 else [TrackLibrary.BUILTIN_ID]
	c.validation_tracks = sets.validation
	c.strategy = _strategy.selected
	if c.strategy == TrainingConfig.Strategy.SINGLE:
		c.training_tracks = [c.training_tracks[0]]
	c.aggregation = _aggregation.selected
	c.tracks_per_generation = int(_per_gen.value)
	c.validation_interval = int(_val_every.value)


func _assign(set_name: String) -> void:
	for i in _list.get_selected_items():
		TrackLibrary.assign(_ids[i], set_name)
	refresh_tracks()
	dash.logger.add_line("config", "Track sets updated (applies to the next new session).")


func _preview() -> void:
	var sel: PackedInt32Array = _list.get_selected_items()
	if sel.is_empty() or dash.session.state in [GenerationManager.State.RUNNING, GenerationManager.State.EVALUATING]:
		return
	var t: TrackData = TrackLibrary.load_track(_ids[sel[0]])
	if t:
		dash.track.track_data = t
		TrackLibrary.set_selected_id(t.track_id)
		dash.set_camera_mode(TrainingDashboard.CameraMode.OVERVIEW)


func _generate_set() -> void:
	var presets: Array = [
		["Oval", 6, 0.1, 0.0, 0.2, 200.0, 0.8],
		["Technical", 14, 0.6, 0.7, 0.6, 150.0, 0.3],
		["Hairpins", 10, 0.8, 0.9, 0.4, 150.0, 0.2],
		["S-curves", 12, 0.4, 0.8, 0.7, 160.0, 0.4],
		["Narrow", 10, 0.5, 0.5, 0.5, 110.0, 0.4],
		["Long straights", 8, 0.3, 0.2, 0.3, 170.0, 1.0],
	]
	var made: int = 0
	for k in presets.size():
		var pr: Array = presets[k]
		var p := ProceduralTrackGenerator.Params.new()
		p.turns = pr[1]
		p.sharpness = pr[2]
		p.complexity = pr[3]
		p.irregularity = pr[4]
		p.road_width = pr[5]
		p.stretch = pr[6]
		p.rng_seed = randi() % 100000
		var r: Dictionary = ProceduralTrackGenerator.generate(p)
		if r.track:
			r.track.track_name = "%s %d" % [pr[0], p.rng_seed]
			if TrackLibrary.save_track(r.track):
				made += 1
		else:
			dash.logger.add_line("error", "%s generation failed: %s" % [pr[0], ", ".join(r.errors)])
	dash.logger.add_line("info", "Generated %d procedural tracks. Assign them to training / validation / test sets." % made)
	refresh_tracks()


func refresh_breakdown() -> void:
	var h: Array[Dictionary] = dash.session.history
	if h.is_empty():
		_breakdown.text = "—"
		return
	var rows: PackedStringArray = []
	for t in h[-1].get("tracks", []):
		rows.append("%-22s completed %4d   best %.3f   mean %.3f" % [str(t.track_name).left(22), t.completed, t.best_score, t.mean_score])
	_breakdown.text = "\n".join(rows)


func _selected_model() -> Dictionary:
	if _model.selected < 0 or _model.selected >= _model_ids.size():
		dash.notify("Save or import a model first (Models tab).")
		return {}
	var id: String = _model_ids[_model.selected]
	var net: NeuralNetwork = ModelLibrary.load_network(id)
	if net == null:
		dash.notify("Model could not be loaded: " + ModelLibrary.last_error)
		return {}
	var rec: Dictionary = ModelLibrary.load_record(id)
	return {"label": rec.name, "network": net, "model_id": id}


func _target_id() -> String:
	return str(_target.get_item_metadata(_target.selected)) if _target.selected >= 0 else ""


func _test_target() -> void:
	var m: Dictionary = _selected_model()
	if not m.is_empty() and _target_id() != "":
		dash.session.evaluate_models([m], [_target_id()], "transfer-test")


func _test_unseen() -> void:
	var m: Dictionary = _selected_model()
	var test_ids: Array = TrackLibrary.load_sets().test
	if m.is_empty():
		return
	if test_ids.is_empty():
		dash.notify("Assign at least one track to the Test (unseen) set.")
		return
	var trained_on: Array = ModelLibrary.load_record(m.model_id).get("tracks", [])
	for t in test_ids:
		if t in trained_on:
			dash.notify("Track %s was used to train this model, so it is not unseen. Remove it from the Test set." % t)
			return
	dash.session.evaluate_models([m], test_ids, "test")


func _adapt() -> void:
	var m: Dictionary = _selected_model()
	if m.is_empty() or _target_id() == "":
		return
	var cfg: TrainingConfig = dash.config_panel.read_config()
	cfg.init_model_id = m.model_id
	cfg.training_tracks = [_target_id()]
	cfg.strategy = TrainingConfig.Strategy.SINGLE
	cfg.validation_tracks = []
	dash.prompt("Adaptation experiment name", "Adapt %s → %s" % [m.label, _target.get_item_text(_target.selected)], func(n: String) -> void:
		if dash.session.start_session(cfg, n):
			dash.logger.add_line("model", "Adapting a copy of '%s'. The original model file is not modified; save the result as a new derived model." % m.label))


func _compare() -> void:
	var m: Dictionary = _selected_model()
	if m.is_empty() or _target_id() == "":
		return
	var kids: Array[Dictionary] = ModelLibrary.children_of(m.model_id)
	if kids.is_empty():
		dash.notify("No derived model of '%s' yet. Adapt it, then save the best model." % m.label)
		return
	kids.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.created > b.created)
	var after: NeuralNetwork = ModelLibrary.load_network(kids[0].id)
	dash.session.evaluate_models([m, {"label": kids[0].name + " (after)", "network": after, "model_id": kids[0].id}], [_target_id()], "before-after")


func _show_results(results: Array) -> void:
	_results.clear()
	var root: TreeItem = _results.create_item()
	for s in results:
		var it: TreeItem = _results.create_item(root)
		it.set_text(0, str(s.get("label", "Best of gen %d" % s.get("generation", 0))))
		it.set_text(1, str(s.get("split", s.get("purpose", ""))))
		it.set_text(2, "%.0f%%" % (s.completion_rate * 100.0))
		it.set_text(3, "%.3f" % s.mean_score)
		it.set_text(4, "%.0f%%" % (s.mean_progress * 100.0))
		it.set_text(5, UITheme.fmt_time(s.best_lap_time))
		for c in 6:
			it.set_custom_color(c, UITheme.WARN if str(s.get("split", s.get("purpose", ""))) in ["test", "transfer-test"] else UITheme.TEXT)
		for row in s.per_track:
			var r: TreeItem = _results.create_item(it)
			r.set_text(0, "  " + str(row.track_name))
			r.set_text(1, row.status)
			r.set_text(2, "yes" if row.finished else "no")
			r.set_text(3, "%.3f" % row.score)
			r.set_text(4, "%.0f%%" % (row.progress * 100.0))
			r.set_text(5, UITheme.fmt_time(row.lap_time))
	dash.tabs.current_tab = 3
