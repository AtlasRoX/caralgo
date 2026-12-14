class_name KeyboardCarController
extends Node
## Reads the Input Map and feeds a Car through its public control interface.
## An AI controller replaces this node and calls the same set_controls().

@export var car: Car


func _ready() -> void:
	process_physics_priority = -1 # Run before the car's physics tick.


func activate() -> void:
	if car:
		car.claim_control(self)


func is_active() -> bool:
	return car != null and car.active_controller == self


func _physics_process(_delta: float) -> void:
	if not is_active():
		return
	car.set_controls(
		Input.get_axis(&"brake", &"accelerate"),
		Input.get_axis(&"steer_left", &"steer_right"),
		0.0,
		Input.get_action_strength(&"handbrake"))
