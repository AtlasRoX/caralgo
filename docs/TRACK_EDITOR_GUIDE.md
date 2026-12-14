# Track Editor Guide

## Editing
- Left-click on empty space adds a point. Clicking near a segment inserts a point there.
- Drag a point to move it. Right-click a point to delete it. Middle-drag pans the view, and the scroll wheel zooms.
- Ctrl+Z / Ctrl+Y undo and redo. Ctrl+S saves.
- Sliders set the road width, smoothing passes and start position. "Reverse" flips the driving direction.

## Validation
The editor validates the track live. Errors stop a save. Warnings do not. Problem spots are circled in red.

Errors:
- fewer than 4 points;
- width outside 72–400;
- length under 1500;
- duplicate points;
- self-overlap (non-neighbouring parts must stay more than the road width plus both wall offsets apart);
- a corner tighter than half the road width;
- no room after the start line.

Warning: a corner tight enough that the walls fold.

## Generator
The settings are seed, length, turns, sharpness, complexity, irregularity, minimum corner radius and stretch. The same seed always gives the same track. The generator retries up to 60 times until the track passes validation.

## Library
- Save, Save as, Duplicate, Rename, Delete, Export, Import. An import always gets a new id, so existing tracks are never overwritten.
- "Use for training" selects the track for the dashboard.
- Files use the format `caralgo.track` v1 (JSON).
