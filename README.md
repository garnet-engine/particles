# Garnet Particles (`garnet-particles`)

Data-driven module-stack particle system (`.vfx.json`, `garnet-vfx-v1`) for
Garnet with deterministic seeded simulation, single-draw batched 2D and 3D
rendering, connected ribbons, texture-sheet flipbooks, sub-emitters and
optional parallel emitter integration on `Garnet::Jobs`.

## Features

- **Format (`garnet-vfx-v1`, `.vfx.json`)**: `EffectSpec` with multiple named
  `EmitterSpec`s, spawn rates & timed bursts, emitter shapes (`Point`,
  `Sphere`, `Box`, `Cone`, `Circle`), velocity/spread, gravity/drag/vortex/turbulence
  forces, size & color lifetime curves, rotation speed, flipbook texture sheets,
  `Billboard` / `StretchedBillboard` / `Ribbon` modes, `Alpha` / `Additive` /
  `Multiply` blending, soft depth fade, HDR `emissive_scale` and `OnBirth` /
  `OnDeath` sub-emitters.
- **Deterministic simulation**: SplitMix64 `DeterministicRng` per emitter with
  fixed-step `Instance#step(dt, jobs:)` and reproducible `Instance#seek(time)`
  for timeline scrubbing.
- **Batched rendering**: `Instance#to_drawing` (2D) and `Instance#to_draws_3d`
  (3D camera-facing billboards & ribbons with `soft_depth` and `reads_scene_depth`).
- **Content importer**: automatically registers `"vfx"` for `.vfx.json`.
