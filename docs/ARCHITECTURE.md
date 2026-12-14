# Architecture

```
menu.tscn
  ├─ training_dashboard.tscn
  │     Track ─ TrackGenerator ─ TrackGeometry ─ TrackRenderer / walls
  │     GenerationManager (training session)
  │        ├─ SimBackend.create_best()
  │        │     NativeBackend ─ SimCore (C++) + CarSwarmRenderer (MultiMesh)
  │        │     NodeBackend   ─ PopulationManager ─ Car + CarSensors + AIController
  │        ├─ GeneticAlgorithm, FitnessEvaluator.score(), EvaluationMetrics
  │        └─ ModelLibrary, ExperimentStore, TrackLibrary (user:// JSON)
  │     UI panels: controls, statistics, analytics, config, tracks, models, inspector, log
  ├─ track_editor.tscn  (TrackEditor, TrackValidator, ProceduralTrackGenerator)
  └─ main.tscn          (sandbox: keyboard or AI driving one car)
```

## Data flow per tick
1. Sensors cast 9 rays [0, ±20, ±45, ±90, ±140] degrees, up to 600 px. Each distance is normalized to 0..1.
2. The network takes 11 inputs: the 9 rays, forward speed and lateral speed. Its 4 tanh outputs map to steer, throttle, brake and handbrake.
3. Physics (`CarPhysics`, mirrored in C++) applies grip, drag and drift.
4. Collision with walls follows. Walls sit 55 px outside the road edge.
5. The evaluator tracks unwrapped arc-length progress, laps and status: running, crashed, timeout, stalled, reversed, finished or parked.

## Native core
`native/src/sim_core.cpp` holds every car in flat arrays. Walls are segments in a uniform grid. Rays use grid traversal (Amanatides-Woo). Cars are 3 circles, with collision sub-steps. Each `step(dt, ticks)` splits the cars across `std::thread` workers. There is no per-car Node, so a single MultiMesh draws every car.

## Determinism
The genetic algorithm RNG is seeded, and its state is saved in checkpoints. Native runs use a fixed 1/60 s tick, so results do not depend on the frame rate.

## Fitness
`FitnessEvaluator.score()` is the single formula for both backends. A finished lap scores at least 1600, and an unfinished run scores at most 1050, so a lap always ranks above no lap. Speed and lap time refine the score. Multi-track fitness normalizes each track's score, then aggregates them with mean, median, min or mean−0.5·std.
