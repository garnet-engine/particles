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

## Shared materials

Each emitter can name a 3D material instance with `material` and a 2D
instance with `sprite_material`. Both fields are optional. For example,
one effect can use different graphs for the world and the inventory view.

```json
{
  "schema": "garnet-vfx-v1",
  "emitters": [
    {"name":"mist", "material":"mat.mist", "sprite_material":"mat.icon", "texture":"atlas"}
  ]
}
```

Pass the scene's material library when drawing. A hash keyed by material
ID works too. Omitting the library or looking up a missing ID keeps the
emitter's original rendering settings.

```crystal
draws = instance.to_draws_3d(textures: textures, materials: world.resource(Garnet::Scene::MaterialLibrary3D))
drawing = instance.to_drawing(textures: textures, materials: world.resource(Garnet::Scene::MaterialLibrary2D))
```

The 2D pass uses the emitter atlas with the shared tint and blend mode.
In 3D the material controls blending, depth and textures. An emitter
texture fills an empty base texture slot. Use **Vertex Color** for the
lifetime color and alpha curves. Rebuild **Particle Info** graphs to read
age and seed from UV1, leaving UV0 for atlas sampling. **Local UV** uses
the full quad even during a flipbook animation. On ribbons it follows
the strip. **Intensity** reads `emissive_scale`. **Style** is 4 for
billboards, 5 for stretched billboards and 6 for ribbons. Each emitter
still batches its particles into one draw.
