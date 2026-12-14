class_name NeuralNetwork
extends RefCounted
## Feedforward network built from NeuralLayer. No external dependencies.
## Parameters can be read/written as one flat array (genome) for evolution.

const FORMAT_VERSION := 1

var layers: Array[NeuralLayer] = []


## sizes: [inputs, hidden..., outputs]. rng_seed < 0 leaves weights at zero.
static func create(sizes: PackedInt32Array,
		hidden_activation: NeuralLayer.Activation = NeuralLayer.Activation.TANH,
		output_activation: NeuralLayer.Activation = NeuralLayer.Activation.TANH,
		rng_seed: int = 0) -> NeuralNetwork:
	assert(sizes.size() >= 2, "NeuralNetwork needs at least input and output sizes.")
	var net := NeuralNetwork.new()
	for i in sizes.size() - 1:
		var act: NeuralLayer.Activation = output_activation if i == sizes.size() - 2 else hidden_activation
		net.layers.append(NeuralLayer.new(sizes[i], sizes[i + 1], act))
	if rng_seed >= 0:
		net.randomize_parameters(rng_seed)
	return net


func randomize_parameters(rng_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	for layer in layers:
		layer.randomize_parameters(rng)


func forward(inputs: PackedFloat32Array) -> PackedFloat32Array:
	assert(inputs.size() >= input_size(), "Too few network inputs.")
	var x: PackedFloat32Array = inputs
	for layer in layers:
		x = layer.forward(x)
	return x


func input_size() -> int:
	return layers[0].input_size if layers.size() > 0 else 0


func output_size() -> int:
	return layers[-1].output_size if layers.size() > 0 else 0


func get_layer_sizes() -> PackedInt32Array:
	var sizes := PackedInt32Array()
	if layers.is_empty():
		return sizes
	sizes.append(layers[0].input_size)
	for layer in layers:
		sizes.append(layer.output_size)
	return sizes


func describe() -> String:
	var parts: PackedStringArray = []
	for s in get_layer_sizes():
		parts.append(str(s))
	return "-".join(parts) + " (%d params)" % parameter_count()


func parameter_count() -> int:
	var n: int = 0
	for layer in layers:
		n += layer.parameter_count()
	return n


# --- Per-layer access -------------------------------------------------------

func get_weights(layer_index: int) -> PackedFloat32Array:
	return layers[layer_index].weights.duplicate()


func set_weights(layer_index: int, values: PackedFloat32Array) -> void:
	assert(values.size() == layers[layer_index].weights.size(), "Weight count mismatch.")
	layers[layer_index].weights = values.duplicate()


func get_biases(layer_index: int) -> PackedFloat32Array:
	return layers[layer_index].biases.duplicate()


func set_biases(layer_index: int, values: PackedFloat32Array) -> void:
	assert(values.size() == layers[layer_index].biases.size(), "Bias count mismatch.")
	layers[layer_index].biases = values.duplicate()


# --- Flat parameter vector (genome) ------------------------------------------

## All parameters, layer by layer: weights then biases.
func get_parameters() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for layer in layers:
		out.append_array(layer.weights)
		out.append_array(layer.biases)
	return out


func set_parameters(values: PackedFloat32Array) -> void:
	assert(values.size() == parameter_count(), "Parameter count mismatch.")
	var k: int = 0
	for layer in layers:
		var nw: int = layer.weights.size()
		layer.weights = values.slice(k, k + nw)
		k += nw
		var nb: int = layer.biases.size()
		layer.biases = values.slice(k, k + nb)
		k += nb


# --- Copy / serialization -----------------------------------------------------

## Deep copy: the clone shares no arrays with this network.
func clone() -> NeuralNetwork:
	var net := NeuralNetwork.new()
	for layer in layers:
		net.layers.append(layer.copy())
	return net


func to_dict() -> Dictionary:
	var activations: Array = []
	for layer in layers:
		activations.append(int(layer.activation))
	return {
		"version": FORMAT_VERSION,
		"sizes": Array(get_layer_sizes()),
		"activations": activations,
		"parameters": Array(get_parameters()),
	}


static func from_dict(data: Dictionary) -> NeuralNetwork:
	var sizes := PackedInt32Array(data.get("sizes", []))
	var acts: Array = data.get("activations", [])
	var net := NeuralNetwork.new()
	for i in sizes.size() - 1:
		var act: int = int(acts[i]) if i < acts.size() else NeuralLayer.Activation.TANH
		net.layers.append(NeuralLayer.new(sizes[i], sizes[i + 1], act as NeuralLayer.Activation))
	net.set_parameters(PackedFloat32Array(data.get("parameters", [])))
	return net


func to_json() -> String:
	return JSON.stringify(to_dict())


static func from_json(text: String) -> NeuralNetwork:
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_error("NeuralNetwork.from_json: invalid JSON.")
		return null
	return from_dict(parsed)


func save(path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(to_json())
	return OK


static func load_from(path: String) -> NeuralNetwork:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("NeuralNetwork.load_from: cannot open %s" % path)
		return null
	return from_json(f.get_as_text())
