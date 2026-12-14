class_name ModelsPanel
extends VBoxContainer
## Model library, lineage, comparison, checkpoints, experiments, import/export.

var dash: TrainingDashboard
var _search: LineEdit
var _sort: OptionButton
var _fav_only: CheckBox
var _exp_filter: OptionButton
var _list: ItemList
var _ids: Array[String] = []
var _details: Label
var _checkpoints: ItemList
var _cp_paths: PackedStringArray = []
var _experiments: ItemList
var _exp_ids: Array[String] = []
var _cmp_chart: Control
var _cmp_data: Array = []


func setup(d: TrainingDashboard) -> void:
	dash = d
	add_child(UITheme.heading("Model library"))
	add_child(UITheme.hbox([UITheme.button("Save best of session", _save_best, "Save the session's best network as a NEW model"),
		UITheme.button("Import…", _import), UITheme.button("↻", refresh)]))
	_search = LineEdit.new()
	_search.placeholder_text = "Search name / description"
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_t: String) -> void: refresh())
	_sort = UITheme.options(["Newest", "Fitness", "Lap time"])
	_sort.item_selected.connect(func(_i: int) -> void: refresh())
	_fav_only = CheckBox.new()
	_fav_only.text = "★ only"
	_fav_only.toggled.connect(func(_b: bool) -> void: refresh())
	add_child(UITheme.hbox([_search, _sort, _fav_only]))
	_exp_filter = OptionButton.new()
	_exp_filter.item_selected.connect(func(_i: int) -> void: refresh())
	add_child(UITheme.hbox([UITheme.label("Experiment", UITheme.MUTED, 12), _exp_filter]))
	_list = ItemList.new()
	_list.custom_minimum_size.y = 170
	_list.select_mode = ItemList.SELECT_MULTI
	_list.item_selected.connect(func(_i: int) -> void: _show_details())
	_list.multi_selected.connect(func(_i: int, _s: bool) -> void: _show_details())
	add_child(_list)
	add_child(UITheme.hbox([
		UITheme.button("★", func() -> void: _each(func(id: String) -> void: ModelLibrary.set_favorite(id, not ModelLibrary.load_record(id).get("favorite", false)))),
		UITheme.button("Rename", _rename), UITheme.button("Duplicate", func() -> void: _each(func(id: String) -> void: ModelLibrary.duplicate_model(id))),
		UITheme.button("Export…", _export), UITheme.button("Delete", _delete)]))
	add_child(UITheme.hbox([UITheme.button("Compare selected on test set", _compare, "Runs every selected model on the same tracks under identical conditions"),
		UITheme.button("Drive manually", _drive, "Open the sandbox with this model as the AI driver (T toggles AI)")]))
	_details = UITheme.label("Select a model.", UITheme.TEXT, 12)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD
	add_child(UITheme.card(_details))
	_cmp_chart = Control.new()
	_cmp_chart.custom_minimum_size.y = 0
	_cmp_chart.draw.connect(_draw_compare)
	add_child(_cmp_chart)
	add_child(UITheme.heading("Checkpoints (current experiment)"))
	_checkpoints = ItemList.new()
	_checkpoints.custom_minimum_size.y = 110
	add_child(_checkpoints)
	add_child(UITheme.hbox([UITheme.button("Save now", func() -> void: dash.session.save_checkpoint(); refresh()),
		UITheme.button("Restore", _restore), UITheme.button("Keep newest 5", _prune)]))
	add_child(UITheme.heading("Experiments"))
	_experiments = ItemList.new()
	_experiments.custom_minimum_size.y = 130
	_experiments.item_selected.connect(func(_i: int) -> void: _refresh_checkpoints())
	add_child(_experiments)
	add_child(UITheme.hbox([UITheme.button("Reopen latest checkpoint", _reopen), UITheme.button("Rename", _rename_exp),
		UITheme.button("Export archive…", _export_exp), UITheme.button("Import archive…", _import_exp), UITheme.button("Delete", _delete_exp)]))
	dash.session.evaluation_finished.connect(_on_eval)
	dash.session.generation_finished.connect(func(_s: Dictionary) -> void: if dash.session.generation % 5 == 0: _refresh_checkpoints())
	refresh()


