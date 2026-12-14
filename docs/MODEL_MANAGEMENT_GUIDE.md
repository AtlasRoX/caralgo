# Model Management Guide

- **Save best**: stores the network, its config, the generation, its scores and the tracks it trained on. Each save gets a new id, so nothing is overwritten.
- **Library**: search, filter by experiment, sort, favorite, rename, duplicate, delete (with a confirmation).
- **Lineage**: models made by adaptation or by continued training record a `parent_id`. The details view shows the ancestor chain.
- **Compare**: evaluates the selected models on the same tracks and charts their scores.
- **Drive**: opens the sandbox with the model at the wheel.
- **Checkpoints**: saved automatically every N generations, or by hand. A checkpoint holds the whole population and the RNG state, so a restore continues the run exactly.
- **Experiments**: an experiment holds a run's config, history and models. You can export or import it as one archive. An imported experiment gets a new id.
- **Validation on import**: the file must have the right format and version, layer sizes that match the parameter count, exactly 4 outputs, and only finite numbers. Anything else is rejected with an error message.
- **Files**: models are in `user://ai_models/*.json`, format `caralgo.model` v1. All writes are atomic: the file is written to `.tmp`, then renamed.
