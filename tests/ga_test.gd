extends Node
## Run: godot --headless --path . res://tests/ga_test.tscn
var failures: int = 0

func _check(name: String, ok: bool, info: String = "") -> void:
	print(("PASS " if ok else "FAIL ") + name + "  " + info)
	if not ok:
		failures += 1

func _ready() -> void:
	var sizes := PackedInt32Array([11, 12, 8, 4])
	var a := NeuralNetwork.create(sizes, NeuralLayer.Activation.TANH, NeuralLayer.Activation.TANH, 1).get_parameters()
	var b := NeuralNetwork.create(sizes, NeuralLayer.Activation.TANH, NeuralLayer.Activation.TANH, 2).get_parameters()
	var ga := GeneticAlgorithm.new()
	ga.set_seed(9)
	var u: PackedFloat32Array = ga.crossover_uniform(a, b)
	var from_parents: bool = true
	var ca: int = 0
	for i in u.size():
		from_parents = from_parents and (u[i] == a[i] or u[i] == b[i])
		if u[i] == a[i]:
			ca += 1
	_check("uniform crossover genes from parents", from_parents and u.size() == a.size() and ca > 50 and ca < u.size() - 50, "%d/%d from A" % [ca, u.size()])
	var ar: PackedFloat32Array = ga.crossover_arithmetic(a, b)
	var between: bool = true
	for i in ar.size():
		between = between and ar[i] >= minf(a[i], b[i]) - 1e-6 and ar[i] <= maxf(a[i], b[i]) + 1e-6
	_check("arithmetic crossover between parents", between)
	var child := NeuralNetwork.create(sizes, NeuralLayer.Activation.TANH, NeuralLayer.Activation.TANH, -1)
	child.set_parameters(u)
	_check("child loads into parent architecture", child.get_parameters() == u)
	var m: PackedFloat32Array = a.duplicate()
	var changed: int = ga.mutate(m)
	var diff: int = 0
	for i in m.size():
		if m[i] != a[i]:
			diff += 1
	_check("mutation changes ~rate of genes", changed == diff and diff > 5 and diff < 50, "%d/%d changed (rate %.2f)" % [diff, m.size(), ga.mutation_rate])
	# Elitism + determinism.
	var pop: Array[PackedFloat32Array] = []
	var fit := PackedFloat32Array()
	for i in 40:
		pop.append(NeuralNetwork.create(sizes, NeuralLayer.Activation.TANH, NeuralLayer.Activation.TANH, 100 + i).get_parameters())
		fit.append(float((i * 37) % 40))
	var mk := func() -> PackedFloat32Array: return a.duplicate()
	var g1 := GeneticAlgorithm.new(); g1.set_seed(5)
	var g2 := GeneticAlgorithm.new(); g2.set_seed(5)
	var n1: Array[PackedFloat32Array] = g1.evolve(pop, fit, mk)
	var n2: Array[PackedFloat32Array] = g2.evolve(pop, fit, mk)
	var best_i: int = GeneticAlgorithm.rank(fit)[0]
	_check("elite copied unchanged", n1[0] == pop[best_i] and n1.size() == pop.size(), "elites=%d" % g1.last_elite_count)
	_check("same seed => identical generation", n1 == n2)
	g1.selection = GeneticAlgorithm.Selection.ROULETTE
	var counts: Dictionary = {}
	for k in 2000:
		var p: int = g1.select_roulette(fit)
		counts[p] = counts.get(p, 0) + 1
	_check("roulette favours fit", counts.get(best_i, 0) > counts.get(GeneticAlgorithm.rank(fit)[-1], 0))
	# Ranking guarantee.
	_check("finished lap always > unfinished", FitnessEvaluator.FINISH_BASE - FitnessEvaluator.FINISH_MAX_PENALTY > FitnessEvaluator.PROGRESS_SCORE + FitnessEvaluator.SPEED_SCORE)
	print("RESULT: %s (%d failures)" % ["OK" if failures == 0 else "FAILED", failures])
	get_tree().quit(1 if failures else 0)