func refresh() -> void:
	var exps: Array[Dictionary] = ExperimentStore.list()
	var cur_filter: String = str(_exp_filter.get_item_metadata(_exp_filter.selected)) if _exp_filter.selected > 0 else ""
	_exp_filter.clear()
	_exp_filter.add_item("All")
	for e in exps:
		_exp_filter.add_item(e.name)
		_exp_filter.set_item_metadata(_exp_filter.item_count - 1, e.id)
		if e.id == cur_filter:
			_exp_filter.select(_exp_filter.item_count - 1)
	var models: Array[Dictionary] = ModelLibrary.list(_search.text, cur_filter, ["created", "fitness", "lap_time"][_sort.selected], _fav_only.button_pressed)
	_list.clear()
	_ids.clear()
	for m in models:
		_list.add_item("%s%s  •  fit %.0f  •  lap %s  •  gen %d" % ["★ " if m.get("favorite", false) else "", m.name, m.best_fitness, UITheme.fmt_time(m.best_lap_time), m.generation])
		_ids.append(m.id)
	if models.is_empty():
		_list.add_item("No models yet — train, then 'Save best of session'.")
		_list.set_item_disabled(0, true)
	_experiments.clear()
	_exp_ids.clear()
	for e in exps:
		_experiments.add_item("%s  •  %d gens  •  best %.0f  •  %d ckpt" % [e.name, e.generations, e.best_fitness, e.checkpoints])
		_exp_ids.append(e.id)
	_refresh_checkpoints()
	dash.tracks_panel.refresh_models()


func _selected() -> Array[String]:
	var out: Array[String] = []
	for i in _list.get_selected_items():
		if i < _ids.size():
			out.append(_ids[i])
	return out


func _each(f: Callable) -> void:
	for id in _selected():
		f.call(id)
	refresh()


func _show_details() -> void:
	var sel: Array[String] = _selected()
	if sel.is_empty():
		return
	var r: Dictionary = ModelLibrary.load_record(sel[0])
	if r.is_empty():
		_details.text = "Error: " + ModelLibrary.last_error
		return
	var chain: PackedStringArray = []
	for m in ModelLibrary.lineage(sel[0]):
		chain.append("%s (%.0f)" % [m.name, float(m.get("best_fitness", 0))])
	var kids: Array[Dictionary] = ModelLibrary.children_of(sel[0])
	var ev: Array = r.get("evaluations", [])
	var last_ev: String = "—"
	if ev.size() > 0:
		var e: Dictionary = ev[-1]
		last_ev = "%s on %d track(s): completion %.0f%%, score %.3f" % [e.get("purpose", ""), e.tracks, e.completion_rate * 100.0, e.mean_score]
	var cfg: Dictionary = r.get("training_config", {})
	_details.text = "\n".join([
		"%s  [%s]" % [r.name, r.id],
		r.description if r.description != "" else "(no description)",
		"Created %s  •  generation %d  •  seed %d" % [r.created, r.generation, r.seed],
		"Architecture %s" % GenerationManager._sizes_str(PackedInt32Array(r.network.sizes)),
		"Best fitness %.1f  •  best lap %s  •  completion %.0f%%" % [r.best_fitness, UITheme.fmt_time(r.best_lap_time), r.completion_rate * 100.0],
		"Strategy %s  •  experiment %s" % [TrainingConfig.STRATEGY_NAMES[int(cfg.get("strategy", 0))], r.experiment_id],
		"Lineage: " + " → ".join(chain),
		"Derived models: %d" % kids.size(),
		"Last evaluation: " + last_ev,
	])


func _save_best() -> void:
	if dash.session.best_ever_genome.is_empty():
		dash.notify("No trained network in this session yet.")
		return
	dash.prompt("Model name", "%s best g%d" % [dash.session.experiment.get("name", "Session"), dash.session.best_ever_generation], func(n: String) -> void:
		dash.session.save_best_model(n)
		refresh())


