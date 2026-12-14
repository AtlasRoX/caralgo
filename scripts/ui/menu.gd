extends Control
## Start screen.


func _ready() -> void:
	Storage.ensure_dirs()
	theme = UITheme.get_theme()
	var bg := ColorRect.new()
	bg.color = UITheme.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 420
	v.add_theme_constant_override("separation", 10)
	center.add_child(v)
	v.add_child(UITheme.label("CARALGO", UITheme.TEXT, 34))
	v.add_child(UITheme.label("Evolutionary AI racing simulator", UITheme.MUTED, 14))
	v.add_child(HSeparator.new())
	for item in [
		["Training dashboard", "res://scenes/ui/training_dashboard.tscn", "Evolve neural-network drivers, analyse, save models."],
		["Track editor", "res://scenes/editor/track_editor.tscn", "Draw, generate, validate and manage tracks."],
		["Drive (sandbox)", "res://scenes/main.tscn", "Drive manually or watch a saved model. T toggles AI."],
	]:
		var b := UITheme.button(item[0], func() -> void: get_tree().change_scene_to_file(item[1]), item[2])
		b.custom_minimum_size.y = 44
		v.add_child(b)
		v.add_child(UITheme.label(item[2], UITheme.MUTED, 12))
	v.add_child(HSeparator.new())
	var native: bool = NativeBackend.is_available()
	v.add_child(UITheme.label("Simulation core: %s" % ("native C++ (%d threads)" % OS.get_processor_count() if native else "GDScript fallback — build native/ for large populations"), UITheme.GOOD if native else UITheme.WARN, 12))
	v.add_child(UITheme.label("Selected track: %s" % TrackLibrary.load_selected().track_name, UITheme.MUTED, 12))
	v.add_child(UITheme.label("Data: %s" % ProjectSettings.globalize_path("user://"), UITheme.MUTED, 11))
	v.add_child(UITheme.button("Quit", func() -> void: get_tree().quit()))
