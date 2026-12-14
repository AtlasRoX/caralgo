# Known Limitations

- Cars do not collide with each other during training, only with walls. This is a deliberate choice for speed and for fair evaluation.
- With the native backend, the sensors detect walls only. They do not detect other cars.
- The Linux native library is not built yet. On Linux the project falls back to GDScript until you build the `.so` (see INSTALLATION).
- No export templates were installed on the build machine, so no packaged executables have been built or tested.
- Manual keyboard driving in the sandbox was checked with automated tests only, not by hand.
- On very tight corners the walls fold inward. The validator warns about this.
- Generalization is limited. A model trained on one track usually fails on unseen tracks. Train on several tracks to fix this.
- The GDScript backend's speed setting uses `Engine.time_scale`, so above roughly 10x the physics becomes less accurate. The native backend uses fixed ticks and has no such issue.
- Window FPS at thousands of cars has not been measured.
