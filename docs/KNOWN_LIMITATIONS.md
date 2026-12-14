# Known Limitations

- Cars do not collide with each other during training, only with walls. This is a deliberate choice for speed and for fair evaluation.
- With the native backend, the sensors detect walls only. They do not detect other cars.
- The Linux build was tested only headless under WSL (Ubuntu 24.04), not on a Linux desktop with a window.
- The release builds are not code-signed.
- Manual keyboard driving in the sandbox was checked with automated tests only, not by hand.
- On very tight corners the walls fold inward. The validator warns about this.
- Generalization is limited. A model trained on one track usually fails on unseen tracks. Train on several tracks to fix this.
- The GDScript backend's speed setting uses `Engine.time_scale`, so above roughly 10x the physics becomes less accurate. The native backend uses fixed ticks and has no such issue.
- Window FPS at thousands of cars has not been measured.
