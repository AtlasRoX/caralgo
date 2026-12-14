# AI Training Guide

## Starting values
| Setting | Value |
|---|---|
| Population | 200–1000 with the native backend, about 100 with GDScript |
| Hidden layers | 12, 8 |
| Elitism | 5% |
| Tournament size | 3 |
| Mutation rate | 0.1 |
| Mutation strength | 0.25 (adaptive) |
| Time limit | Automatic from track length (at least 20 s) |

## What to expect
These numbers were measured on the default track with the native backend and 200 cars. The first lap came at generation 3. By generation 15 the best lap time fell from 40.1 s to 17.9 s. Results vary by seed.

## Multi-track training
- **Single**: trains on one track. Fast, but the result overfits that track.
- **Fixed multi**: scores every car on every track in the training set, then aggregates.
- **Random**: picks a subset of tracks each generation.
- **Progressive**: starts with easy tracks and unlocks harder ones once the completion rate passes a threshold.

The validation set is evaluated after each generation, but it never affects selection. The test set is used only by "Test on unseen". A model trained on one track will likely fail on new tracks. In my test it had 0% completion and 11% progress. Train on 4 or more diverse tracks if you want it to generalize.

## Transfer
Load a model and pick a target track, then press "Adapt". The result is a new model whose `parent_id` points at the original. Use "Compare" to see the before and after scores.

## Troubleshooting
- **All cars stall**: increase the population or the mutation strength.
- **No improvement for many generations**: raise the immigrants percentage.
- **Every car crashes at the same corner**: that is normal early in training. If it lasts more than about 30 generations, check the track validator's warnings for that corner.
