class_name TrainingConfig
extends RefCounted
## All training settings in one validated, serializable object.

enum Strategy { SINGLE, FIXED_MULTI, RANDOM, PROGRESSIVE }
enum Aggregation { MEAN, MEDIAN, MIN, MEAN_MINUS_STD }

const STRATEGY_NAMES: Array[String] = ["Single track", "Fixed multi-track", "Randomized tracks", "Progressive difficulty"]
const AGGREGATION_NAMES: Array[String] = ["Mean", "Median", "Worst track", "Mean - 0.5 std"]

## Settings that only take effect after a session reset.
const RESTART_KEYS: Array[String] = ["population_size", "hidden_layers", "seed", "sensor_interval",
	"decision_interval", "strategy", "training_tracks", "validation_tracks", "init_model_id"]

var population_size: int = 100
var hidden_layers := PackedInt32Array([12, 8])
var seed: int = 12345
# Genetics (live: applied to the next generation).
var selection: int = GeneticAlgorithm.Selection.TOURNAMENT
var crossover_method: int = GeneticAlgorithm.CrossoverMethod.UNIFORM
var elite_fraction: float = 0.05
var tournament_size: int = 3
var crossover_rate: float = 0.7
var mutation_rate: float = 0.08
var mutation_strength: float = 0.25
var adaptive_mutation: bool = true
var immigrant_fraction: float = 0.03
# Evaluation (live).
var generation_time_limit: float = 60.0
var stuck_time: float = 3.0
var stuck_min_progress: float = 60.0
var crash_impact: float = 150.0
var off_track_limit: float = 1.5
# Performance.
var sensor_interval: int = 1
var decision_interval: int = 1
# Tracks.
var strategy: int = Strategy.SINGLE
var aggregation: int = Aggregation.MEAN_MINUS_STD
var training_tracks: Array = [TrackLibrary.BUILTIN_ID]
var validation_tracks: Array = []
var tracks_per_generation: int = 2
var progressive_threshold: float = 0.2
var validation_interval: int = 5
# Persistence.
var checkpoint_interval: int = 10
var init_model_id: String = ""
var max_generations: int = 0


func to_dict() -> Dictionary:
	var d: Dictionary = {}
	for prop in get_property_list():
		if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var v: Variant = get(prop.name)
			d[prop.name] = Array(v) if v is PackedInt32Array else v
	return d


static func from_dict(d: Dictionary) -> TrainingConfig:
	var c := TrainingConfig.new()
	c.apply_dict(d)
	return c


func apply_dict(d: Dictionary) -> void:
	for k in d:
		if not k in self:
			continue
		var cur: Variant = get(k)
		if cur is PackedInt32Array:
			set(k, PackedInt32Array(d[k]))
		elif cur is Array:
			set(k, Array(d[k]))
		elif cur is int:
			set(k, int(d[k]))
		elif cur is float:
			set(k, float(d[k]))
		else:
			set(k, d[k])


func copy() -> TrainingConfig:
	return from_dict(to_dict())


## Returns a list of human-readable problems (empty = valid).
func validate() -> Array[String]:
	var e: Array[String] = []
	if population_size < 2 or population_size > 20000:
		e.append("Population size must be 2..20000.")
	if hidden_layers.is_empty() or hidden_layers.size() > 6:
		e.append("Hidden layers: 1..6 layers.")
	for h in hidden_layers:
		if h < 1 or h > 256:
			e.append("Hidden layer sizes must be 1..256.")
			break
	if elite_fraction < 0.0 or elite_fraction > 0.5:
		e.append("Elite fraction must be 0..50%.")
	if mutation_rate < 0.0 or mutation_rate > 1.0:
		e.append("Mutation rate must be 0..1.")
	if mutation_strength <= 0.0 or mutation_strength > 5.0:
		e.append("Mutation strength must be in (0, 5].")
	if crossover_rate < 0.0 or crossover_rate > 1.0:
		e.append("Crossover rate must be 0..1.")
	if tournament_size < 2 or tournament_size > population_size:
		e.append("Tournament size must be 2..population.")
	if generation_time_limit < 5.0 or generation_time_limit > 3600.0:
		e.append("Generation time limit must be 5..3600 s.")
	if stuck_time < 0.5 or stuck_time > 60.0:
		e.append("Stuck time must be 0.5..60 s.")
	if stuck_min_progress < 1.0:
		e.append("Stuck progress threshold must be >= 1 px.")
	if training_tracks.is_empty():
		e.append("Select at least one training track.")
	for t in validation_tracks:
		if t in training_tracks:
			e.append("Track %s is in both training and validation sets." % t)
	if strategy == Strategy.SINGLE and training_tracks.size() > 1:
		e.append("Single-track strategy uses only the first training track.")
	return e


## Keys whose values differ from `other`.
func diff(other: TrainingConfig) -> Array[String]:
	var a: Dictionary = to_dict()
	var b: Dictionary = other.to_dict()
	var out: Array[String] = []
	for k in a:
		if str(a[k]) != str(b.get(k)):
			out.append(k)
	return out
