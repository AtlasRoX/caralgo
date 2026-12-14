<div align="center">

# 🏁 Caralgo

**Watch neural networks teach themselves to race.**

A Godot 4 racing simulator in which hundreds or thousands of cars learn to drive through evolution. No one programs the driving: the cars start random, crash, and within a few generations they set lap times.

![Training dashboard](docs/images/dashboard.png)

</div>

## What you get

| | |
|---|---|
| 🧠 **Self-learning drivers** | Each car has its own neural network. A genetic algorithm breeds the best ones. You get real driving behaviour (braking for corners, racing lines) with no hard-coded rules. |
| ⚡ **Massive scale** | A multithreaded C++ core simulates **1000 cars at 139× real time**. A full generation takes a quarter of a second. |
| 📊 **Live training dashboard** | Fitness, lap-time and completion charts. Click any car to see its sensors and decisions. Run at 0.5× to 100× speed. |
| 🛣️ **Track editor and generator** | Draw tracks with splines or generate them from a seed. Every track is validated live before you can save it. |
| 🌍 **Generalisation** | Train on several tracks with separate training, validation and test sets. A curriculum mode adds harder tracks over time. Test on unseen tracks and adapt a model to a new one. |
| 💾 **Model library** | Save, compare, import and export models. Lineage tracking. Checkpoints that resume a run exactly. |
| 🖥️ **Headless mode** | Train overnight from the command line, with no window. |

### Real result from the screenshots above
300 cars on the default circuit. The first generation was random networks. By **generation 8** the best car finished a lap in **16.28 s**, and 21 cars finished a lap that generation. It took 8 seconds of real time.

![Cars racing](docs/images/cars.png)

## How it works

### Every tick, for every car
![Simulation tick](docs/images/diagram_loop.png)

### Every generation
![Evolution loop](docs/images/diagram_evolve.png)

### Architecture
![Architecture](docs/images/diagram_arch.png)

## Screenshots

| Analytics | Track editor |
|---|---|
| ![Analytics](docs/images/analytics.png) | ![Editor](docs/images/editor.png) |

## Quick start

1. Install **[Godot 4.7](https://godotengine.org/download)** (standard build).
2. Clone the repo and open it:
   ```bash
   git clone https://github.com/AtlasRoX/caralgo.git
   cd caralgo
   godot --path .
   ```
3. Click **Training dashboard**, then **Start**. Press `+` to speed things up.

### Headless training
```bash
godot --headless --path . res://scenes/training.tscn -- --generations=100 --population=2000 --strategy=progressive
```

### Benchmark your machine
```bash
godot --headless --path . res://tests/stress_test.tscn -- --cars=100,1000,5000
```

Prebuilt native cores are included for **Windows x64** and **Linux x64**. On other platforms the project falls back to GDScript, which is slower, or you can [build the core](docs/INSTALLATION.md) yourself.

Ready-made **Windows and Linux builds** are on the [Releases page](https://github.com/AtlasRoX/caralgo/releases).

## Performance
Measured on a Ryzen 5 PRO 7540U (12 threads), headless:

| Cars | ms per tick | × real time | Wall time per generation |
|---:|---:|---:|---:|
| 100 | 0.033 | 508× | 0.07 s |
| 1000 | 0.120 | 139× | 0.24 s |
| 2500 | 0.300 | 56× | 0.60 s |

The native C++ core is about 6× faster per ray than GDScript and about 70× faster per network forward pass. See the [performance report](docs/PERFORMANCE_REPORT.md).

## Documentation
- [Installation and building](docs/INSTALLATION.md)
- [Architecture](docs/ARCHITECTURE.md)
- [User guide and controls](docs/USER_GUIDE.md)
- [AI training guide](docs/AI_TRAINING_GUIDE.md)
- [Track editor guide](docs/TRACK_EDITOR_GUIDE.md)
- [Model management](docs/MODEL_MANAGEMENT_GUIDE.md)
- [Performance report](docs/PERFORMANCE_REPORT.md)
- [Known limitations](docs/KNOWN_LIMITATIONS.md)

## Project layout
```
scripts/
  ai/       neural network, genetic algorithm, fitness, sessions, backends, libraries
  car/      physics, sensors, controllers, visuals
  track/    spline geometry, renderer, validator, procedural generator
  ui/       dashboard and panels (built in code)
  editor/   track editor
native/src/ C++ simulation core (GDExtension)
tests/      headless test suites and stress test
docs/       guides and images
```

## Tests
```bash
godot --headless --path . res://tests/<name>.tscn
```
Available suites: `car_drive_test`, `sensor_test`, `nn_test`, `ga_test`, `track_test`, `native_test`, `dashboard_smoke`.
