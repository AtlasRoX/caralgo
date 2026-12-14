# Performance Report

All numbers are real measurements. Test machine: AMD Ryzen 5 PRO 7540U, 12 threads, Windows 11, Godot 4.7.2, headless.
Reproduce them with `godot --headless --path . res://tests/stress_test.tscn -- --cars=10,100,1000,2500`.

## Native C++ backend: one full generation at maximum speed
| cars | ms per tick (all cars) | x real time | wall time per generation |
|---:|---:|---:|---:|
| 10 | 0.043 | 388 | 0.04 s |
| 100 | 0.033 | 508 | 0.07 s |
| 1000 | 0.120 | 139 | 0.24 s |
| 2500 | 0.300 | 56 | 0.60 s |

An earlier benchmark with 5000 cars measured 2.15 ms per tick (8x real time). Memory stayed between 31 and 34 MB of static memory across these runs.

Cost per car per tick, single thread:

| component | cost |
|---|---:|
| physics, collision and track | 0.5–0.9 µs |
| 9 sensor rays | 0.8–1.0 µs |
| neural network forward pass | 0.2–0.5 µs |

## GDScript backend, for comparison
| component | cost |
|---|---:|
| one ray | 5.9 µs |
| one network forward pass | 33 µs |

100 cars ran 12 generations in 91 s.

## Training result
200 cars for 15 generations took 6 s with the native backend. Best lap time fell from 40.1 s to 17.9 s.

## Rendering
The native backend draws every car with one MultiMesh. Turning render off in the dashboard removes drawing cost altogether. I have not measured FPS with the window open at very high car counts. Run the dashboard with an FPS counter to check it.