func _rename() -> void:
	var sel: Array[String] = _selected()
	if sel.size() != 1:
		return
	dash.prompt("New name", ModelLibrary.load_record(sel[0]).get("name", ""), func(n: String) -> void:
		ModelLibrary.rename(sel[0], n)
		refresh())


func _delete() -> void:
	var sel: Array[String] = _selected()
	if sel.is_empty():
		return
	dash.confirm("Permanently delete %d model(s)? Derived models keep their parent link." % sel.size(), func() -> void:
		for id in sel:
			ModelLibrary.delete_model(id)
		refresh())


func _export() -> void:
	var sel: Array[String] = _selected()
	if sel.size() != 1:
		dash.notify("Select one model to export.")
		return
	var rec: Dictionary = ModelLibrary.load_record(sel[0])
	dash.pick_file(true, "*.json ; Model JSON", func(path: String) -> void:
		if FileAccess.file_exists(path):
			dash.confirm("Overwrite %s?" % path.get_file(), func() -> void: _do_export(sel[0], path))
		else:
			_do_export(sel[0], path), "%s.model.json" % str(rec.name).validate_filename())


func _do_export(id: String, path: String) -> void:
	if ModelLibrary.export_model(id, path):
		dash.logger.add_line("model", "Exported model to %s." % path)
	else:
		dash.notify("Export failed: " + Storage.last_error)


func _import() -> void:
	dash.pick_file(false, "*.json ; Model JSON", func(path: String) -> void:
		var rec: Dictionary = ModelLibrary.import_model(path)
		if rec.is_empty():
			dash.notify(ModelLibrary.last_error, "Import rejected")
		else:
			dash.logger.add_line("model", "Imported model '%s' as %s." % [rec.name, rec.id])
			refresh())


func _compare() -> void:
	var sel: Array[String] = _selected()
	if sel.size() < 2:
		dash.notify("Select two or more models.")
		return
	var tracks: Array = TrackLibrary.load_sets().test
	if tracks.is_empty():
		tracks = TrackLibrary.load_sets().training
	var models: Array = []
	for id in sel:
		var net: NeuralNetwork = ModelLibrary.load_network(id)
		if net:
			models.append({"label": ModelLibrary.load_record(id).name, "network": net, "model_id": id})
	dash.session.evaluate_models(models, tracks, "compare")


func _on_eval(results: Array) -> void:
	_cmp_data = results
	_cmp_chart.custom_minimum_size.y = 40 + 26 * results.size() if results.size() > 1 else 0
	_cmp_chart.queue_redraw()
	refresh()


func _draw_compare() -> void:
	if _cmp_data.size() < 2:
		return
	var font: Font = get_theme_default_font()
	var w: float = _cmp_chart.size.x
	_cmp_chart.draw_string(font, Vector2(0, 14), "Comparison (same tracks, same rules): completion / mean score / best lap", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UITheme.MUTED)
	for k in _cmp_data.size():
		var s: Dictionary = _cmp_data[k]
		var y: float = 24 + k * 26
		_cmp_chart.draw_string(font, Vector2(0, y + 13), str(s.label).left(18), HORIZONTAL_ALIGNMENT_LEFT, 130, 11, UITheme.TEXT)
		var bw: float = (w - 260) * s.completion_rate
		_cmp_chart.draw_rect(Rect2(135, y + 2, maxf(bw, 1), 8), UITheme.GOOD)
		_cmp_chart.draw_rect(Rect2(135, y + 12, maxf((w - 260) * s.mean_score, 1), 8), UITheme.ACCENT)
		_cmp_chart.draw_string(font, Vector2(w - 120, y + 13), "%.0f%% %.3f %s" % [s.completion_rate * 100.0, s.mean_score, UITheme.fmt_time(s.best_lap_time)], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UITheme.TEXT)


