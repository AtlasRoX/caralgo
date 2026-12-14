extends Node2D
## Wires the sandbox: spawns the car at the start line, global hotkeys.

@export var spawn_back_offset: float = 40.0

@onready var track: Track = $Track
@onready var car: Car = $Car
@onready var camera: CameraController = $Camera
@onready var keyboard: KeyboardCarController = $KeyboardController
@onready var ai: AIController = $AIController


func _ready() -> void:
	track.track_data = TrackLibrary.load_selected()
	var pick: Variant = Storage.read_json(Storage.DIR_SETTINGS.path_join("sandbox_model.json"))
	if pick is Dictionary:
		var net: NeuralNetwork = ModelLibrary.load_network(str(pick.get("id", "")))
		if net and net.input_size() == ai.get_input_count():
			ai.set_network(net)
			ai.activate()
		Storage.delete_file(Storage.DIR_SETTINGS.path_join("sandbox_model.json"))
	if not ai.is_active():
		keyboard.activate()
	reset_car()
	follow_car()


func reset_car() -> void:
	var xform: Transform2D = track.get_start_transform()
	xform.origin -= xform.x.normalized() * spawn_back_offset
	car.reset_to(xform)
	var skids := car.get_node_or_null("SkidMarks")
	if skids:
		skids.clear()


func follow_car() -> void:
	camera.follow(car, 0.9)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		get_tree().change_scene_to_file("res://scenes/menu.tscn")
	elif event.is_action_pressed(&"reset_car"):
		reset_car()
	elif event.is_action_pressed(&"toggle_follow"):
		follow_car()
	elif event.is_action_pressed(&"toggle_debug"):
		car.debug_draw = not car.debug_draw
	elif event.is_action_pressed(&"toggle_ai"):
		if ai.is_active():
			keyboard.activate()
		else:
			ai.activate()
	elif event.is_action_pressed(&"new_network"):
		ai.build_network(randi())
		reset_car()
	elif event.is_action_pressed(&"toggle_sensors") and car.sensors:
		car.sensors.debug_visible = not car.sensors.debug_visible
