class_name NeuralLayer
extends RefCounted
## One fully connected layer: outputs = activation(W * inputs + b).
## Weights are row-major: weights[o * input_size + i]. Output buffer is reused,
## so forward() allocates nothing.

enum Activation { LINEAR, TANH, SIGMOID, RELU }

var input_size: int
var output_size: int
var activation: Activation
var weights := PackedFloat32Array()
var biases := PackedFloat32Array()
var outputs := PackedFloat32Array()


func _init(p_inputs: int = 1, p_outputs: int = 1, p_activation: Activation = Activation.TANH) -> void:
	input_size = p_inputs
	output_size = p_outputs
	activation = p_activation
	weights.resize(input_size * output_size)
	biases.resize(output_size)
	outputs.resize(output_size)


## Xavier/Glorot uniform: keeps tanh/sigmoid out of saturation at start.
func randomize_parameters(rng: RandomNumberGenerator) -> void:
	var limit: float = sqrt(6.0 / float(input_size + output_size))
	for i in weights.size():
		weights[i] = rng.randf_range(-limit, limit)
	for i in biases.size():
		biases[i] = rng.randf_range(-0.1, 0.1)


func parameter_count() -> int:
	return weights.size() + biases.size()


## Returns the internal output buffer (valid until the next forward call).
func forward(inputs: PackedFloat32Array) -> PackedFloat32Array:
	var w_index: int = 0
	for o in output_size:
		var sum: float = biases[o]
		for i in input_size:
			sum += weights[w_index] * inputs[i]
			w_index += 1
		outputs[o] = _activate(sum)
	return outputs


func _activate(x: float) -> float:
	match activation:
		Activation.TANH:
			return tanh(x)
		Activation.SIGMOID:
			return 1.0 / (1.0 + exp(-x))
		Activation.RELU:
			return maxf(x, 0.0)
	return x


func copy() -> NeuralLayer:
	var l := NeuralLayer.new(input_size, output_size, activation)
	l.weights = weights.duplicate()
	l.biases = biases.duplicate()
	return l
