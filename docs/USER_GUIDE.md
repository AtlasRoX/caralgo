# User Guide

## Menu
- **Train AI**: opens the dashboard.
- **Track Editor**: build tracks.
- **Drive (sandbox)**: drive one car yourself.

## Dashboard
- Top bar: Start, Pause, Stop, Restart generation, Reset, speed −/+ (0.5x to 100x), camera, view options.
- Tabs:
  - Stats: live counts and records.
  - Analytics: fitness, laps and diversity charts.
  - Config: every setting. Some apply live. Others say "applies on restart".
  - Tracks: sets, strategy, generator, unseen-track tests, adaptation.
  - Models: library, checkpoints, experiments.
- Click a car to inspect it. The inspector shows its sensors, outputs, fitness and status.
- Keys:
  - Space: pause.
  - F: follow the selected car.
  - B: follow the best car.
  - PgUp/PgDn: change speed.
  - Esc: back to the menu.
- Toggles: render off (fastest), sensor rays, car labels.

## Sandbox keys
- W/A/S/D or the arrow keys: drive. Space: handbrake. R: reset the car. C: toggle camera follow.
- F3: debug info. F4: sensor rays. T: switch between AI and keyboard driving. N: new random network.

## Headless training
```
godot --headless --path . res://scenes/training.tscn -- --generations=100 --population=2000 --seed=7 --strategy=progressive --speed=100
```
Other options: `--tracks=id1,id2`, `--validation=id3`, `--model=<id>` (continue from a saved model), `--gdscript-backend`.
