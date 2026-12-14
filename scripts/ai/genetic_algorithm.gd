class_name GeneticAlgorithm
extends RefCounted
## Pure genetic operators on flat genomes (NeuralNetwork.get_parameters()).
## Owns its own seeded RNG: same seed + same fitness values => same offspring.

enum Selection { TOURNAMENT, ROULETTE }
enum CrossoverMethod { UNIFORM, ARITHMETIC }

var rng := RandomNumberGenerator.new()

# Selection.
var selection: Selection = Selection.TOURNAMENT
var elite_fraction: float = 0.05
var tournament_size: int = 3
# Crossover.
var crossover_method: CrossoverMethod = CrossoverMethod.UNIFORM
var crossover_rate: float = 0.7
# Mutation (Gaussian).
var mutation_rate: float = 0.08
var mutation_strength: float = 0.25
var max_weight: float = 4.0
# Adaptive mutation: strength grows while the best fitness stagnates.
var adaptive_mutation: bool = true
var base_mutation_strength: float = 0.25
var min_mutation_strength: float = 0.05
var max_mutation_strength: float = 0.8
var stagnation_generations: int = 4
# Diversity: fraction of each generation replaced by fresh random genomes.
var random_immigrant_fraction: float = 0.03

var last_elite_count: int = 0
var _best_ever: float = -INF
var _stagnant: int = 0


func set_seed(value: int) -> void:
	rng.seed = value
	rng.state = 0
	rng.seed = value


## Ranked indices, best first. Ties broken by index (deterministic).
static func rank(fitness: PackedFloat32Array) -> PackedInt32Array:
	var idx: Array = range(fitness.size())
	idx.sort_custom(func(a: int, b: int) -> bool:
		return fitness[a] > fitness[b] or (fitness[a] == fitness[b] and a < b))
	return PackedInt32Array(idx)


## Builds the next generation. make_random: Callable() -> PackedFloat32Array.
func evolve(genomes: Array[PackedFloat32Array], fitness: PackedFloat32Array, make_random: Callable) -> Array[PackedFloat32Array]:
	var n: int = genomes.size()
	assert(fitness.size() == n, "One fitness value per genome required.")
	var order: PackedInt32Array = rank(fitness)
	_update_adaptive(fitness[order[0]])

	var next: Array[PackedFloat32Array] = []
	last_elite_count = clampi(int(round(n * elite_fraction)), 1, n)
	for i in last_elite_count:
		next.append(genomes[order[i]].duplicate()) # Elites: unchanged copies.

	var immigrants: int = int(round(n * random_immigrant_fraction))
	while next.size() < n - immigrants:
		var a: PackedFloat32Array = genomes[select_parent(fitness, order)]
		var child: PackedFloat32Array
		if rng.randf() < crossover_rate:
			var b: PackedFloat32Array = genomes[select_parent(fitness, order)]
			child = crossover(a, b)
		else:
			child = a.duplicate()
		mutate(child)
		next.append(child)
	while next.size() < n:
		next.append(make_random.call())
	return next


func select_parent(fitness: PackedFloat32Array, order: PackedInt32Array) -> int:
	match selection:
		Selection.ROULETTE:
			return select_roulette(fitness)
	return select_tournament(fitness)


func select_tournament(fitness: PackedFloat32Array) -> int:
	var best: int = rng.randi_range(0, fitness.size() - 1)
	for k in tournament_size - 1:
		var c: int = rng.randi_range(0, fitness.size() - 1)
		if fitness[c] > fitness[best] or (fitness[c] == fitness[best] and c < best):
			best = c
	return best


## Fitness-proportionate, shifted so the worst has zero weight.
func select_roulette(fitness: PackedFloat32Array) -> int:
	var lo: float = INF
	for f in fitness:
		lo = minf(lo, f)
	var total: float = 0.0
	for f in fitness:
		total += f - lo
	if total <= 0.0:
		return rng.randi_range(0, fitness.size() - 1)
	var spin: float = rng.randf() * total
	for i in fitness.size():
		spin -= fitness[i] - lo
		if spin <= 0.0:
			return i
	return fitness.size() - 1


func crossover(a: PackedFloat32Array, b: PackedFloat32Array) -> PackedFloat32Array:
	assert(a.size() == b.size(), "Crossover parents must share an architecture.")
	if crossover_method == CrossoverMethod.ARITHMETIC:
		return crossover_arithmetic(a, b)
	return crossover_uniform(a, b)


func crossover_uniform(a: PackedFloat32Array, b: PackedFloat32Array) -> PackedFloat32Array:
	assert(a.size() == b.size(), "Crossover parents must share an architecture.")
	var child := a.duplicate()
	for i in child.size():
		if rng.randf() < 0.5:
			child[i] = b[i]
	return child


func crossover_arithmetic(a: PackedFloat32Array, b: PackedFloat32Array) -> PackedFloat32Array:
	assert(a.size() == b.size(), "Crossover parents must share an architecture.")
	var alpha: float = rng.randf()
	var child := PackedFloat32Array()
	child.resize(a.size())
	for i in a.size():
		child[i] = a[i] * alpha + b[i] * (1.0 - alpha)
	return child


## Gaussian mutation in place: each gene mutates with probability mutation_rate.
func mutate(genome: PackedFloat32Array) -> int:
	var changed: int = 0
	for i in genome.size():
		if rng.randf() < mutation_rate:
			genome[i] = clampf(genome[i] + rng.randfn(0.0, mutation_strength), -max_weight, max_weight)
			changed += 1
	return changed


## Full GA state for checkpoints (includes RNG state for exact resume).
func get_state() -> Dictionary:
	return {"rng_seed": rng.seed, "rng_state": str(rng.state), "mutation_strength": mutation_strength,
		"best_ever": _best_ever if is_finite(_best_ever) else -1.0e30, "stagnant": _stagnant}


func set_state(st: Dictionary) -> void:
	rng.seed = int(st.get("rng_seed", 0))
	rng.state = int(str(st.get("rng_state", "0")))
	mutation_strength = float(st.get("mutation_strength", mutation_strength))
	_best_ever = float(st.get("best_ever", -1.0e30))
	_stagnant = int(st.get("stagnant", 0))


func _update_adaptive(best: float) -> void:
	if best > _best_ever + 1.0:
		_best_ever = best
		_stagnant = 0
		if adaptive_mutation:
			mutation_strength = lerpf(mutation_strength, base_mutation_strength, 0.5)
	else:
		_stagnant += 1
		if adaptive_mutation and _stagnant >= stagnation_generations:
			mutation_strength = minf(mutation_strength * 1.3, max_mutation_strength)
	mutation_strength = clampf(mutation_strength, min_mutation_strength, max_mutation_strength)
