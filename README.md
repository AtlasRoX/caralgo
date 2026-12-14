# Caralgo: AI Racing with Evolution

A Godot 4 2D racing simulator. Cars learn to drive with a neural network trained by a genetic algorithm. There is no hand-written driving logic. Each car sees 9 distance rays and its own speed. The network outputs steering, throttle, brake and handbrake.

## Features
- Spline tracks with walls, curbs and a start line, plus a track editor and a procedural generator.
- Kinematic car physics: grip, drift, handbrake, wall collisions.
- A neural network written from scratch, and a genetic algorithm with elitism, tournament or roulette selection, crossover, adaptive mutation and immigrants.
- A native C++ simulation core (GDExtension). It runs thousands of cars, multithreaded. A pure GDScript fallback is included.
- A training dashboard: live charts, car inspector, event log, speed from 0.5x to 100x, camera modes.
- Multi-track training: fixed set, random, or progressive curriculum. Training, validation and test sets are kept separate.
- A model library with lineage, checkpoints, experiments, import and export.

## Quick start
```
godot --path .                     # opens the menu
godot --headless --path . res://scenes/training.tscn -- --generations=50 --population=1000
godot --headless --path . res://tests/stress_test.tscn -- --cars=100,1000,5000
```

## Docs
- [Installation](docs/INSTALLATION.md)
- [Architecture](docs/ARCHITECTURE.md)
- [User guide](docs/USER_GUIDE.md)
- [AI training guide](docs/AI_TRAINING_GUIDE.md)
- [Track editor guide](docs/TRACK_EDITOR_GUIDE.md)
- [Model management guide](docs/MODEL_MANAGEMENT_GUIDE.md)
- [Performance report](docs/PERFORMANCE_REPORT.md)
- [Known limitations](docs/KNOWN_LIMITATIONS.md)