func _drive() -> void:
	var sel: Array[String] = _selected()
	if sel.size() != 1:
		return
	Storage.write_json(Storage.DIR_SETTINGS.path_join("sandbox_model.json"), {"id": sel[0]})
	dash.get_tree().change_scene_to_file("res://scenes/main.tscn")


func _current_exp_id() -> String:
	var sel: PackedInt32Array = _experiments.get_selected_items()
	if sel.size() > 0 and sel[0] < _exp_ids.size():
		return _exp_ids[sel[0]]
	return str(dash.session.experiment.get("id", ""))


func _refresh_checkpoints() -> void:
	_checkpoints.clear()
	var id: String = _current_exp_id()
	_cp_paths = ExperimentStore.list_checkpoints(id) if id != "" else PackedStringArray()
	for p in _cp_paths:
		_checkpoints.add_item(p.get_file())
	if _cp_paths.is_empty():
		_checkpoints.add_item("No checkpoints for this experiment.")
		_checkpoints.set_item_disabled(0, true)


func _restore() -> void:
	var sel: PackedInt32Array = _checkpoints.get_selected_items()
	if sel.is_empty() or sel[0] >= _cp_paths.size():
		return
	var path: String = _cp_paths[sel[0]]
	var go := func() -> void:
		if dash.session.restore_checkpoint(path):
			dash.analytics.refresh()
	if dash.session.state in [GenerationManager.State.RUNNING, GenerationManager.State.PAUSED]:
		dash.confirm("Stop the running session and restore %s?" % path.get_file(), func() -> void: dash.session.stop(); go.call())
	else:
		go.call()


func _prune() -> void:
	var id: String = _current_exp_id()
	if id == "":
		return
	dash.confirm("Delete all but the newest 5 checkpoints of this experiment?", func() -> void:
		var e: Dictionary = ExperimentStore.load_experiment(id)
		if not e.is_empty():
			dash.logger.add_line("checkpoint", "Removed %d old checkpoint(s)." % ExperimentStore.prune_checkpoints(e, 5))
		refresh())


func _reopen() -> void:
	var id: String = _current_exp_id()
	var cps: PackedStringArray = ExperimentStore.list_checkpoints(id)
	if cps.is_empty():
		dash.notify("This experiment has no checkpoint to reopen from. Its history and models remain available.")
		return
	if dash.session.state in [GenerationManager.State.RUNNING, GenerationManager.State.PAUSED]:
		dash.notify("Stop the running session first.")
		return
	if dash.session.restore_checkpoint(cps[-1]):
		dash.analytics.refresh()


func _rename_exp() -> void:
	var id: String = _current_exp_id()
	if id == "":
		return
	dash.prompt("Experiment name", str(ExperimentStore.load_experiment(id).get("name", "")), func(n: String) -> void:
		ExperimentStore.rename(id, n)
		refresh())


func _delete_exp() -> void:
	var id: String = _current_exp_id()
	if id == "" or id == dash.session.experiment.get("id", ""):
		dash.notify("Select a finished experiment (not the active one).")
		return
	dash.confirm("Delete this experiment and ALL its checkpoints? Saved models are kept.", func() -> void:
		ExperimentStore.delete_experiment(id)
		refresh())


func _export_exp() -> void:
	var id: String = _current_exp_id()
	if id == "":
		return
	dash.pick_file(true, "*.json ; Experiment archive", func(path: String) -> void:
		if ExperimentStore.export_archive(id, path):
			dash.logger.add_line("model", "Experiment archive written: %s" % path)
		else:
			dash.notify("Export failed: " + ExperimentStore.last_error), "experiment.archive.json")


func _import_exp() -> void:
	dash.pick_file(false, "*.json ; Experiment archive", func(path: String) -> void:
		var e: Dictionary = ExperimentStore.import_archive(path)
		if e.is_empty():
			dash.notify(ExperimentStore.last_error, "Import rejected")
		else:
			dash.logger.add_line("model", "Imported experiment '%s'." % e.name)
			refresh())
