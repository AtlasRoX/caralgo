class_name AIController
extends Node
## Feeds sensor + vehicle state into a NeuralNetwork and drives the Car through
## set_controls(). Never touches vehicle physics directly.
##
## Inputs:  sensor readings (0..1), forward speed (-1..1), lateral speed (-1..1)
## Outputs (tanh, -1..1): steering, throttle, brake, handbrake.
##   steering = out0;  throttle = (out1 + 1) / 2;
##   brake = max(out2, 0);  handbrake = max(out3, 0).
## Brakes only engage on the positive half so untrained networks are not
## permanently half-braked (which would stall every car in generation 0).

const OUTPUT_COUNT := 4
const STATE_INPUTS := 2

@export var car: Car
@export var hidden_layers: PackedInt32Array = PackedInt32Array([12, 8])
@export var rng_seed: int = 1
## Lateral speed (px/s) mapped to +-1.
@export var lateral_speed_scale: float = 300.0
## Run the network every N physics ticks; controls are held in between.
@export_range(1, 10) var decision_interval: int = 1

var _tick: int = 0

var network: NeuralNetwork
var inputs := PackedFloat32Array()
var outputs := PackedFloat32Array() ## Raw network outputs (last tick).
var steering: float = 0.0
var throttle: float = 0.0
var brake: float = 0.0
var handbrake: float = 0.0


func _ready() -> void:
	process_physics_priority = -1 # Before the car's physics tick.
	if network == null:
		build_network()


func get_input_count() -> int:
	var sensors: int = car.sensors.sensor_count() if car and car.sensors else 9
	return sensors + STATE_INPUTS


func build_network(p_seed: int = rng_seed) -> void:
	rng_seed = p_seed
	var sizes := PackedInt32Array([get_input_count()])
	sizes.append_array(hidden_layers)
	sizes.append(OUTPUT_COUNT)
	set_network(NeuralNetwork.create(sizes, NeuralLayer.Activation.TANH, NeuralLayer.Activation.TANH, rng_seed))


func set_network(net: NeuralNetwork) -> void:
	assert(net.output_size() == OUTPUT_COUNT, "AIController needs a 4-output network.")
	network = net
	inputs.resize(net.input_size())
	inputs.fill(0.0)


## Take over the car (keyboard or other controllers stop sending).
func activate() -> void:
	if car:
		car.claim_control(self)


func is_active() -> bool:
	return car != null and car.active_controller == self


func _physics_process(_delta: float) -> void:
	if not is_active() or network == null:
		return
	_tick += 1
	if _tick < decision_interval:
		car.set_controls(throttle, steering, brake, handbrake)
		return
	_tick = 0
	_collect_inputs()
	outputs = network.forward(inputs)
	steering = clampf(outputs[0], -1.0, 1.0)
	throttle = clampf((outputs[1] + 1.0) * 0.5, 0.0, 1.0)
	brake = clampf(outputs[2], 0.0, 1.0)
	handbrake = clampf(outputs[3], 0.0, 1.0)
	car.set_controls(throttle, steering, brake, handbrake)


func _collect_inputs() -> void:
	var readings: PackedFloat32Array = car.sensors.readings
	var n: int = mini(readings.size(), inputs.size() - STATE_INPUTS)
	for i in n:
		inputs[i] = readings[i]
	var k: int = inputs.size() - STATE_INPUTS
	inputs[k] = clampf(car.state.forward_speed / car.physics.max_forward_speed, -1.0, 1.0)
	inputs[k + 1] = clampf(car.state.lateral_speed / lateral_speed_scale, -1.0, 1.0)
