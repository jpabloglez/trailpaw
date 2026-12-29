# Trailpaw — Technical Architecture

Status: living document. Update it whenever a system's contract changes.

## 1. Goals and constraints

| Goal | Target |
|---|---|
| Hardware floor | Intel Core i5, 16 GB RAM, GTX 1050 (2–4 GB VRAM) |
| Performance | 60 FPS @1080p on "Medium"; 30 FPS minimum on "Low" with integrated GPUs as stretch |
| Frame budget | 16.6 ms total; main-thread world streaming ≤ 2 ms/frame; AI ≤ 1.5 ms/frame |
| Memory | ≤ 3 GB RAM, ≤ 1.5 GB VRAM on Medium |
| World | Effectively endless, seeded, deterministic; biomes change with travelled distance |
| Input | Keyboard + mouse and gamepad, fully remappable |
| Art direction | Stylized / low-poly with soft lighting and fog — cheap to render, readable, cozy |

The art direction is a technical decision: flat-shaded or lightly textured assets, vertex
colours and distance fog are what keep an open world viable on a GTX 1050.

## 2. High-level architecture

```
Main (scene)
├── World (Node3D)
│   ├── WorldStreamer ──► ChunkGenerator (WorkerThreadPool)
│   │                    └── BiomeResolver ◄── data/biomes/*.tres
│   ├── ChunkRoot (loaded TerrainChunk instances)
│   ├── Environment (WorldEnvironment, Sun, DayNightCycle, Weather)
│   ├── FaunaDirector ──► FaunaAgent instances
│   └── Player (Animal)
│       ├── MovementComponent  ├── CameraRig
│       ├── NeedsComponent     ├── Interactor
│       └── AnimationController
└── UI (CanvasLayer): HUD, InteractionPrompt, PauseMenu, Settings

Autoloads: EventBus · GameState · Settings · SaveSystem · FloatingOrigin
```

As built (Phase 10): `main.tscn` is a `GameFlow` that shows the `MainMenu` over an
attract-mode `World` (`scenes/main/world.tscn`, root `WorldController`), then the playable
`World` with the `PauseMenu` on top. The world's UI layers (HUD, prompt, vignette, toasts, F3)
are CanvasLayers inside `world.tscn`.

### Autoloads (singletons)

| Autoload | Responsibility |
|---|---|
| `EventBus` | Global signals only (`need_critical`, `biome_entered`, `interaction_performed`, ...). No state. |
| `GameState` | World seed, floating-origin chunk, current biome, water level, game clock (`game_minutes`, `clock_scale`, `time_of_day()`; pace in `data/world/clock.tres`: 1 real s = 1 game min, starts 08:00, ×10 while resting). |
| `Settings` | Graphics presets, input remaps, audio volumes; persisted in `user://settings.cfg` via `ConfigFile`. |
| `SaveSystem` | Serialises/deserialises a `SaveData` resource to `user://saves/`. Versioned schema. |
| `FloatingOrigin` | Re-centres the world when the player exceeds a threshold distance from the origin. |
| `InputDevice` | Whether the player is on keyboard/mouse or a gamepad (last deliberate input); `action_text()` names an action's inputs for that device, so prompts and hints follow it. |

Autoload scripts live in `scripts/autoload/` and are the one exception to the "every script
declares `class_name`" rule: a `class_name` equal to the autoload name would hide the
singleton. Access them by their autoload name (`EventBus.some_signal`).

## 3. World generation and streaming

### 3.1 Coordinates and chunks
- World is a grid of square chunks (`CHUNK_SIZE = 64 m`, resolution 65×65 vertices, tunable).
- `Vector2i` chunk coordinates; the streamer keeps a ring of radius `R_LOAD` (e.g. 4)
  loaded around the player and unloads beyond `R_UNLOAD` (hysteresis avoids thrashing).
- Load order: nearest first, prioritised by camera direction.
- Implementation: `WorldStreamer` (node) + `StreamingPlan` (pure decisions) +
  `data/world/streaming_settings.tres` (load 4 / unload 5 chunks, 2 ms build budget, up to
  4 worker tasks). Each `ChunkJob` owns a settings copy; the main thread reads its result
  only after `WorkerThreadPool.wait_for_task_completion`. Stale results are discarded, chunk
  nodes are pooled, and `_exit_tree` waits for every pending task.
- **Phase 11 tuning** (see `docs/notes/terrain-streaming-perf.md`):
  - Tasks in flight are capped by `WorldStreamer.task_limit()` at **CPU cores − 2**, keeping
    one core for the main thread and one for rendering. With 4 tasks on 4 cores, the OS
    preempted the main thread for whole 4–6 ms time slices.
  - New chunk nodes **reserve** 192 food shapes and 64 obstacle shapes (≈ 0.5 ms), so a cold
    node's first full-detail apply creates no physics objects.
  - Obstacles are moved with the chunk body **out of the physics space**
    (`PhysicsServer3D.body_set_space`), as food already did with its area: worst case
    5.5 → 0.6 ms.

### 3.2 Terrain choice (ADR-001)
**Decision:** custom procedural chunked terrain (`ArrayMesh` built from a height function)
rather than a sculpted-terrain plugin.
**Why:** the world is endless and generated from a seed; a heightmap-region plugin such as
Terrain3D is excellent for hand-authored worlds but adds friction for infinite, on-the-fly
generation. Revisit if the design moves to a finite, hand-crafted map.

### 3.3 Generation pipeline (per chunk)
1. **Worker thread** (`WorkerThreadPool.add_task`):
   - Sample heights with layered `FastNoiseLite` (continental + detail + ridged for mountains)
     via `HeightSampler` (tunables in `data/world/terrain_settings.tres`). Each task builds its
     own sampler from a settings copy; layer seeds use an explicit integer mix of the world
     seed, and a golden-value test pins the output so upgrades cannot silently change worlds.
   - Resolve biome weights per vertex (see 3.4) → vertex colours / splat weights.
   - Build `PackedVector3Array` vertices, normals, UVs, indices (`ChunkGenerator` → `ChunkData`).
     **Seam-free:** samples use the integer global grid index
     (`coord * (resolution - 1) + i`) times the step, so neighbours evaluate identical
     coordinates on shared borders; normals use central differences over a one-sample apron.
   - Build `HeightMapShape3D` data for collision.
   - Scatter vegetation/props with a seeded RNG (Poisson-disk or jittered grid) → transform lists.
2. **Main thread** (budgeted, a few chunks per frame):
   - Create `ArrayMesh`, `MeshInstance3D`, `StaticBody3D` + collision.
   - Create one `MultiMeshInstance3D` per vegetation type per chunk.
   - Register interactables (water, food sources) with their `Area3D`s.
3. LOD: distant chunks use a lower vertex resolution (LOD0 65² at 1 m with collision within
   `lod0_radius` = 1.5 chunks — the 3×3 block incl. diagonals; LOD1 17² at 4 m beyond, with
   1 chunk of hysteresis). Every chunk has a vertical **skirt** (`skirt_depth`) that hides
   LOD T-junction cracks; chunks changing LOD are rebuilt in place (never missing a frame).
   Vegetation fades out via
   `visibility_range_end` and shader dithering.

Scene-tree mutations happen only on the main thread; worker threads produce plain data.

### 3.4 Distance-driven biomes
- Data: `BiomeDefinition` (`data/biomes/{meadow,forest,river_valley,wetland,hills,
  lakes,mountains,desert,savanna}.tres`: id, display name, band width, height offset/scales,
  two-colour ground palette) ordered by `BiomeTable` (`data/biomes/biome_table.tres`).
  - Bands **repeat in a cycle**: seven 800 m bands, the 1.2 km mountains and the 1 km desert
    make 7.8 km (ADR-006, ADR-008, ADR-009, ADR-010).
  - 150 m blend and ±110 m boundary noise, measured from the spawn point.
- **Wetland (Phase 14, ADR-006):** after the river valley. Its height offset of −5.8 m with
  little relief puts it just under the water level: ≈ 43 % water, 93 % of it shallower than
  1.2 m (pools, channels and islets to wade). Muddy ground, cool.
- **Lakes (Phase 19, ADR-010):** after the hills, 800 m wide; offset −12 m, continental ×1.8.
  - **The island layer** (in the sand layers): where the sand noise passes 0.05, a
    `smoothstep` over 0.6 noise units raises the ground up to 16 m. The result is rounded
    islands with gentle shores, scaled by `island_scale` (lakes 1.1, elsewhere 0).
  - **Shape (3 seeds):** ≈ 58 % water, ≈ 88 % of it deeper than 2 m, islands, 0.9 % of the
    land steeper than 45°. Crossable by swimming (`grid_walk.gd` with a water level).
  - **Vegetation:** pines and `tree_thin` on the shores and islands, flat pebbles on the
    beaches, grass, bushes and reeds. Deer and stags. Fresh (warmth −0.3).
  - **Clear water:** see Water below (`water_clarity` 0.85).
  - Tests that need a place in a band find it from the layout (`tests/world/places.gd`).
  - **Island treasures (Phase 19):** `IslandPlan` (pure, cached per seed and cell under a
    mutex, like `HamletPlan`; `data/world/islands.tres`).
    - **Placement:** the world is cut into 300 m cells, and 70 % of them try 10 random spots
      in the lakes. A spot above the water climbs to the top of its land. That top is an
      island when all 32 rays reach water within 150 m, none closer than 14 m; 16 rays let
      peninsula necks slip through.
    - The top must lie in its cell, so an island gets one treasure at most.
    - **Results:** ≈ 23–28 treasures on the lake ring of each seed (≈ 40 m islands), in all
      three kinds. A cell costs ≤ 8 ms once, usually on a chunk worker (the scatterer clears
      tall plants within 10 m of a treasure).
    - **`IslandDirector`** builds each treasure within 260 m (frees beyond 340 m), working out
      at most one new cell per 1 Hz lookup:
      - **an ancient tree:** the oak's foliage mesh from `WorldStreamer.vegetation_mesh()`
        at ×13 (about 2.5× a big oak), a trunk collider, shade over 7 m, and motes of light
        from 19:00 to 6:00 (not on Low)
      - **rare flowers:** 90 procedural `rare_flower`s in violet, gold and turquoise, in a
        6 m ring (`flower_layout()`, deterministic per treasure)
      - **an otter den:** 7 logs leaning into a heap with a gap for the way in
    - **Hooks:**
      - `WorldStreamer.is_shaded()` also asks `SHADE_GROUP` casters (the tree)
      - `Rester.place()` counts `COSY_GROUP` spots (the flowers) as a den
    - **Discovery:**
      - Within 12 m, `EventBus.island_reached` fires. The `EncounterTracker` records it in
        the journal (v3: `find_island`, `island_count`, `island_positions`; older saves load
        with none).
      - The first time, `island_discovered` fires. A golden "Island treasure!" card shows,
        the map draws a star, and the atlas counts "Island treasures found: N".
- **Mountains (Phase 17, ADR-008):** after the lakes, 1.2 km wide; offset 85 m, continental
  ×5, ridged ×3.5.
  - **Relief profile:** `edge_relief` (0.15) scales the band's offset and its continental and
    ridged scales by `lerp(edge_relief, 1, sin(π·t))` across the band. The range rises from
    the foothills to a central crest and comes down gently to the next meadow.
  - **Shape (seed 12345):** median ≈ 61 m, peaks up to ≈ 195 m, ≈ 21 % above the snow line
    and ≈ 4 % steeper than 45°.
  - **Passes:** a slope-limited grid walk always crosses the band (`test_mountains`).
  - Pines below ≈ 75 m, rocks everywhere, alpacas, deer and stags. Cool (warmth −0.5).
- **Desert and savanna (Phase 18, ADR-009):** after the mountains.
  - **The sand layers** (`TerrainSettings` "Sand" group; a fourth noise, ≈ 170 m) run only
    where a biome's `dune_scale` or `mesa_scale` is above 0.
    - **Dunes:** crests 60 m apart across a 30° wind, `(1 − |sin|)^1.25`, bent by the sand
      noise; their 7 m height varies with it.
    - **Mesas:** a 20 m flat-topped step where the sand noise passes 0.4. Dunes stop at
      their edge.
  - **Desert** (1 km): golden sand, cacti (which collide), dry bushes, rocks. Warmth 1.5,
    and the warmth range opens to ±2. No big fauna yet.
  - **Savanna** (800 m): gentle and golden, acacia-like `tree_plateau`, procedural
    `dry_grass` tufts, horses and deer. Warmth 0.8.
  - **Crossable:** `tests/world/grid_walk.gd` checks the mountains, desert and savanna.
  - **Oases (Phase 18):** `HeightSampler.oasis_of()` / `is_oasis()` give each 600 m cell
    (85 %, hashed per seed; never on a mesa) a 90 m bowl.
    - The bowl has a wobbly rim and a flat bottom 1.5 m under the water. It is scaled by
      `BiomeDefinition.oasis_scale`, which is 1 only in the desert.
    - Mesas fade out inside the bowl.
    - The existing water plane, shore, drinking, scent and map work unchanged.
    - Palms, grass and reeds ring the pool: entries just above the water (palms 0.5–3 m,
      ADR-010), a height that happens only at oases there.
- `BiomeDefinition` (Resource): name, height params, ground palette, vegetation table,
  fauna table, ambient audio, temperature (`warmth`, Phase 6), water frequency.
- `BiomeResolver` (pure, seeded, one per worker task): noisy distance
  `d' = |pos − spawn| + noise(pos) · amplitude`; the band containing `d'` cross-fades with
  its neighbour over `blend_width` (smoothstep), so weights sum to exactly 1, at most two
  biomes mix and transitions are continuous. `amplitude × frequency ≤ 0.15` (validated;
  measured noise gradient ≤ 4.6× frequency) keeps `d'` increasing along every outward ray,
  so bands always appear in order. `blend_into()` fills a reused `BiomeBlend` (no
  allocation) for generation; `weights_at()` / `dominant_at()` for gameplay and tests.
- Original sketch — `BiomeResolver.weights_at(world_pos) -> Dictionary[StringName, float]`:
  `progress = distance_from_spawn / BIOME_SPAN` selects the dominant biome band
  (meadow → forest → river valley → hills → alpine…), then a low-frequency noise
  perturbs the boundary so transitions look organic. Weights are blended across a
  transition width to avoid hard seams.
- Terrain: height modifiers (offset, per-layer scales) and the two ground colours are blended
  per vertex from the biome weights (`HeightSampler.sample`, ADR-005). Colour A goes in
  `COLOR.rgb`, colour B in `(UV2.xy, COLOR.a)` — standard attributes, because the
  Compatibility renderer misreads custom (`CUSTOM0`) attributes. Chunks wholly inside one band use a bit-identical
  constant-blend fast path, except in a band with a relief profile (the mountains), whose
  heights vary across it; vegetation still takes the fast path there
  (`uniform_blend(..., heights = false)`). Each `ChunkJob` builds its sampler on the main thread so worker
  threads never read the shared biome resources.
- Shading: `shaders/terrain.gdshader` (`data/world/terrain_material.tres`, all tunables set
  in the material) mixes palette A↔B with a seamless world-space noise pattern, adds fine
  brightness detail and tints slopes between 28° and 40° with rock (at/under the 45° walk
  limit, so unwalkable ground reads as rock). Patterns use absolute coordinates through the
  `world_origin_offset` global shader uniform, which `FloatingOrigin` updates on every
  rebase (verified pixel-identical across a rebase).
  - **Snow (Phase 17):** above `TerrainSettings.snow_line` (90 m; the `snow_line` /
    `snow_blend` globals set by `WorldStreamer`), the ground turns white. The edge is patchy
    (macro pattern ± `snow_blend`), and snow thins between 32° and 48° so cliffs stay rock.
  - The map renderer paints the same snow (`MapRenderer.snow_line`).
  - Only the mountains reach the line, and their plants stop below it. Distance fog comes from the
  Environment; the debug sandbox uses depth fog closing (90→200 m) before the streaming
  edge (~210 m) with `fog_sky_affect = 1` so the edge never shows.
- Water v1: `TerrainSettings.sea_level` (−6 m). A chunk whose ground dips below it shows a
  translucent plane (`shaders/water.gdshader`, ripples in absolute coordinates, no depth
  texture so Forward+ and Compatibility match) — one shared 1×1 `PlaneMesh` scaled to the
  chunk. The valley has mid-scale relief (detail ×2.5) so water forms several smaller lakes
  with coves and islands (≈ 21 % coverage, seed 12345) rather than one sheet. The terrain
  shader reads the `water_level` global (set by `WorldStreamer`) to paint a sand/mud shore
  band and darken the bed with depth; semi-transparent water then shows light shallows and
  dark deeps without a depth texture.
  Swimming since Phase 5 (see §4.2); drinking in Phase 7.
  - **Clear water (Phase 19, ADR-010):** `BiomeDefinition.water_clarity` / `water_tint`
    (blended) are taken at each chunk's centre into `ChunkData`. `TerrainChunk` sets them as
    the water plane's **instance uniforms** `clarity` / `clear_tint`, so the material stays
    shared. Clarity mixes the colours towards the tint and lowers the opacity looking down.
    Only the lakes have it (0.85, turquoise); elsewhere 0 is the usual water.
  **Known issue (M2 playtest):** water only forms under the global sea level, so the spawn
  meadow has none (0 of 52 sampled chunks; forest 8/54, valley 21/48, hills 1/46) and the
  nearest lake is ≈ 770 m from the spawn. Deferred until the map/navigation aid (ROADMAP
  backlog), then revisited.
- Events: `BiomeTracker` samples the focus node's absolute position at 4 Hz and announces a
  new biome only once its weight reaches 0.6 (hysteresis; the first sample announces the
  start biome): it sets `GameState.current_biome` and emits
  `EventBus.biome_entered(biome_id, display_name)`. `BiomeToast` (HUD) shows the name with
  fade in / hold / fade out from `data/ui/biome_toast.tres`.
- Distance is computed in **absolute world coordinates** (tracked by `FloatingOrigin`),
  never from the rebased local position.

- **Aquatic plants (Phase 14):**
  - `VegetationEntry.min_height` / `max_height` (relative to the water) may be **negative**:
    the plant grows over ground that far under the water. Only reeds, cattails and water
    lilies do; a data test enforces it.
  - `VegetationType.float_on_water` places the instance **at the water surface**, upright
    (its entries must keep `max_height < 0`).
  - Meshes are built in code (`ProceduralMeshes`):
    - reeds: a tuft of 9 slender blades, swaying
    - cattails: blades plus brown heads
    - water lily: a notched 0.5 m pad, sometimes with a pink-white flower
  - Their colours are vertex colours: the foliage shader's `vertex_colors`, on for
    `ProceduralMeshes.COLOURED`.
  - Wetland: reeds 11, cattails 4, lilies 5.5 + 1 flowering per 100 m², over
    −0.35…0.5 m / −1.6…−0.3 m. The valley has a few.
  - All four are `near_only` (full-detail chunks only; they are visible to 60–70 m anyway).
    With reeds on every chunk, wetland generation went to 22 ms p50 per chunk and the
    probe's build frames up 19 %. Now low-detail wetland chunks generate in ≈ 1 ms and
    full-detail ones in ≈ 16 ms, like other biomes.

### 3.5 Floating origin
32-bit floats lose precision several kilometres from the origin (jittery animation and
physics). When the tracked target is further than `rebase_distance` (2 km, in
`streaming_settings.tres`) from the local origin, `FloatingOrigin` shifts the world back by a
**whole number of chunks**:
- every node in the `origin_shiftable` group (player, camera rig, debug camera) gets
  `global_position -= offset` and `reset_physics_interpolation()` (no interpolated streak);
- `GameState.origin_chunk: Vector2i` advances by the same chunks — an exact integer, so
  `GameState.absolute_position(local)` = local + `origin_chunk * chunk_size` never drifts;
- `EventBus.origin_shifted(offset)` fires: `WorldStreamer` re-derives every chunk position from
  its integer coordinate and `CameraRig` corrects its cached follow goal.
Y is never shifted. This avoids needing a custom double-precision engine build (ADR-004).

### 3.6 Vegetation and props (Phase 4)
- Data: one `VegetationType` per model (`data/vegetation/*.tres`: scene, scale range, ground
  alignment, visibility range, `near_only`, wind sway, collision cylinder in model units) and a
  `VegetationEntry` table per biome (`BiomeDefinition.vegetation`: density per 100 m², max
  slope, height band relative to the water — never below it — and clumping).
- Models: a curated Kenney Nature Kit selection (CC0) in `assets/environment/nature/`, each a
  single mesh standing on its origin (MultiMesh-friendly, test-enforced).
- Scattering (`VegetationScatterer`, inside each `ChunkJob` on the worker): per type a
  jittered grid sized for its densest biome; a candidate is kept with probability
  Σ(biome weight × biome density passing that biome's slope/height rules) / max density,
  shaped by a clumping noise, so boundaries mix vegetation smoothly. Height and slope come
  from the exact mesh triangle under the point (instances sit on the rendered surface at any
  LOD). Seeded per (world seed, chunk, type) and LOD-independent, so trees keep their place
  when a chunk changes LOD; `near_only` types only in LOD 0. Output per type is a
  `PackedFloat32Array` in `MultiMesh.buffer` layout. The scatterer is an immutable snapshot
  built once by `WorldStreamer` and shared read-only by all jobs. Cost ≈ +6–8 ms per LOD 0
  chunk on the worker (+17 ms at band boundaries).
- Rendering: `VegetationLibrary` extracts each type's mesh once (original materials) and
  `TerrainChunk` keeps one reused `MultiMeshInstance3D` per type, filled by copying the
  worker's buffer (`multimesh.buffer = …`). Near-only plants cast no shadows. Tree and rock
  draw distances stop at the fog end (≤ 200 m): nothing is drawn that fog hides. Note:
  the engine's `visibility_range` measures to the middle of the chunk and applies to its whole
  MultiMesh, not per instance. So near-only plants shrink one by one instead: the foliage shaders
  take each plant to nothing over the last 30 % of its own range (`draw_distance`, at most
  `VegetationLibrary.NEAR_RANGE` = 56 m, inside the 64 m that LOD 0 always covers), and their
  node's range reaches a chunk corner further.
- Groups (Phase 24): `VegetationEntry.bare_ground` leaves a share of the ground empty, by the
  same clumping noise for every plant, so they share their places. `BiomeDefinition.patches`
  (`VegetationPatch`; the meadow) adds plants that grow in shapes: grass clumps, flower drifts,
  rings, ribbons, spirals and wide fields. A world grid holds one patch or none per cell, seeded
  by world seed and cell, so patches cross chunk borders without a seam. They are appended after
  the scattered plants of their type and follow the slope, height and clearing rules.
- Collision: trees and large rocks get an upright `CylinderShape3D` per instance (model-unit
  size × instance scale) in the chunk's `StaticBody3D` (`world` layer), LOD 0 chunks only.
  Shape nodes and shapes are pooled per chunk node and reused across applies.
- Look: every vegetation surface uses `shaders/foliage.gdshader` (created once per surface by
  `VegetationLibrary`): the imported colour, recoloured by `data/vegetation_palettes/natural.tres`
  (Kenney's teal/salmon palette clashed with the terrain; user chose the natural palette),
  plus wind sway ∝ (height above base)² so bases stay planted, a per-instance phase in absolute
  coordinates and a coherent world wind direction. Wind is the `wind` global uniform (set from
  `data/world/wind.tres` by `WorldStreamer`, ready for weather). Trees and bushes fade over the last
  10 % of its range (`VISIBILITY_RANGE_FADE_SELF`: dithered in Forward+, a cut in Compatibility).
- A biome's own models (Phase 24): `BiomeDefinition.look` (`VegetationLook`,
  `data/vegetation_looks/`) draws that biome's plants with other meshes; the meadow uses
  `assets/environment/meadow/meadow_kit.glb`. **Only the drawing changes:** the meshes are named
  after the vegetation types and are in the size of the common models, so placement, collision,
  shade, fruit and saves do not know about it. `ChunkData.look` is the biome at the chunk's
  centre, so the change happens per chunk; types without a mesh in the look keep the common one.
  Chunks beyond LOD 0 use the `<id>_far` meshes (trees: ≈ 3,400 → 650 triangles). Materials use
  `shaders/foliage_textured.gdshader` (texture or only its outline, tinted from foot to top by the
  look; see-through leaf cards). Both foliage shaders move plants with
  `shaders/foliage_motion.gdshaderinc`. `tools/make_meadow_kit.py` builds the file from the CC0
  MegaKit. Landmarks still use the common models.
- Bending (Phase 24): grass, flowers, reeds and other soft plants (`VegetationType.bend` > 0;
  never one with collision) lean away from the fox and up to three animals near it, the companion
  first. `GrassBender` sends their positions as the global uniforms `bender_0`…`bender_3` (xyz in
  the scene, w = reach in m; 0 = nobody) every frame and again right after an origin shift, and
  fades those who come and go. Each blade leans by its own position, so a tuft under an animal
  opens to all sides. Reach and fading: `data/world/grass_bend.tres`; how many animals:
  `QualityPreset.bending_animals` (Low: only the fox).
- Quality: `Settings.quality` (a `QualityPreset`, default `data/quality/medium.tres`) scales
  every vegetation density (Low 0.4 / Medium 0.7 / High 1.0, §10). On `quality_changed`,
  `WorldStreamer.refresh()` bumps a generation counter and regenerates every chunk in place
  (old chunks stay visible until replaced).

## 4. Player (quadruped animal)

### 4.1 Species as data
`AnimalSpecies` (Resource): mesh scene, animation library, walk/trot/run speeds,
acceleration, turn rate, jump height, swim ability, diet (Phase 7), need modifiers, sounds.
Swapping species = swapping a `.tres`; no code changes.
First species: **Husky** (`data/species/husky.tres`), Quaternius' Ultimate Animated Animal
Pack (CC0) in `assets/animals/husky/husky.glb`: 49-bone skeleton, 12 clips (Idle, Idle_2,
Idle_2_HeadLow, Walk, Gallop, Gallop_Jump, Jump_ToIdle, Eating, Attack, Death, hit reacts),
none looped in the file. `model_scale` 0.34 fits the 1.3 m capsule; `model_yaw_degrees` 180
turns its +Z-facing rig to the game's −Z forward.
**The player currently plays the Fox** (`data/species/fox.tres`, user's choice after the Husky):
same Quaternius rig and clip names (51 bones, longer 8-bone tail), `model_scale` 0.28 (≈ 1.3 m
nose to tail tip), clip speeds Walk 0.45 / Gallop 2.27 m/s, `walk_speed` 1.1 m/s. The Husky
stays in `data/species/` as an alternative; switching is a one-line change in `animal.tscn`.

### 4.2 Movement
- Scene: `scenes/player/animal.tscn` — `Animal` (CharacterBody3D) with `%MovementComponent`,
  `%PlayerInput` and `%StateMachine` (Idle, Locomotion, Jump, Fall). Forward is `-Z`.
- Physics layers (named in `project.godot`): **1 `world`** (static geometry, terrain),
  **2 `player`**, **3 `interactable`** (interaction targets, Phase 7), **4 `fauna`** (Phase 8;
  collides with `world` only). The player collides
  with `world`; camera collision only checks `world`.
- `CharacterBody3D` with capsule collider oriented horizontally (or two-sphere approximation).
- Camera-relative input; smooth acceleration and turning (quadrupeds turn in arcs, not in place).
- Gaits: walk / trot / run (Shift) driven by speed thresholds.
- **Ground alignment** (`GroundAligner`): four rays under the paws (front/back × left/right,
  species `paw_half_length`/`paw_half_width`) → pitch from front vs back, roll from left vs
  right, clamped to `max_tilt_degrees` (Husky 25°) and exponentially smoothed. Only the model
  pivot (`%Model`) tilts; the CharacterBody3D and its capsule stay upright. Level in the air or
  when `level` is set (swimming).
- States (`StateMachine` component): Idle, Locomotion, Jump, Fall, Swim, Interact (Phase 7),
  Rest.
- **Swimming:** `GameState.water_level` (published by `WorldStreamer`); water depth over the
  paws = water level − body height. `Swim` starts above `swim_enter_depth` and ends below
  `swim_exit_depth` with the paws on the bottom (hysteresis). While swimming, buoyancy pulls
  the body to `float_depth` under the surface instead of gravity, speed × `swim_speed_factor`,
  jumps are dropped and the model stays level. A species with `swim_enter_depth` 0 walks along
  the bottom.
- **Intent-based control:** `MovementComponent` never reads `Input`. A controller writes
  its intent (`move_input`, `sprint`, `request_jump()`): `PlayerInput` for the player,
  the AI for fauna (Phase 8). The maths lives in the pure `LocomotionModel` (unit-tested).
- **Gaits in Phase 1:** full input = trot, `sprint` = run; walk is the band below the
  walk/trot midpoint (starting, stopping, analogue input later). Velocity always follows
  the heading, and the heading turns at a speed-dependent rate, so turns are arcs.

### 4.3 Camera
`SpringArm3D` third-person rig with mouse orbit, collision, zoom (wheel), slight lag and
auto-recentre behind the animal while moving. Sensitivity and invert-Y in Settings.
**Landing shake (Phase 11):**
- `MovementComponent.landed(fall_speed)` fires when `move()` takes the body from the air to
  the floor; `MotionEffects` uses it too.
- `CameraRig.on_landed()` adds trauma above 6 m/s of fall (full at 14 m/s).
- The camera's `h_offset`/`v_offset` and roll shake by ≤ 0.08 m and ≤ 1.5° × trauma², and the
  shake decays over 0.3 s (`CameraRigSettings`).
- Off with Settings → Controls → Camera shake (`Settings.camera_shake`, persisted).

- Scene `scenes/player/camera_rig.tscn`: `CameraRig` (top-level) → `%Yaw` → `%Pitch` →
  `%SpringArm3D` (mask `world`, sphere probe) → `%Camera3D`. Tunables in
  `data/camera/default_camera_rig.tres` (`CameraRigSettings`); sensitivity/invert-Y move to
  `Settings` in Phase 10.
- **Physics interpolation is enabled project-wide.** The rig itself opts out and follows the
  target's `get_global_transform_interpolated()` in `_process`, so the view is smooth on
  high-refresh displays while gameplay stays at a 60 Hz physics tick.
- Cursor: captured on left click, released with `pause` (Esc).

### 4.4 Animation
- Animation set (`AnimalSpecies.animations`, logical → clip) covers idle, walk, trot, run, jump,
  fall, eat, drink, lie_down, sniff, swim and tired_idle (Phase 6). Husky fallbacks, each
  documented in `animation_fallbacks`: trot → Gallop (slower), fall → Jump_ToIdle, drink → Eating,
  lie_down → Idle_2_HeadLow, swim → slowed Walk, tired_idle → Idle_2_HeadLow looped. A clip
  used both looped and once gets a separate looped copy (`<clip>_loop`).
- Anti-slide: `ClipAnalysis` measures each locomotion clip's authored ground speed from its
  planted paws (Husky: Walk 0.57, Gallop 2.51 m/s); playback scale = speed / that, capped at
  `max_animation_time_scale` (2.5) so legs never cycle frantically (a little slide at full run;
  Husky `walk_speed` is 1.2 m/s so walking matches exactly).
- `AnimationController` (on the Animal) builds its `AnimationTree` in code once `Animal` has
  instanced the species model under `%Model`: a state machine with `locomotion` (BlendSpace1D
  idle/walk/trot/run by speed → TimeScale for anti-slide; the idle point is a Blend2 of rested
  and tired idle driven by `NeedsComponent.tiredness()`), `jump`, `fall`, `swim` and one-shot
  `eat`/`drink`/`lie_down`/`sniff` that return to locomotion at their end. It follows
  `StateMachine.state_changed`; loops are set on copies of the clips in its own library.
- Footsteps: at start-up `ClipAnalysis.contact_times()` finds when each paw touches down in the
  walk and run clips (cached per species model; e.g. the Fox walk is a lateral sequence
  back-right → front-right → back-left → front-left). `AnimationController` runs a clock per
  clip with the tree's delta × scale and emits `footstep(paw)` when the audible clip crosses a
  contact — only in locomotion, on the ground, not swimming, above 0.3 m/s (audio: Phase 9).
`AnimationTree` with a state machine; locomotion via `BlendSpace1D` (speed) and additive
head-look. Procedural foot placement using Godot's `SkeletonModifier3D`-based IK is a
Phase 11 polish item.

- **Foot planting and head-look (Phase 11)**, player only:
  - `LegIK` is a custom `SkeletonModifier3D` doing analytical two-bone IK per leg (thigh,
    lower leg, paw tip). The tip's place along the lower bone comes from the paw bone's rest
    pose (`AnimalSpecies.leg_chains`, "upper>lower>paw"). It keeps the animated bend plane.
  - `FootPlanter` (`data/player/foot_plant.tres`) casts one ray per leg per physics tick under
    the animated tip. It moves each paw by the gap between that ground and the model's tilted
    ground plane through the body, clamped to ±12 cm and smoothed. On flat ground or an even
    slope the gap is 0, so the clip is untouched.
  - `HeadLook` (`data/player/head_look.tres`) drives a `LookAtModifier3D` on
    `AnimalSpecies.head_bone`. The forward and up axes are found from the rest pose (+Y and +Z
    on the fox). Limits are ±60° yaw and ±30° pitch. It looks at the `Interactor`'s target,
    else the nearest `fauna` within 8 m, else 4 m ahead, smoothing a top-level target node.
  - Both fade their influence to 0 in the air, swimming and above trot speed.
  - Godot 4.7's `TwoBoneIK3D` had no visible effect on this rig in tests, hence `LegIK`.
  - Modifier results only exist during the skeleton update: read posed bones in
    `Skeleton3D.skeleton_updated`.

- **Movement effects (Phase 11):** `MotionEffects` (on the Animal, `data/fx/motion_effects.tres`)
  owns a pool of 4 one-shot `GPUParticles3D`: soft round billboard sprites with a radial
  gradient texture, fading out. Their buffer is sized once to the largest effect and set per
  effect with `amount_ratio`, so nothing is reallocated.
  - Footsteps (`AnimationController.footstep`) raise dust tinted by the current biome's ground
    colours when at ≥ 0.9 × trot speed, nothing at a walk, and splashes when the surface is
    water. The surface comes from `FootstepAudio.surface()`, so sound and effect agree.
  - A landing from a fall of ≥ 3 m/s raises a bigger puff, or a splash in water.
  - Wading into water splashes.
  - `QualityPreset.motion_effects` turns them off (Low).

### 4.5 Default input map

| Action | Keyboard / mouse | Gamepad (Xbox names) |
|---|---|---|
| `move_forward/back/left/right` | W / S / A / D | Left stick |
| `sprint` | Shift (hold) | RT |
| `jump` | Space | A |
| `interact` | E / left click on highlighted target | X |
| `sniff` (highlight nearby resources) | Q | Y |
| `rest` | R (hold) | B |
| `camera_zoom_in` / `camera_zoom_out` | Mouse wheel up / down | RB / LB |
| `map` (Phase 10b) | M | View |
| `journal` (Phase 15) | J | D-pad left |
| `pause` | Esc | Menu (Start) |
| `camera_look_left/right/up/down` | — | Right stick (not remappable) |
| `toggle_debug_overlay` (debug) | F3 | — |
| `toggle_free_fly` (debug) | F4 | — |
| `debug_refill_needs` (debug) | F5 | — |
| *camera orbit* | Mouse move (captured) — not an action, see below | Right stick |

All actions are defined in `project.godot` `InputMap` and remappable at runtime. Keys are
bound by `physical_keycode` so the layout works on non-QWERTY keyboards (e.g. AZERTY).

- Camera orbit reads `InputEventMouseMotion` directly in `CameraRig`; `InputMap` cannot
  bind mouse motion to an action.
- Zoom is split into two actions because a wheel event has no analogue axis.
- "Hold" behaviour (`sprint`, `rest`) is gameplay logic on top of the action, not part of
  the `InputMap`.

## 5. Needs system

- `NeedDefinition` (Resource): id, max, decay per minute, critical threshold, effects.
- Initial needs: **hunger**, **thirst**, **temperature comfort**, **energy**.
- `NeedsComponent` ticks at a fixed rate (e.g. 4 Hz), applies biome/weather/activity
  modifiers (running drains energy and thirst faster; hot biomes raise temperature).
- Emits `need_changed(id, value)` and `need_critical(id)`. Critical needs slow movement —
  the game is cozy, so there is **no death**; consequences are soft (slower, tired animation).
- Pure logic lives in a `RefCounted` class (`NeedsModel`) so it is unit-testable without scenes.
- Data: `NeedDefinition` (`data/needs/{hunger,thirst,temperature,energy}.tres`): value 0…100,
  starts full, lower = needier (for temperature comfort, lower = hotter). `decay_per_minute` is
  the base rate while trotting in neutral conditions. User-chosen "moderate" pacing, full →
  critical at a trot: thirst 8 min, hunger 12 min, energy 15 min, comfort 10 min in a fully
  warm biome. Critical at ≤ 25, recovered only above 35 (`recover_margin`, no flicker).
  What low and empty needs do is a `NeedEffect` (ADR-012, below).
- Modifiers (`NeedModifiers`, `data/needs/need_modifiers.tres`): hunger, thirst and energy change
  at `−decay × multiplier` of the activity (idle / walk / trot / run / swim; missing = 1, negative
  = recovery: energy recovers while idle, 15 min from empty to full). Temperature comfort follows
  the felt warmth instead, `−decay × (biome warmth + activity heat)`: `BiomeDefinition.warmth`
  (hills 1.0, meadow 0.3, forest −0.4, river valley −0.6), running +0.5, idle −0.2; in water
  (wading or swimming) the felt warmth is −1.5, so water always cools off.
  Since Phase 9 the felt warmth also follows the **time of day** (−0.3 at midnight … +0.2 at
  noon, cosine) and the **weather** (cloudy −0.1, rain −0.5): `NeedsComponent.felt_warmth()`.
  While it rains thirst drains ×0.7 (`NeedModifiers.rain`).
- **Desert climate (Phase 18):**
  - `BiomeDefinition.night_drop` makes the biome warmth fall towards midnight
    (`NeedModifiers.day_fraction`; desert 3.6, savanna 1.0).
  - `need_multipliers` scale needs per biome (thirst ×1.6 in the desert, ×1.2 on the
    savanna).
  - `dry` biomes feel no rain.
  - Desert noons are hot, and its midnights slightly cold when standing still.
- **Cold on the snow (Phase 17):** above `GameState.snow_line` (set by `WorldStreamer` from
  `TerrainSettings`), the felt warmth gets `snow_warmth` (−2.2).
  - Comfort reacts to `NeedModifiers.comfort_warmth(felt)`. That is the felt warmth itself
    down to `cold_knee` (−1.6); colder, it rises again at `cold_steepness` (×2), so comfort
    recovers less and less and then drops once the value turns positive (`is_too_cold`).
  - No biome reaches the knee off the snow, even at midnight in the rain standing still (a
    test checks this). Water keeps its own −1.5.
  - On the snow at midnight, standing still, comfort drops. Running at noon recovers it, and
    so does coming down.
  - `NeedsComponent.is_cold()` drives the vignette. The F3 line says "cold".
- `NeedsModel` (pure): values, `rate_for()`, `tick()`, clamping and critical state with signals
  `value_changed` / `critical_entered` / `critical_exited`. `NeedsComponent` (on the Animal) ticks
  it at 4 Hz with the activity from `MovementComponent`, the warmth of `GameState.current_biome`
  and water depth; it emits `need_changed(id, value)` and relays crossings to
  `EventBus.need_critical` / `need_recovered`. F3 shows the values; F5
  (`debug_refill_needs`) refills them until eating and drinking exist (Phase 7).
- Soft consequences (ADR-003, ADR-012), eased so nothing snaps: every tick `NeedsComponent`
  recomputes `effects` (`NeedEffects` from its `effect_table`) and moves
  `MovementComponent.speed_multiplier` (multiplies every target speed; above 1 it also lifts the
  run-speed cap) towards its speed factor at 0.1/s; `tiredness()` eases to 1 (0.5/s) while the
  `tired` cue is active (energy low or empty) and drives the tired idle blend (§4.4);
  `NeedsVignette` (`scenes/ui/needs_vignette.tscn`, `shaders/needs_vignette.gdshader`,
  `data/ui/needs_vignette.tres`) warms and darkens the screen edges, half intensity for one
  critical need and full for two or more, fading at 0.25/s.
  While the animal is too cold, its edges ease to a frosty blue (`cold_tint`) at no less
  than `cold_intensity` (0.6).
- **Need effects by tier (ADR-012, in progress):** `NeedsModel.tier()` is NORMAL, LOW (critical)
  or EMPTY (at 0, until above `NeedDefinition.empty_recover_margin`, 8); `tier_changed` fires
  once per change. Each need has its own `NeedEffect` per tier (`data/needs/effects/`, listed in
  `data/needs/need_effects.tres`, a `NeedEffectTable`): speed / jump / rest factors, sprint
  FULL / BURSTS / NONE, drain multipliers on other needs, sniff range factors and a cue. Heat
  effects (`warmth` HOT, `lifted_in_shade`) pause in shade or water; cold ones answer to
  `is_cold()`. The pure `NeedEffects` combines the active ones (lowest factors, strictest
  sprint, drains multiplied per need and capped at ×2, widest sniff, cues without duplicates),
  the feeling-well bonus (every need ≥ 70 %: speed ×1.05) and the intensity setting (Off keeps
  only cues and sniff help; Gentle keeps half of each effect and turns "no sprint" into bursts).

  | Need | Low | Empty | Cue |
  |---|---|---|---|
  | Thirst | sprint in bursts, comfort drains ×1.3, water sniff ×1.5 | no sprint, comfort ×1.6 | pant |
  | Hunger | energy ×1.3, rest ×0.75, food sniff ×1.5 | energy ×1.6, rest ×0.5 | growl |
  | Energy | sprint in bursts, jump ×0.75 | no sprint, jump ×0.5, speed ×0.9 | tired |
  | Comfort (hot, in the sun) | speed ×0.9, thirst ×1.3 | no sprint, thirst ×1.6 | pant |
  | Comfort (cold) | energy ×1.3 | energy ×1.6, jump ×0.75 | shiver |

  **Abilities (wired):** `NeedsComponent` sets `MovementComponent.jump_multiplier` and gates
  `sprint_allowed` through `SprintBursts` (pure: a 4 s burst, then 3 s catching its breath;
  not sprinting refills it). Asking to sprint while it may not emits `effect_blocked(need_id,
  &"sprint")` once per attempt and need, relayed to `EventBus.need_effect_blocked`: the
  `NeedMeter` of that need flashes twice (`NeedsHudSettings.flash_*`, shown even if faded) and
  `UiSounds` plays the critical chime lower (`need_blocked`, pitch 0.6). The shade is asked
  (`shade_source`, default the `WorldStreamer`) only while comfort is low.
  **Drains, rest and nose (wired):** `NeedsModel.tick(…, drains)` multiplies a need's rate by
  `NeedEffects.rate_multiplier()` only while it is dropping (recovery is never slowed); the
  component passes its `effects`. The Rest state scales the energy it adds by `rest_factor`.
  The `Sniffer` (`needs`) widens `food_radius()` / `water_radius()` by the `food` / `water`
  sniff factors (the long-range water scent keeps its own range).
  **Cues (wired):** `NeedCues` (on the Animal, `data/needs/need_cues.tres`) shows the active
  cues on the species model under `Model`, fading at 1.5/s: `pant` raises the chest 2.5 % at
  3 Hz and plays a breathy loop, `growl` rumbles 4 s after hunger turns low and then every
  25–45 s, `shiver` rolls the body ±1.8° at 12 Hz. Both sounds are synthesised by
  `tools/need_cue_sounds.py` (`assets/audio/needs/`). `tired` stays the tired idle.
  **First-time hints:** the first time thirst, energy or heat stops a sprint, the
  `HintDirector` explains it (`too_thirsty`, `too_tired`, `too_hot`) until that need recovers.
- HUD (`NeedsHud`, `scenes/ui/needs_hud.tscn`, `data/ui/needs_hud.tres`): bottom left, one
  `NeedMeter` per need, an icon inside a ring that empties with the need (ring colour
  `NeedDefinition.color`). Icons are silhouettes drawn in code by `NeedIcon`: a drop (thirst), an
  apple (hunger), a sun (comfort) and a moon (energy). Kenney's icon packs had no matching set,
  and the user chose code-drawn icons. Meters start hidden, fade in when their need drops below 90 %
  and fade out 2 s after it is full again; a critical meter pulses gently (dims and brightens, no
  red, no sound). The HUD and vignette live in both sandboxes (`main.tscn` is still empty).

## 6. Interaction system

- `Interactable` component (on `Area3D`): `interaction_type` (EAT, DRINK, COOL_OFF, REST,
  SOCIAL, PICK_UP for finds, SETTLE for making a den home), prompt text, duration, need effects, cooldown/regrowth time.
- `Interactor` on the player: shape-casts forward, picks the best target by distance and
  facing angle, shows prompt, runs the interaction (locks movement, plays animation, applies effects).
- Water: chunks with water planes expose DRINK and COOL_OFF (wading/swimming) — implemented
  as the virtual `WaterAccess` provider (below).
- Food sources (berries, grass, fallen fruit) deplete and regrow; state stored per chunk
  as a delta so saves stay small.
- **Implemented (Phase 7):**
  - Physics layer 3 `interactable`. `InteractionDefinition` (`data/interactions/`): type,
    prompt, mode `ONCE` (effects once at the end of `duration`) or `HOLD` (effects per second
    while E is held; stops when those needs are full), `need_effects`, logical animation,
    `food_kind`, `regrowth_minutes`.
  - Providers are colliders on layer 3 implementing `interaction_target(shape_index)` and the
    `is_target_available(key)` / `consume_target(key)` protocol behind `InteractionTarget`;
    `Interactable` (Area3D) is the discrete one.
  - `Interactor` (Node3D on the Animal, `data/interaction/interactor.tres`): a ShapeCast3D
    sphere 0.9 m ahead of the body, probed at 10 Hz and on request; `InteractionScoring`
    (pure) ranks by horizontal distance and facing (≤ 1.8 m, ≤ 80°). `PlayerInput` writes the
    intent (`request_interaction()`, `interact_held`); a request on the ground from Idle or
    Locomotion switches the `StateMachine` to `Interact`.
  - `Interact` state: stops the animal, plays the action through
    `AnimationController.play_action()`, applies the effects via `NeedsComponent.add()`,
    consumes the target and emits `EventBus.interaction_performed(type, id)`. Moving or the
    target going away cancels without effects.
  - `InteractionPrompt` (`scenes/ui/`): "E · Eat berries" at the bottom centre, fading in and
    out with the target and hidden while interacting. F3 shows the current target.
  - **Food:** `berries` (+20 hunger), `apple` (+15 hunger, +5 thirst), `mushroom` (+12),
    `grass` (+10) in `data/interactions/`, 2 s to eat, regrowing after 3 / 5 / 4 / 2 game
    hours. `AnimalSpecies.diet` lists the kinds a species eats (fox and husky: berries,
    fruit, mushroom — no grass; the `Interactor` ignores the rest).
    - Sources are vegetation: `VegetationType.food` (tan mushrooms, large grass) and
      **drops** (`VegetationDrop`), props derived per parent instance on the worker: 4–6
      berry clusters on each **berry bush** (a round bush built in code, `ProceduralMeshes`,
      because the Nature Kit bushes are spiky plants) and 0–3 **apples** on the ground under
      each oak. Drops are seeded per (seed, chunk, type, parent index), LOD 0 only, never under
      water; their meshes (low-poly sphere clusters, plain material) are built by
      `VegetationLibrary`.
    - **Food in every biome (Phase 24):** the bands that had none grow their own, each with its
      own drop id and interaction: prickly pears (desert, +15 hunger and +8 thirst; plant
      `cactus_prickly`), marula under the paler plateau trees (savanna), blackberries (hills),
      cloudberries near the shore (lakes) and bilberries below the snow line (mountains).
      `VegetationDrop.slots` puts drops at evenly spaced places, one each, so the prickly
      pears sit on the pads.
    - **Adding a plant moves no old one:** a type's number in the `VegetationScatterer` seeds
      where it grows. Give a new type the next `VegetationType.added_round`: rounds are
      numbered in order, so older plants keep their numbers and saved worlds their trees.
    - Each LOD 0 chunk gives every edible instance in the player's diet
      (`WorldStreamer.edible_kinds()`) a sphere in its `FoodArea` (shape owners, no nodes —
      see `docs/notes/terrain-streaming-perf.md`); the chunk is the provider. Eating hides the
      instance (zero scale) and disables its sphere until `GameState.game_minutes` passes its
      regrowth time (checked once a second only while something is depleted).
    - **Per-chunk deltas:** depletion lives in one `ChunkDeltaStore` owned by the
      `WorldStreamer` (`deltas()`) and shared by every chunk: absolute chunk coord → resource
      id → instance index → regrow minute. Only changes are stored. A chunk that loads again
      re-hides what is still depleted and drops what regrew meanwhile; LOD changes keep the
      state; an instance counts as depleted until `regrow()` shows it, so it is never edible
      while invisible. `to_dict()` / `from_dict()` (versioned, JSON-friendly rows) are ready for
      saves (Phase 10, §9).
  - **Water:** `WaterAccess` (on the Animal) is a virtual provider (no shapes) registered with
    the `Interactor` (`add_virtual_provider()`), asked on every probe. DRINK (`drink.tres`,
    HOLD +12.5 thirst/s, empty → full in 8 s) when the ground 0.8 m ahead of the nose lies
    ≥ 5 cm under `GameState.water_level` (one reused downward ray on the `world` layer) and
    the paws are at most 0.6 m above the surface, or while wading; COOL_OFF (`cool_off.tres`,
    HOLD +20 comfort/s) only while wading (paws 5 cm … `swim_enter_depth` deep). Wading, it
    offers whichever of thirst and comfort is lower; each target stays available while its own
    condition holds, so a drink is never cut short. No water targets while swimming; water
    never runs out.
  - **Rest:** holding R on the ground (from Idle or Locomotion, not swimming) — or choosing a
    REST target such as a den with E — switches to the `Rest` state (lying, tired-idle loop):
    energy recovers at `data/interaction/rest.tres` × place (open 1.67/s, **shade** ×2, **den**
    ×3, the fox's own **home** den ×4, Phase 21; on top of the idle recovery) and `GameState.clock_scale` is ×10 (reset on leaving, even
    if freed). It gets up on release or move input. `Rester` decides the place: DEN when the
    `Interactor`'s target is a REST target (HOME when its id is `Rester.HOME_ID`), SHADE when `WorldStreamer.is_shaded()` (group
    `world_streamer`) finds a tree within `VegetationType.shade_radius` × scale (trees only;
    O(trees in the chunk)), else OPEN. Dens are `den_log` props (Kenney `log_large`, rare in
    every biome) whose `interaction` is `den.tres`; vegetation `food` became `interaction`, so
    chunk targets also carry non-food interactions (dens never deplete, need no diet).
  - **Sniff (Q):** `Sniffer` (on the Animal, `data/interaction/sniff.tres`) plays the sniff
    animation when nearly still and, with one sphere query on the interactable layer (same
    provider protocol), lights up the nearest 24 available foods in the diet within 25 m with
    pooled billboard sparkles (`shaders/sniff_marker.gdshader`: unshaded, additive, pulsing;
    growing with distance beyond 8 m so far ones stay legible), plus one blue sparkle at the
    nearest water (16 directions × 6 rings of downward rays). Sparkles last 4 s, fading over the
    last 1.2 s; 2 s cooldown. Sparkles are floating-origin shiftable.
  - **Water scent (Phase 10b):** when no water is within 25 m, the `Sniffer` scents it from up
    to 1.5 km away. `WaterScent` searches the height function, not loaded chunks: water is
    wherever the terrain is ≥ 0.3 m under `sea_level`. It walks rings every 16 m outwards with
    ~16 m of arc between samples, then pulls the first hit back along its ray to the near shore
    (1 m steps). It runs as one `WorkerThreadPool` task with the sniffer's own `HeightSampler`
    (≤ ~28 k samples with no water, ≈ 130 ms on a worker in WSL; nothing on the main thread
    but polling). The result is shown as a trail of 6 blue sparkles, 3 m apart on the ground
    towards the water, fading in 0.2 s after one another. `water_scented(absolute)` is emitted
    for the map. With seed 12345 the spawn's nearest lake is ≈ 761 m away, about 3 min at a
    trot.

## 7. Fauna AI

- `FaunaDirector` spawns animals per loaded chunk from the biome's fauna table, caps the
  global count and despawns with the chunk.
- `FaunaAgent`: lightweight FSM (Wander, Graze, Flee, Approach, Follow, Rest), steering
  on terrain (seek, avoid, separation) instead of navmesh baking per chunk.
- Perception: distance + angle checks at 5–10 Hz with staggered updates.
- Temperament per species: shy (flees), curious (approaches), friendly (can follow player
  after a SOCIAL interaction). Social interactions: greet/sniff, play, follow.
- Distant agents degrade to cheaper update rates (AI LOD).
- **Implemented (Phase 8):**
  - `FaunaAgent` (`scenes/fauna/fauna_agent.tscn`): a CharacterBody3D on layer 4 with the
    player's components — `MovementComponent` (`camera_relative` off: `move_input` is a world
    XZ direction), `AnimationController`, `GroundAligner`, `StateMachine` — and the species
    model spawned by the shared `Animal.spawn_species_model()`. Behaviour states
    (`FaunaState`) write intent and run the same `apply_*` / `move` ticks as the player
    states. Each agent has its own seeded RNG (`decision_seed`) and a `home`; it is
    floating-origin shiftable (home shifts with `EventBus.origin_shifted`).
  - **Behaviours** (states named as `FaunaDecision` constants): Wander (random points within
    `radius` of home, 2–6 s pauses, `wander_steps` per bout), Graze (stand, eat animation),
    Rest (lying pose via the controller's `Rest` mapping), Flee (sprint away from the player),
    Approach (walk to `approach_stop_distance`, watch `watch_time`), Follow (keep
    `follow_distance`, trot to catch up, for `duration`; started by `FaunaBrain.start_follow`).
    Each reports `is_done()` when its bout ends.
  - **`FaunaBrain`** perceives the player (group `player`: distance, closing speed, direction)
    at 5 Hz, staggered per agent, and asks the pure **`FaunaDecision.decide()`**: an unfinished
    Follow first; then fleeing (inside `flee_radius` when the player closes faster than
    `flee_trigger_speed`, or inside `startle_radius`; kept until `safe_distance`); an
    unfinished Approach; a new Approach by `approach_chance` inside `approach_radius`; the
    current bout while not done; else wander / graze / rest by `idle_weights`. Tunables:
    `FaunaProfile` (`data/fauna/`).
  - **Steering on terrain** (no navmesh): `FaunaSteering.clear_direction()` tries the desired
    direction, then ±30°…±135°, against `FaunaAgent.is_clear()` — an obstacle feeler (0.4 m
    high, 1.2 m) that rejects surfaces steeper than the species' walk limit, and a ground probe
    1.5 m ahead rejecting drops, water and steep ground. The choice is kept for 0.1 s. The
    brain adds a separation push from agents within 2 m. A wander target that cannot be
    reached is dropped.
  - **Species and temperaments** (data): `FaunaSpecies` (`data/fauna/`: id, name, the
    `AnimalSpecies`, temperament, profile, herd size, wander radius, follow time) sets the
    agent's species, brain profile and wander radius (`FaunaAgent.fauna`). Temperament
    profiles in `data/fauna/temperaments/`: **shy** (flees from a running approach — closing
    faster than 5 m/s, above the fox's 4 m/s trot — within 8 m, or anything within 1 m, until
    20 m away; tuned in Phase 10b after the Phase 8 playtest found animals skittish), **curious**
    (walks over to look from 5 m; flees only if
    rushed at very close), **friendly** (comes to 2.5 m, never flees), **calm** (grazes most,
    flees only if nearly run over). Traits: all can be greeted; curious and friendly play;
    friendly ones follow after playing.
  - **Species** (Quaternius Ultimate Animated Animal Pack via the Poly Pizza mirror, CC0, same
    rig and clips as the fox; `assets/animals/<id>/` with LICENSE.md): **deer** and **stag**
    (shy), **shiba_inu** (friendly), **alpaca** (curious), **horse** and **donkey** (calm).
    `data/species/<id>.tres` holds the model (scales 0.30–0.48, measured against the fox), clip
    ground speeds measured with `ClipAnalysis` at that scale (walk speed ≈ walk clip, so hooves
    do not slide), gaits, and a collision capsule (`AnimalSpecies.body_radius` /
    `body_length`, fitted by `FaunaAgent`); none swims. `data/fauna/<id>.tres` adds
    temperament, herd size and wander radius. Hoofed clips differ in name (`Idle_Headlow`,
    `Jump_toIdle`).
  - **Wolf (Phase 15b):** a seventh species from the same Quaternius pack (Poly Pizza
    `P1gU3Qkr9r`, CC0), with the same rig and clips as the husky and shiba.
    - `data/species/wolf.tres`: scale 0.4 (head 0.84 m, body 1.15 m: between the shiba and
      the deer); measured `clip_ground_speeds` Walk 0.724, Gallop 3.243.
    - `data/fauna/wolf.tres`: **shy**, packs of 1–3, wanders 24 m, quiet.
    - Forest and hills at weight 1, the rarest of each. The hills' `fauna_chance` went from
      0.18 to 0.19, so their animal density stays ≥ 0.4 per chunk.
  - **Zebra (Phases 18 and 25):** `tools/make_zebra.py` (plain Python) builds
    `assets/animals/zebra/zebra.glb` from the CC0 horse, rig and clips kept, so it grazes with
    its head down like one (`data/species/zebra.tres`, `model_scale` 0.42).
    - **Stripes:** each vertex's UV counts stripes (`u`) and says how much of them is black
      (`v`); a 64 px texture holds one stripe. They run across the body and turn level down the
      legs. Its mipmaps fade them to grey far away instead of flickering.
    - `data/fauna/zebra.tres`: **calm**, herds of 4–7, wanders 20 m. Savanna only, at weight 3,
      with horses and deer (1 each).
    - The species animation test now compares the clips mapped to run and walk, not fixed
      names.
  - **Fennec (Phase 18):** `tools/make_fennec.py` (bpy, like the ibex) builds
    `assets/animals/fennec/fennec.glb` from the CC0 fox.
    - It keeps the rig and every clip. Its ears grow ×1.9 from their base (×1.25 wider),
      blended by each vertex's ear-bone weight. The body is slimmer, and the coat pale sand
      with a cream chest and tan legs.
    - `data/species/fennec.tres` is the fox's at scale 0.21 (75 %). Measured clip speeds: Walk
      0.300, Gallop 1.695.
    - `data/fauna/fennec.tres`: **shy**, alone or in pairs, out 18:00–7:30. It is the
      desert's only big animal (`fauna_chance` 0.08); every biome now has big fauna again.
  - **Activity hours (Phase 18):** `FaunaSpecies.hours` (from → to, wrapping past midnight;
    zero means always).
    - A chunk whose herd is out of its hours spawns nothing and is rolled again on the next
      sync. Rolls are deterministic, so the same herd appears once its hours begin.
    - Herds already out stay until they leave.
  - **Ibex (Phase 17):** `tools/make_ibex.py` (bpy, run locally; ADR-008) builds
    `assets/animals/ibex/ibex.glb` from the CC0 alpaca.
    - It keeps the rig and every clip, so `data/species/ibex.tres` is the alpaca's with the
      dimensions scaled to 0.3. The clip speeds were measured again (Walk 0.614, Gallop 2.827).
    - The changes: a shorter neck, a slimmer body, two scimitar horns skinned to `Head`, and
      a grey-brown coat with a pale belly and dark legs.
    - It climbs slopes up to **60°**, where the fox stops at 45°, and jumps higher (1.2 m).
    - `data/fauna/ibex.tres`: **shy**, herds of 3–5, wanders 20 m.
    - Mountains only, at weight 4 (the commonest there), with alpacas (3), deer (2) and
      stags (1).
    - Its re-exported mesh stores vertices in world space, so its box is 100× its pose. The
      portrait studio frames it by its bones (below).
  - **Spawning** (`FaunaDirector` in the world scene, `data/fauna/director.tres`): when a chunk
    becomes full detail (LOD 0, `WorldStreamer.chunks_changed`), the pure `FaunaPlan.roll()`
    decides — seeded per (world seed, chunk) — whether it hosts a herd (biome `fauna_chance`,
    18–22 % since Phase 10b, so 0.4–0.5 animals per chunk on average with the larger herds:
    deer 3–5, horse 2–4, alpaca 2–4, donkey 1–3), of which species (`BiomeDefinition.fauna` weights) and where (within 12 m of the
    chunk centre). Spawns are queued (1 per frame) and placed by a downward ray on dry ground
    ≤ 25° and ≥ 25 m from the player. **Cap: 10 animals.** An animal leaves when its chunk
    stops being full detail (its collision goes) or beyond 120 m; the same chunk brings the
    same herd back.
  - **Herds (Phase 13):** a chunk's spawns form one `FaunaHerd` and spawn **whole or not at
    all**, so the cap never splits a herd.
    - Members wander around the herd's **current centroid** (`FaunaAgent.wander_centre()`),
      not their own spawn points.
    - A member beyond `herd_leash` (10 m) heads back (`strayed()`).
    - When one starts to flee, the others within `alarm_radius` (15 m) are alarmed for
      `alarm_seconds` (3 s) and flee too. `FaunaBrain` applies that after the pure
      `FaunaDecision`, and never interrupts a moment with the player.
    - Values in `data/fauna/director.tres`. `warm_up()` instances each species once at load, so herds appear in ≈ 1 ms.
  - **Young (Phase 22):** a herd may bring young (`FaunaSpecies.young_chance`, `young_count`,
    `young_scale`: deer, ibex, zebra 0.4; horse, alpaca, donkey 0.35; wolf pups, fennec kits
    0.3; none for the lone stag or the shiba). `FaunaPlan.roll` draws them after the adults
    (so herds without young are as before), each 1.5 m from a mother; a spawn is
    `[species, xz, seed, mother slot]` (−1 for adults). The director spawns them after their
    mother (`FaunaHerd.add(agent, slot)` / `member_at(slot)`) and leaves one out when she did not
    appear; `largest_herd()` ≤ `max_agents`.
    - A young `FaunaAgent` (`young`, `mother`) has its model and capsule scaled and calls
      higher (`AnimalVoice.YOUNG_PITCH`).
    - `FaunaBrain` passes its choice through the pure `FaunaDecision.young_choice()`: fleeing,
      meeting the player and approaching stay its own; otherwise it goes back to her beyond
      4 m, grazes or rests when she does, or tags along (`FaunaTagAlongState`: a spot 1.4 m at
      her side, trotting when she is far). Without her it lives on alone, still small.
  - **Drinking at dusk (Phase 22):** `FaunaSpecies.drink_hours` (17.5–19.5 h, around the 18 h
    sunset, for every grazer and the wolf; not the fennec). At the director's 4 Hz check,
    `plan_drinks()` lets at most one herd a check, once a game day, look for water:
    `find_shore()` casts rays on 5 rings × 12 directions within 70 m of the herd's centre
    (water ≥ 0.15 m deep under `GameState.water_level`), then walks 1.5 m steps towards it to
    the last dry, gentle ground. With water near, `FaunaHerd.start_drinking()` keeps the shore,
    the way into the water and where the herd was, absolute (origin shifts do not move them).
    - `FaunaBrain` passes its choice through `FaunaDecision.thirst_choice()`: a calm choice
      (wander, graze, rest, tag along) becomes `Drink` while the herd wants it to drink.
    - `FaunaDrinkState`: walks to its own spot (`drink_spot()`: along the shore, 1.8 m apart,
      0.5 m back), or drinks where it stands when blocked; faces the water and plays the
      species' `drink` action for 8–14 s, then `drank()`. Fleeing interrupts it; it comes back.
    - The trip ends when all have drunk or after 45 game minutes; then `wander_centre()` is
      where the herd was (`return_point()`) until its centre is back within half the leash.
  - **Sleep (Phase 22):** `FaunaSpecies.sleep_hours` (21–5.5 h; the fennec by day, 8.5–17 h;
    the wolf never), each animal up to 20 game minutes earlier or later (`FaunaAgent.sleepy()`).
    - `FaunaBrain` passes its choice through `FaunaDecision.sleep_choice()`: calm choices and
      approaches become `Sleep`, and a sleeper does not flee from a quiet player. Drinking,
      alarms and moments with the player come first.
    - `FaunaSleepState`: walks to its place in the huddle (`FaunaHerd.bed_spot()`, round where
      the centre was when the first went to bed, absolute; young half a gap from their mother),
      then lies down. No model has a lying clip: the resting pose plays and the model sinks by
      `sleep_sink`, legs into the ground. Sleepers do not call (`AnimalVoice`).
    - Waking: a player within `FaunaProfile.wake_radius` (12 m) moving faster than `wake_speed`
      (5 m/s: running, not trotting; `FaunaPerception.player_speed`), or a member fleeing, gets
      the whole herd up for `awake_minutes` (30 game minutes).
  - **Friendship (Phase 23, ADR-014):** `Friendship` (pure) keeps 0–100 trust per species, values
    in `data/fauna/friendship.tres`: a greeting earns 5, playing 8, at most 25 a game day; tiers
    `FAMILIAR` at 25 and `FRIEND` at 70. It never goes down.
    - `FriendshipTracker` (in `world.tscn`, off in the attract world) feeds it from
      `EventBus.animal_greeted` / `animal_played` and announces each new tier once on
      `EventBus.friendship_tier_reached` (not on loading), which `DiscoveryCard` shows.
    - The journal's cards of met wild species show it as five hearts (`HeartRow`).
    - What it changes is in the pure `FriendshipEffects.adapted()`: a copy of the species'
      `FaunaProfile` (the shared one is never touched). Familiar: flee, startle and safe
      distances × 0.6. Friend: none of them, it comes up to 3 m, and species that never
      approached may (12 m, chance 0.15). `FaunaDirector` keeps one copy per species, gives it to
      each agent (`FaunaAgent.reactions`) and renews it, for animals already out too, on a new
      tier. A herd alarm still makes a friend flee.
  - **Companion (Phase 23):** `CompanionKeeper` (in `world.tscn`, group `companion_keeper`) looks
    after the one animal that travels with the fox, from `invite()` to `say_goodbye()`. It takes
    a grown animal of a friend species over from its herd (its young get another mother; without
    one it cannot come) and from the director (`FaunaDirector.release()` / `adopt()`), so it
    outlives its chunk and does not count for the cap. Values in `data/fauna/companion.tres`.
    - `FaunaSocial` (the agent's `Interactable`) offers one thing at a time: greet, play, invite
      ("Travel with the deer", open for 30 s) and, while travelling, goodbye. Goodbye must be
      held (`InteractionDefinition.hold_to_finish`) and has a lower `priority`, so anything
      else in reach goes first. `Interactor.target_changed` also fires when the same target
      offers something else.
    - With `FaunaAgent.companion` set, `FaunaBrain` skips herd, fear and bedtime
      (`FaunaDecision.companion_choice()`). `FaunaCompanionState` goes at the fox's side (right
      behind, it would be under the camera), at the fox's own speed plus 0.8 m/s per metre
      behind, up to 10 m/s (slower species get a `speed_multiplier`), steps aside, waits on the shore while the fox swims and lies down by
      the resting fox.
    - Left behind (35 m, or over 9 m for 8 s) with the fox on land, it turns up 10 m away on
      dry, gentle ground: only when neither place is on screen. Beyond 55 m it is frozen, since
      the ground there may have no collision.
    - Saved as species, decision seed and origin (`FaunaAgent.origin_chunk` / `origin_slot`),
      under `companion` in `SaveData.friendship`. After loading it is *awaited* until the fox
      stands on land with dry ground beside it; saving meanwhile keeps it.
    - No double: while it travels `FaunaDirector.set_away()` leaves its place out when its herd
      is rolled again, and its young get another mother. Goodbye clears it.
    - Life together: `CompanionLife` (in `world.tscn`, 4 Hz) makes it play once the fox has stood
      in `Idle` for 20 s (at most once a minute, until the fox moves), and look towards the
      nearest find (20 m) or, with the fox standing, hinted landmark (`LandmarkHints.nearest()`,
      1500 m). Standing, it turns its body (`FaunaCompanionState.point`), and a `HeadLook` with
      `only_gaze` turns its head. When the fox sniffs it sniffs too, calls if it has a voice, and
      notices finds up to 60 m away for 8 s.
    - `MapScreen.companion_mark()` draws a heart where it is when over 12 m from the fox.
  - **AI LOD** (4 Hz checks): ≤ 40 m full (brain 5 Hz, ground alignment every 4th tick); ≤ 90 m
    brain 2 Hz, behaviour every 3rd tick (`FaunaAgent.tick_stride`), no alignment; beyond,
    frozen (`PROCESS_MODE_DISABLED`). Fauna skip footstep analysis and share one looped clip
    library per species.
  - **Social** (SOCIAL interactions, no need effects — user decision): every agent carries an
    `Interactable` (`%Social`, layer 3) whose definition names the species ("Greet the deer").
    The provider protocol gained an optional `begin_target(key)` (`InteractionTarget.begin()`,
    called by the Interact state), so the animal stops and sniffs back (`Social` state) while
    the fox greets it (`greet.tres`, 2 s, sniff). Afterwards curious and friendly animals offer
    **"Play with the …"** (`play.tres`, 1.5 s): they gallop in circles around the fox (`Play`, 5 s)
    and friendly ones then **follow** for `follow_seconds` (75 s). Calm and shy ones just accept
    the greeting; greeting again waits 20 s; nobody can be greeted while fleeing, following or
    playing. A moment with the player (Social, Play, Follow) is never cut short by
    `FaunaDecision`. Shy animals flee from a fast approach but let a calm one close (startle
    1 m). `EventBus.animal_greeted` / `animal_played(species_id)` for audio (Phase 9) and a
    future discoveries journal.
  - **Cost** (WSL, 10 animals at full rate, timed directly): AI ≈ 0.65 ms/frame (behaviour +
    `move_and_slide` 0.48, alignment 0.13, brain 0.05) — under the 1.5 ms budget. The engine's
    per-body/per-skeleton work adds ≈ 1–1.5 ms of physics time on top (noisy under WSL).

### 7.x Critters (Phase 13)
Small animals live in a **critter layer**, separate from `FaunaAgent`: no nodes, no physics,
no AnimationTree.
- **`CritterPlan`** (pure) rolls a full-detail chunk's critters of each `CritterKind`
  (`data/critters/<id>.tres`: biome counts, chance, hops, flee values). It is deterministic
  from (world seed, chunk, kind), so a chunk always brings back the same ones.
- **`CritterSystem`** (in `world.tscn` and the terrain sandbox, `data/critters/system.tres`):
  - Since Phase 19 it extends **`CritterCore`**, which holds the kinds, settings and packed
    arrays and the shared low-level moves and checks: hops, splashes and plops, valid spots,
    ground heights. **`CritterBirds`** (Phase 22) comes between them with the herons' flight
    and the kingfishers. `CritterSystem` keeps the other behaviours and the public queries.
    The split keeps the files under the 1000-line lint limit.
  - Keeps every critter in packed arrays: kind, chunk, home, hop from/to/progress/length/
    height, state (IDLE / HOP / FLEE), timer, yaw, scale, zig-zag sign. Removal swaps with the
    last entry, written out per array, because packed arrays are values in GDScript.
  - Decides at 30 Hz (beyond 60 m, every 3rd tick) and animates hops every frame: a parabola
    between ground heights from the `HeightSampler`, so there are no rays.
  - Each kind is drawn by a `CritterModel` from its `CritterKind.model`,
    `assets/critters/<id>.glb` (Phase 25); `TreeLife` does the same for squirrels and owls:
    - `tools/critter_shapes.py` describes each animal as rounded cones, and
      `tools/make_critters.py` (plain Python) blends them into one continuous skin: distance
      fields, surface nets, quadric edge collapses. Each file has a full mesh (≈ 1,500–1,900
      triangles) and a lighter one (≈ 400), used beyond `CritterSettings.light_model_distance`
      (16 m).
    - `shaders/critter.gdshader` moves them on the GPU: bounding, walking or paddling legs, ears,
      tail, a nibbling head, sitting up (marmot, squirrel, a gnawing beaver) and curling into a
      ball (hedgehog). Each kind sets the uniforms it needs in `CritterKind.model_motion`.
    - The vertices carry the joint, the limb and how much they follow it. The instance's custom
      data carries the move's progress and strength, whether it swims and its mood
      (`CritterModel.motion()`; moods are eased on the CPU).
    - Cost on the GTX 1050 (Windows, Medium, 1080p, 500 m of meadow, two runs each): none that
      shows, p50 6.4 ms and p95 8.1–8.2 ms before and after.
      Adding the other five kinds changed nothing measurable there (p95 8.5 ms before and
      after), nor did the birds (p95 8.4–8.8 ms before, 8.5–8.7 after) or the
      water animals and insects (8.3–8.7 before, 8.3–8.8 after); lakes, forest, wetland and
      mountains were not measured.
    - **Birds** (`tools/bird_shapes.py`, `CritterKind.winged`) use `shaders/winged.gdshader`
      instead: the skin has the wings folded; a separate pair of open wings (a two-sided sheet
      with coverts, flight feathers and, on eagle and vulture, fingers) grows out of the shoulder
      in flight, beats and bends at the wrist. Legs step, paddle or trail; the head pecks and
      looks about. Custom data: `CritterModel.flight()`. `BirdSettings` and `SoarerSettings`
      hold their own `model` and `model_motion`.
    - **Cold-blooded animals and insects** (`tools/small_shapes.py`) add thin two-sided `Fin`s:
      a fish's fins and the wings of butterfly and dragonfly, with borders and dots.
  - Follows `WorldStreamer.chunks_changed` (full-detail chunks) and `EventBus.origin_shifted`.
  - Cap: 120.
- **Rabbits:** meadow (1–3 per hosting chunk) and hills (1–2), 45 % of chunks. They graze
  with short hops around home.
  - **The fox running at one** (within 7 m, moving faster than 2 m/s, or bumping into it
    within 1.5 m) makes it **flee**: 1.4 m zig-zag hops away for ≥ 6 s, after which it
    calms down where it is.
  - Hops never land in water or on slopes steeper than 35°.
- **Budget (measured, 120 critters):** decisions + hops ≈ 0.11 ms (p95 0.19), drawing
  ≈ 0.07 ms per frame.
- **Ducks** are `CritterKind.behaviour = &"swimmer"` (`data/critters/duck.tres`): meadow,
  forest and river valley, 2–5 in 80 % of chunks **that have water**.
  - The group's centre is the first of 12 deterministic candidates in the chunk that is water
    ≥ 0.4 m deep (`CritterPlan.roll(…, accept)`).
  - They sit at the water surface, bob (drawing only), and glide on 1.5 m paddles every
    2–6 s around home.
  - **A running fox makes them flee** across the water (3 m in 1 s, zig-zag 20°) with a
    splash: `MotionEffects.make_emitter()`, a pool of 3, off on Low.
  - Every move must land on water deep enough, so they never leave it.
- **Frogs (Phase 14)** are `CritterKind.behaviour = &"amphibian"` (`data/critters/frog.tres`,
  a model whose long hind legs stretch out in a leap and whose throat swells): wetland (3–5) and river valley (1–3), 75 % of the chunks that have banks.
  - **A bank** is ground from 5 cm under the water up to `bank_height` (0.4 m) above it,
    gentle, with water ≥ `min_depth` (10 cm) within 2 m. That rule holds for spawning, every
    hop and resurfacing.
  - The group centre is the first of **24** candidates (`CritterPlan.roll(…, tries)`) that is
    a bank. The group spreads within 2 m and grazes within 1.5 m of home.
  - **Rolled one chunk and kind per tick**, after the other kinds: finding banks takes ≈ 0.4 ms per
    chunk (≤ 1.3 ms). A row of chunks turning full-detail at once would otherwise cost
    ~2 ms in one frame; this way frogs appear < 0.2 s after their chunk.
  - **Scared** (the same running-fox rule):
    - the frog leaps (`State.DIVE`) into water deep enough within 2.5 m, looking in 12
      directions starting straight away from the fox
    - on landing: a **plop** (`SynthSounds.plop()`, an `AudioStreamPlayer3D` on SFX) and a
      splash
    - it stays under the water (`State.UNDER`, not drawn) for 4–8 s
    - it comes back up on a bank 1.5–8 m away, out of the fox's reach if it can (else at
      least twice its startle distance)
    - no water within reach: it flees on land like a rabbit
  - **The chorus** (`assets/audio/ambience/frog_chorus.wav`) is an ambience layer: wetland
    0.4 at night (0.04 by day), valley 0.12 at night. It is built by `tools/frog_chorus.py`
    from three CC0 croaks: 50 calls in bouts over a 20 s seamless loop, each pitched 0.85–1.2×
    and filtered by distance.
  - The wetland's water layer is the river's, quieter (0.18 / 0.15).
- **Herons (Phase 14)** are `CritterKind.behaviour = &"wader"` (`data/critters/heron.tres`,
  ≈ 1 m tall): wetland (1–2) and valley (1), 30 % of chunks with shallow water.
  - They stand in water 5–40 cm deep (`wade_depth`), on the bed, and take slow 35 cm steps
    every 4–12 s around home.
  - **Scared** (within 12 m and the fox faster than 1.5 m/s, or within 5 m): they **fly**
    (`flee_hop` is the flight): ~20 m (0.5–1.4×), 4 m high, 3.5 s, to shallow water. They
    look in 12 directions starting straight away from the fox, splash on take-off, and wade a
    step away if no landing is found.
  - Wings: folded while wading, beating slowly in flight (`CritterSystem.is_flying()`), the legs
    trailing behind.

- **Hours (Phase 15b):** `CritterKind.hours` (from → to, wrapping past midnight; zero means
  always). Each tick marks which kinds are out. Out of its hours a critter keeps its place and
  timers but is not simulated, not drawn and not `is_shown()`, so the journal can't meet it.
- **Hedgehogs (Phase 15b)** are `behaviour = &"curler"` (`data/critters/hedgehog.tres`:
  a spiny back with pale-tipped tufts, a pale face, a black nose).
  - Meadow and forest (1–2), 35 % of chunks, out 20:30–5:30.
  - They graze in short, slow hops like a hopper. **Scared, they curl into a ball where they
    are** (drawn squashed) until the fox is gone and `calm_seconds` pass.
- **Fish (Phase 15b)** are `behaviour = &"leaper"` (`data/critters/fish.tres`, a
  speckled trout with fins, its body waving from side to side: `sway` in `critter.gdshader`).
  - Lakes and rivers of the meadow, forest, valley and wetland, in water ≥ 0.6 m deep.
    Group centres get 24 tries, like frogs: deep water is patchy.
  - They are **hidden under the water** (`State.UNDER`). Every 6–20 s one **leaps**
    (`State.LEAP`, `graze_hop` = 1.2 m across, 0.5 m up, 0.6 s) towards home if it has
    strayed. It goes nose up out of the water and nose down back in, with a plop and a splash
    at each end, and lands only in deep water. The fox doesn't scare them.
  - The journal needs only 0.3 s of a leap (`JournalEntry.sight_seconds`).
- **Marmots (Phase 17)** are `behaviour = &"whistler"` (`data/critters/marmot.tres`, mesh in
  code: chubby and brown, with a pale belly and muzzle, small ears and a dark tail).
  - Where and when: mountains (2–4), 40 % of chunks, out 7:00–19:30, on slopes ≤ 32°.
    **Never above the snow line**, which `_dry_and_gentle` checks.
  - Their spawn spot is their **burrow** (`home`). They graze in short hops within 3.5 m of
    it. Idle, they **sit up** now and then, keeping watch (drawn stretched up, 3 s in every
    7).
  - **Scared** (the fox moving within 14 m, or anywhere within 8 m):
    - **it whistles** (`SynthSounds.whistle()`: two sharp calls sliding from 2.9 to
      2.3 kHz, ≈ 0.45 s; one 3D player, `whistles` counts them)
    - it dashes home in 1.6 m bounds and **hides in the burrow** (`State.UNDER`, not shown)
      for 20–40 s
    - it stays in while the fox is within 14 m, then **peeks out** and grazes again
  - A fox standing still beyond 8 m can watch them. Journal `sight_radius` 16 m.
- **Lizards (Phase 18)** are quiet whistlers (`data/critters/lizard.tres`: `alarm_call` and
  `sits_up` off; a slim sandy model with a dark back and a banded tail). Its splayed legs swing
  level (`splayed` in `critter.gdshader`) while its body and tail wave with the steps.
  - Where and when: desert 3–6 and savanna 1–3, 50 % of chunks, out 8:00–18:30 (the sun).
  - They bask still and scurry short distances. Approached (the fox moving within 6 m, or
    anywhere within 3 m), they **dart** in quick 1.2 m dashes, without a sound, and **vanish**
    under a rock or bush for 8–15 s, coming out once the fox has gone.
- **Desert hares (Phase 18)** are hoppers (`desert_hare.tres`; a lean sandy hare with very
  long ears).
  - Where and when: desert 1–2, savanna 1–3, out from 17:00 to 9:30 (dawn and dusk, and the
    cool night).
  - They flee like rabbits in long zig-zag bounds (1.8 m).
- **Otters (Phase 19)** have their own `otter` behaviour (`otter.tres`; a long, sleek
  procedural otter about 1 m from nose to tail tip).
  - **Where:** lakes 1–3 and the river valley 1, in 25 % of chunks, in water at least 0.6 m
    deep. Each island **otter den** gets a family of 3–4 when its chunk rolls (`den_family`).
    They spawn in the water nearest the den, found on rings round it (≤ 256 samples, once).
  - **Left alone**, between moves (2–5 s) an otter:
    - glides about its home (14 m) in 2 m strokes
    - dives (hidden 4–9 s) and comes up 3–10 m away, homeward if it has strayed
    - floats on its back (`Pose.ON_BACK`: flipped and raised)
    - swims to the nearest low, gentle bank (8 rays to 20 m), climbs out and rolls about
      (`Pose.ROLLING`)
    - from the bank, slides back in with a plop
  - **Curious:** a fox within 12 m that isn't rushing is watched (the otter faces it). Within
    5 m the otter backs off, swimming away or sliding into the water.
  - **Startled** (within 2.5 m, or within 7 m with the fox faster than 3 m/s), it dives and
    comes up beyond the fox's reach.
  - It is drawn low in the water (−0.08 m), or raised on its back (+0.17 m) because the flipped
    body hangs below its origin. `CritterSystem.pose_of()` and `is_swimming()` are for tests.
- **Beavers (Phase 19)** have their own `beaver` behaviour (`beaver.tres`; a stout procedural
  beaver with a flat paddle of a tail).
  - **The lodge:** each group (`builds_lodge`) lives at a lodge on the waterline at its centre.
    - `CritterPlan.roll_group()` gives the centre. The site must be 0.7 m under to 0.4 m above
      the water, gentle, with water deep enough within 4 m; up to 64 tries, because the
      waterline is thin.
    - `BeaverLodges` (a child node) draws the lodges with one MultiMesh
      (`ProceduralMeshes.lodge()`: a mud dome under 64 crossing sticks, ≈ 3 m across). Each
      lodge has a cylinder collider on the world layer and follows rebases.
    - Lodges come and go with their chunks.
    - Group members that fall in the shallows spawn in the lodge's deep water instead.
  - **Where:** lakes 2–3, wetland and river valley 1–2, in 50 % of chunks. That is ≈ 46 lodges
    per 300 lake chunks, so a few round the fox in the lakes.
  - **Left alone**, between moves (2–5 s):
    - forage: swim to a bank within 15 m of the lodge and gnaw there
    - come back with a stick (`Pose.CARRYING`; a second MultiMesh draws it in the teeth)
    - go into the lodge (hidden 8–18 s)
    - or swim about near it
  - **Startled** (within 4 m, or within 9 m with the fox faster than 2 m/s): it **slaps its
    tail** (`SynthSounds.slap()`: a crack over a 95 Hz thump and falling spray, with a splash)
    and dives into the lodge. It stays in while the fox is within 9 m, then comes out
    1.5–5 m from it.
  - `CritterSystem.lodges()` and `slaps` are for tests.
- **Swans (Phase 19)** are swimmers (`swan.tres`; a large white procedural swan with a long,
  curving neck, about 1 m long).
  - **Where:** pairs in the lakes and the wetland, in 35 % of chunks, on water at least 0.6 m
    deep.
  - **Pairs:** `keeps_pair` makes a calm swan glide to a spot 1.4 m from its partner, the
    nearest of its kind in its chunk (`CritterCore._beside_partner()`). The two stay together,
    and find each other again after fleeing.
  - **Shy:** within 14 m with the fox faster than 1.2 m/s (so even walking), or within 6 m, they
    glide away over the water and never fly.
- **Pond turtles (Phase 22)** are slow amphibians (`turtle.tres`, a domed shell of
  plates and a striped neck that draws back when scared): wetland (2–4)
  and lakes (1–3), out 8–19 h. They bask on the banks, crawl 25 cm at a time, slide in when the
  fox runs up and stay under for 8–16 s.
- **Kingfishers (Phase 22)** have their own `fisher` behaviour (`kingfisher.tres`, a winged
  model): one in 30 % of the wetland, river valley and lakes chunks that
  have room for its perches, out 6–20 h.
  - `KingfisherPerches` keeps two bare branches for each bird (one MultiMesh, no colliders), in
    water 0.1–0.8 m deep with ≥ 0.45 m within 3.5 m, 14–28 m apart. A bird without room for the
    second does not spawn.
  - Every 5–14 s it plunges within 4 m (`State.DIVE`, a plop), is hidden for a moment and flies
    back, or turns to look elsewhere. Scared (9 m and running, or 3 m), it flies to the perch
    farther from the fox.
- `CritterSystem.basis_of(i)` is the pose and size of a critter as drawn; `draw()` uses it,
  and tests read it.

- **Tree life (Phase 15b):** `TreeLife` (in both world scenes; `data/critters/squirrel.tres`,
  `owl.tres`) keeps the critters that live in trees. It uses packed arrays and a MultiMesh per
  kind like `CritterSystem`, and has the same `count` / `position_of` / `kind_of` /
  `is_shown` interface, so the journal reads both.
  - When a chunk turns full detail, its trees (`tree_source`, by default
    `TerrainChunk.spots(&"tree_top")`) are read **once**. A seeded roll per (world, chunk,
    kind) picks which trees host each kind (`biome_counts`, `chance`). Hours as for critters.
  - **Squirrels** (`climber`; forest 1–3, 55 % of chunks, out 7:00–19:30):
    - they forage in hops within 2.5 m of their tree's foot
    - scared (startle 2.5 m, or the fox running within 7 m), they **dash up the trunk and
      cling to it under the crown** (45 % of the tree's height, 18 cm off its axis)
    - they come down 6 s after the fox has gone
  - **Owls** (`percher`; forest and valley, 1 per hosting chunk, 30 %, out 20:00–5:30):
    - they sit on the crown's **real top**: `perch_point()` lifts the top spot, which is at
      92 % of the tree's height
    - they turn their head every 2–5 s and **hoot** (`SynthSounds.hoot()`, positional) every
      20–45 s when the player is within 60 m
    - scared (startle 5 m, or the fox running within 10 m), they **fly** (3 m arc, 2.5 s) to
      the loaded tree top closest to 20 m away, wings beating (`winged.gdshader`)
  - Journal entries: squirrel (sight 8 m) and owl (12 m). 19 animals in all.
  - **Budget:**
    - Each tree's foot height is sampled once, at spawn: the first version sampled it every
      tick for every squirrel, 0.45 ms per tick for 76 critters.
    - Critters beyond `far_distance` are updated every third tick.
    - Measured: 0.063 ms p50 per tick for 76 tree critters in a 7×7 forest.

### 7.y Birds (Phase 13)
`BirdFlocks` (in `world.tscn` and the terrain sandbox; `data/critters/birds.tres`) works like
the critter layer (packed arrays, one MultiMesh, chunk-driven, origin-shifted), but for flocks.
- **Rolls:** a full-detail chunk rolls one flock of 4–9 (`BirdFlocks.roll()`, deterministic):
  forest 55 %, meadow 35 %, valley 30 %, hills 15 %, with one plumage colour per flock from a
  palette. At most 60 birds.
- **Perches:** the nearest treetop within 15 m (`TerrainChunk.spots(&"tree_top")`: crown top from
  the tree mesh's AABB × scale, birds spread over 0.8 m of crown), else a patch of dry ground
  (2.5 m).
- **By day** a flock moves on every 12–35 s, 15–40 m away. Each bird flies an eased arc
  (≈ 6 m up, scaled by distance) with its own speed.
- **The fox running (> 2.5 m/s) or jumping within 7 m** scatters the whole flock 30–50 m
  away from it.
- **At night** they roost: no calm moves and no song.
- **Drawing:** a winged `CritterModel` (`assets/critters/songbird.glb`, ≈ 18 cm), the lighter
  mesh beyond 14 m. The wings open and beat in flight; on the ground they peck, in trees they
  only look about. The custom data names the flock's colour, which tints all but the belly, bill
  and legs. No shadows.
- **Birdsong follows the birds.** `AmbienceLayer.follows_birds` (the meadow and forest bird
  layers) multiplies the level by `BirdFlocks.presence(listener)`: perched birds within 40 m
  of the player / 6, 0 at night. There is no birdsong without birds; the intermittent spells
  stay.
- **Budget:** decisions at 15 Hz; per frame one transform, custom data and colour per bird.
- **Golden eagles (Phase 17):** `Soarers` (in both world scenes; `SoarerSettings`,
  `data/critters/eagle.tres`).
  - **When:** by day, while the fox is over the mountains, up to 2 appear (5 % a second).
    Their circle's centre is 60–160 m away and always over the mountains.
  - **Flight:** they soar 45–70 m above the ground, in circles of 35–70 m at 9 m/s, banking
    18°. The flight height eases towards the higher of the ground under them and under their
    centre. The circle drifts at 1.2 m/s and turns back before leaving the mountains.
  - **Look:** its own model (2.1 m across, golden nape, fingered wings, a fanned tail), wings
    always spread and flexing slightly (`soars` in `winged.gdshader`).
  - **Sound:** every 12–35 s one within 250 m cries (`SynthSounds.cry()`: a high, falling,
    wavering "kyee-ah", ≈ 0.8 s).
  - **Leaving:** beyond 450 m from the fox, and at night.
  - **Journal:** a new `JournalEntry.Source.SOARER` (`sight_radius` 110 m, since they are
    seen from far below); the tracker reads `count()` / `position_of()`.
  - **Budget:** decisions at 4 Hz (≤ 2 height and 2 biome samples each); per frame one
    transform per eagle. Measured under 0.3 ms per tick and 0.05 ms per frame.
- **Vultures (Phase 18):** a second `Soarers` node, "Vultures" (`data/critters/vulture.tres`).
  - Over the desert and savanna, up to 3, lower than the eagles (25–40 m), in wider (50–90 m)
    and slower (7 m/s) circles. Their own model: 2.4 m across, sandy and black, a bald head in a pale ruff.
  - Silent: `cry_seconds` (0, 0) means they never call.
  - `EncounterTracker.soarers` is now a list (eagles, vultures); a journal entry each.

### 7.z Butterflies, dragonflies and fireflies (Phases 13–14)
- **`Flitters`** (one node per `FlitterKind`; `data/critters/butterflies.tres`,
  `dragonflies.tres`): small fliers around the player, each visiting a chunk spot
  (`FlitterKind.spots`), by day or at night, in their biomes. Phase 14 generalised the Phase
  13 `Butterflies` into it, with butterfly behaviour unchanged.
- **Butterflies** (by day, in the meadow, valley, hills and wetland): up to 14 around the
  player, one per 6 flowers within 22 m.
  - Flowers come from the full-detail chunks (`TerrainChunk.spots(&"flower")`; the chunk
    keeps references to its flower buffers, not copies) twice a second.
  - Each flits in a wobbly loop ≈ 0.75 m above its flower and moves on to a nearby one every
    ~20 s.
  - The fox moving faster than 2.5 m/s within 2.5 m scatters them up and away for 1.5 s.
  - Drawing: a `CritterModel` (`butterfly.glb`, ≈ 10 cm, drawn at 1.6×: dark-edged wings with
    eyespots) with `winged.gdshader`, always flying; each has a colour of its kind's palette,
    and beyond `light_model_distance` (7 m) the lighter model is drawn.
- **Dragonflies** (by day, in the valley and the wetland): up to 10, one per 10 water plants
  within 22 m.
  - Spots: `TerrainChunk.spots(&"water_plant")`, i.e. every reed, cattail and water lily
    (`TerrainChunk.WATER_PLANTS`).
  - They **dart** (`FlitterKind.darts`): hover still for 0.5–1.8 s, then dash at 5 m/s to a
    new point within 1.6 m of the spot, 0.4–0.8 m up. They move on every ~8 s.
  - Drawing: `dragonfly.glb` (≈ 7 cm, drawn at 2.4×: big eyes, a ringed body tinted
    blue/green/red). Its four clear wings beat fast and shallow, the hind pair later than the
    fore one (`hind_lag`). They face where they go.
- **`Fireflies`** (a `GPUParticles3D` following the player; `data/critters/small_life.tres`,
  `SmallLifeSettings`): at night in the forest, the river valley and the wetland.
  - 60 additive soft dots drift on turbulence in a 28 × 2 × 28 m box, with a pulsing alpha.
  - `amount_ratio` follows the darkness (the sky's stars).
  - No CPU work beyond positioning the box.
- All are off on the Low preset (`QualityPreset.motion_effects`).

### 7.w Animal journal (Phase 15)
- **Entries:** `data/journal/journal.tres` (`JournalSettings`) lists 14 `JournalEntry`s in
  journal order: 6 fauna species, rabbit, duck, frog, heron, songbird, butterfly, dragonfly,
  firefly.
  - Each entry holds its name, a short blurb, a `sight_radius` and its `animal`: the very
    resource its system uses (`FaunaSpecies`, `CritterKind`, `BirdSettings`, `FlitterKind`,
    `SmallLifeSettings`).
  - Sightings are matched by that resource, and `biome_ids(table)` reads the biomes it lives
    in from the same data, so nothing is listed twice.
  - A test checks that every animal of the world (biome fauna, the scene's critter kinds,
    birds, both flitter kinds, fireflies) has exactly one entry.
- **`AnimalJournal`** (RefCounted): the animals met, with the game minute and biome of the
  first sighting. `discover()` is true only the first time.
  - **Biomes visited (Phase 16b):** `visit_biome()` records the game minute and the absolute
    X, Z of the first entry into each biome.
  - JSON (version 2) is `{version, seen: {id: {minutes, biome}}, biomes: {id: {minutes, x,
    z}}}`. A version 1 journal loads with no biomes.
- **`EncounterTracker`** (in `world.tscn`; disabled in the attract world) checks at 4 Hz, only
  for entries not yet seen, whether an animal of that entry is:
  - within its `sight_radius` of the player: 4 m for frogs and insects, 5–8 m for most,
    10–12 m for the shy and the far (deer, heron, ducks on the water, birds in the treetops)
  - **on screen**: `on_screen()` is a by-hand check against the camera's field of view,
    because `Camera3D.is_position_in_frustum` returns false headless
  - and it must stay there for 1 s. Frogs under water (`CritterSystem.is_shown()`) don't
    count; fireflies count once they glow ≥ 0.5 around the player.
  - The first sighting emits `EventBus.animal_discovered(id)`.
  - It also records every `EventBus.biome_entered` (not while disabled). A first visit emits
    `EventBus.biome_discovered(id)`, except for the journal's very first biome (where the game
    starts).
- **`PortraitStudio`** (a `SubViewport` with its own 3D world, transparent background, a key
  and a fill light) shows one entry's figure:
  - **Figures:** fauna use their game model held in the idle pose; small animals, the full
    model of `assets/critters`. Birds stand with their wings folded (or soar), insects have
    theirs open, in the first colour of their kind; the firefly
    (`SmallLifeSettings.firefly_model`) has an unshaded glowing bulb.
  - **Framing** is automatic from the figure's bounds (filling 80 % of the bounding sphere),
    seen from its left front. Walkers are seen from a little above, fliers from well above.
    Farm animals are framed by their bones. So is any rigged figure whose mesh box is over
    5× its skeleton's (the ibex; a test checks every animal's framed box is 0.2–4 m).
  - `spin` turns it. `snapshot(entry)` renders it once into a texture, cached per entry for
    the session. Headless it skips the render (no frame is ever drawn there) and returns a
    blank image of the right size.
- **`DiscoveryCard`** (a CanvasLayer in `world.tscn`, so it is freed in the attract world;
  `data/ui/discovery_card.tres`) shows the new-animal card on `animal_discovered`:
  - It slides in from the right (0.45 s), holds for 4 s and slides out (0.4 s).
  - It shows a turning figure on an opaque backdrop, "New!", the name and "Added to your
    journal", plus `SynthSounds.chime()` (E5 then B5, ≈ 0.9 s, −8 dB on SFX).
  - Discoveries queue. Its tween stops while the tree is paused, and it hides meanwhile.
  - On `biome_discovered` the same card shows the biome's ground colour in place of the
    figure, "New biome!", its name and "Added to your atlas". The biomes come from its
    `terrain`.
- **`JournalScreen`** (built in code by `GameFlow`, layer 55) opens with the `journal` action
  (J, remappable) or the pause menu's Journal button, and pauses the world. J or Esc closes
  it; it is off in the main menu.
  - A counter ("8 / 14 animals") over a 5-column grid of cards, in journal order, that
    scrolls when the window is short.
  - **Met animals:** the portrait, the name, "Lives in: …" (biome display names from
    `entry.biome_ids()`) and the blurb.
  - **Not met yet:** the same portrait as a dark silhouette, "???" and the "Lives in" line,
    to guide exploration.
  - Portraits are rendered by its own `PortraitStudio` (264 px, shown at 132) one after
    another on the first opening (≈ 50–70 ms each under WSL), and kept for the session.
  - A new studio's first render can come out empty, so `snapshot()` asks again (up to 4
    times) until the image has something in it.
  - Opening it emits `EventBus.journal_opened`. The last onboarding hint, "J to open your
    journal", shows once the first animal is met.
  - **Tabs (Phase 16b):** Animals (the above), Biomes and Travel (Phase 21, §7.u), switched
    by their buttons, Q / E, the left and right arrows or LB / RB; they wrap round.
  - **`BiomeAtlasPage`** (the Biomes tab) shows "N / 5 biomes", "Explored: X km²"
    (`ExploredMap.area()`, the cells' area) and a card per biome of the table.
    - **Visited:** a swatch of its two ground colours, its name, "First visited: day N" and
      "Animals met here: m / n" (the entries whose `biome_ids()` include it).
    - **Not visited:** a grey swatch and "???".

### 7.u Travel log (Phase 21)
- **`TravelLog`** (RefCounted, pure): metres travelled per `Mode` (walk, run, swim), the
  farthest point from home (the new-game spawn, x/z) and how many milestones of each kind
  have had their card. Only horizontal moves count.
  - A sample more than `max_step` (30 m) from the last is a jump (loading, respawn): skipped,
    and a new leg starts there. One closer than `min_step` (0.1 m) waits, so idle sway never
    adds up but slow creeping does. `break_leg()` forgets the last sample.
  - **Milestones:** `travelled_km` (1, 2, 5, 10, 20, 50, then every 50) and `farthest_km`
    (1, 2, 4, 8, 16, then every 8), from `data/journal/travel.tres` (`TravelSettings`).
    `milestone_reached(kind, km)` fires once per milestone; several passed at once (an old
    save resumed far away) fire one, the highest.
  - JSON: `{metres: {walk, run, swim}, farthest, home: [x, z], milestones: {travelled,
    farthest}}`; missing or bad values start at zero.
- **`TravelTracker`** (Node in `world.tscn`): every `interval` (0.25 s) gives the animal's
  absolute position to the log, with the mode: swimming in the Swim state, running when the
  player asks to sprint and may (`MovementComponent.sprint_allowed`), else walking. Relays
  milestones to `EventBus.travel_milestone(kind, km)`. Disabled in the attract world.
  Budget: one position read per interval.
- **`TravelPage`** (the journal's Travel tab): distance travelled and per mode, the farthest
  from home, the next milestones, the day on the trail, biomes visited, animals met and island
  treasures found. Distances read "850 m" below a kilometre, else "12.4 km". No HUD counter:
  the trip shows in the journal and the cards only.
- **`DiscoveryCard`** shows a milestone with a trail-coloured swatch: "Milestone!" /
  "5.0 km travelled" or "Farther than ever!" / "4.0 km from home", "Added to your travel log".

### 7.t Landmarks (Phase 21, ADR-013)
- **Placement (`LandmarkPlan`, pure):** one landmark per 1400 m cell at most (chance 0.8),
  the first of 16 random spots whose dominant biome has kinds, with dry ground (1.5 m above
  the water, or down to 0.8 m under it for a `shallows` kind) that rises or falls ≤ 3 m over
  8 points of the footprint's edge, and no hamlet within the footprint + 120 m. Cached per
  (seed, cell) under a mutex like `IslandPlan`; `circles_in()` clears tall plants in the
  footprint (`VegetationScatterer.landmarks`). ≈ 0.23 ms per cell.
- **Kinds (`LandmarkKind`, `data/landmarks/*.tres`):** standing stones (meadow), great pine
  (forest), fallen giant (river valley), heron rookery (wetland, in the shallows), granite tor
  (hills), hot spring (mountains), stone arch (desert), great acacia (savanna). Each has its
  shape, vegetation pieces, size, footprint, discover radius, shade or cosy radius, colour and
  a blurb. The lakes have none (their island treasures).
- **`LandmarkDirector`** (`world.tscn`): builds landmarks within 600 m from the nature kit's
  pieces (the chunks' meshes when the streamer has them), frees them beyond 700 m, works out
  at most one new cell per one-second lookup, and emits `EventBus.landmark_reached` within a
  kind's discover radius. Great trees shade (`SHADE_GROUP`), hot springs are cosy
  (`Rester.COSY_GROUP`).
- **Seen from afar:** within a kind's `far_radius` (1100–1600 m; 0 for the fallen giant) the
  director also builds a silhouette: the same pieces, no colliders or shadows, one unshaded
  material per landmark that ignores the fog, tinted once a second from the environment's fog
  colour (darker by `far_shade`), fading in over `far_fade` (110–220 m) and out over the last
  30 % of the far radius, and scaled by `far_scale(d)` = clamp(d / 250 m, 1, 4). A hot spring
  shows a steam column instead (off on Low). Hills hide silhouettes (depth-tested).
- **Found:** `EncounterTracker` records the first reach in `AnimalJournal` (format 4) and emits
  `landmark_discovered`; the discovery card says "Landmark!" in the kind's colour, the map
  draws a diamond in it, and the Travel tab counts them.
- **Hints (`LandmarkHinter`, `world.tscn`; values in `data/world/landmark_hints.tres`):** before
  a landmark is found, a circle on the map says it is somewhere inside. Three sources, looked
  at once a second:
  - **Sight:** a silhouette at least 0.3 opaque whose top is in the camera's frustum. The
    radius is 25 % of the distance (≤ 350 m), so it shrinks on the way.
  - **Hamlets:** within 60 m of a hamlet's well, once per hamlet a session, the villagers tell
    of the 2 nearest landmarks within 2.5 km not known yet (circles of 300 m).
  - **Sniffing:** `Sniffer.sniffed` picks up the nearest unknown landmark within 900 m (200 m).
  - `LandmarkHints` (kept in `AnimalJournal.hints`, journal format 5): key, kind, true centre
    and radius, which only shrinks (≥ 40 m). The map draws the circle shifted half a radius
    off the true spot in a direction fixed by the key (`circle_centre`), with a "?" in the
    kind's colour; finding the landmark replaces it with the diamond.
  - A first hint emits `EventBus.landmark_hinted(kind, source, direction)`; the discovery card
    shows "Seen far away" / "Heard in a hamlet" / "A strange scent", the name, and "To the
    north-east · circled on your map" (north is −Z, as on the map). Narrowing is silent.
  - Disabled in the attract world.
- **Lookouts (`LookoutPlan`, `LookoutDirector`; values in `data/world/lookouts.tres`):**
  - **Placement (pure, cached per (seed, cell) under a mutex):** one per 700 m cell at most.
    The highest of a 5 × 5 grid of samples climbs uphill (8 directions, a 40 m step halving
    when none rises, ≤ 12 moves, never leaving the cell) to its top. It is a lookout when
    nothing 2 m round it is higher, it stands ≥ 25 m above the mean ground 120 m round it,
    6 m above the sea, and clear (40 m beyond footprints) of hamlets and landmarks. So the
    gentle middle of the world has none; the first are in the hills (≈ 3.2 km out). ≈ 2 ms
    per cell.
  - **The director** builds a cairn (7 flat, faceted stones and a cylinder collider) on each
    top within 300 m, frees it beyond 360 m, one new cell per one-second lookup. By a cairn
    not climbed yet (14 m) it emits `EventBus.lookout_nearby` once a second; the
    `HintDirector`'s `lookout` hint ("A cairn! Hold R by it to look around") shows while it
    does.
  - **Looking out:** resting (the player's state machine in `Rest`) 3 s by such a cairn uses
    it, once: `ExploredMap.mark_lookout()` keeps it (saved with the map, `lookouts: {key:
    [x, y, z]}`; older saves load none), the fog clears 500 m round the top, and
    `LandmarkHinter.look_out()` circles every landmark not found within 1.8 km (15 % of the
    distance, ≤ 220 m, ≥ the hints' 40 m) without their own cards.
    `EventBus.lookout_used(key, hinted)` brings one card: "Lookout!", "A view from the top"
    and "3 places circled on your map" (or "The land around is on your map").
  - The map marks climbed lookouts with a small grey peak. Disabled in the attract world.

### 7.w Finds (Phase 21)
- **Kinds (`FindKind`, `data/finds/*.tres`, listed in `data/world/finds.tres`):** 17 small
  things, one or two per biome, a kind of several biomes in each: wildflower and four-leaf
  clover (meadow), pine cone and owl feather (forest), river pebble and kingfisher feather
  (river valley), banded snail shell and heron feather (wetland), mussel shell (lakes),
  kestrel feather and shed antler (hills, forest), quartz crystal and ammonite (mountains,
  desert), desert rose and a scorpion's shed skin (desert), porcupine quill and ostrich
  feather (savanna). Each has a shape, two colours, a size, a weight (rare ones are small),
  `when` (any time, dawn 5–8 h, night 21–5 h, or after rain: `Weather.wetness` ≥ 0.3), maybe
  `near_water` (ground 0.15–2 m above the water) and a blurb. Rare = weight < 0.5 or a `when`.
- **Placement (`FindPlan`, pure, not cached):** one find per 50 m cell with chance 0.4, at a
  random spot on dry ground; its kind drawn by weight among the dominant biome's kinds (shore
  kinds only at the water's edge). ≈ 10 µs per cell.
- **`FindDirector`** (`world.tscn`): every 0.5 s builds the finds within 70 m that show now
  and were not picked up, frees them beyond 85 m or when their time passes. A find is a few
  primitive meshes (`FindShapes`, drawn 2.2× their size to read at the camera's distance), a
  soft additive glint pulsing over it (one shared material) and an `Interactable` with a
  PICK_UP definition per kind ("Pick up the pine cone", the sniff animation, 0.8 s).
- **Picked up:** `AnimalJournal.finds` (`FindCollection`, journal format 6) counts each kind
  and keeps the picked spots (keys), so a picked find never comes back; older journals load
  none. `EventBus.find_collected(kind, first)`; the first of a kind gets a card ("New find!",
  the name, "Added to your finds").
- **Finds tab** (`FindsPage`, the journal's fourth tab): "n / 17 kinds of finds", then per
  biome its kinds: "Pine cone ×3" once found, "???" or "??? · rare" before.

### 7.s The den (Phase 21)
- **Sites (`DenPlan`, pure, not cached; `data/world/dens.tres`):** one per 320 m cell with
  chance 0.4 — always tried in cells within 600 m of the start, so a few lie 200–700 m from it
  — at the first of 6 random spots ≥ 3 m above the sea on gentle ground (rise ≤ 0.35 over
  3 m), 30 m clear of hamlets, landmarks and the start. A hollow under rocks in the desert,
  hills, mountains and savanna, under an old stump's roots elsewhere. ≈ 46 µs per cell.
- **`DenDirector`** (`world.tscn`): once a second builds the dens within 180 m (freed beyond
  220 m): primitive meshes round a dark hollow, a collider behind the mouth and an
  `Interactable` at it. A den not home offers SETTLE ("Make this your den", or "Move your den
  here" when the fox has one; sniff, 1.5 s); completing it makes it `home` (`DenHome`: key and
  absolute position, one at a time) and emits `EventBus.den_chosen(key, moved)`, with a card
  ("A home!" / "A new home!"). Home offers a REST HOLD interaction with id `Rester.HOME_ID`
  ("Rest in your den", ×4 energy) and gets bedding and, on a 2.6 m ring round it, one model of
  each find kind collected (a fixed slot per kind, redrawn on `find_collected`).
- **Saving:** resting within 4 m of home for 2 s emits `EventBus.den_rested` once a rest; the
  `WorldController` saves the game. `SaveData.den` (v6) keeps the home; the finds shown come
  from the journal. By a den not home, `EventBus.den_nearby` fires once a second: the hint "A
  snug hollow! E to make it your den".
- **Home compass (`DenCompass`, a CanvasLayer):** a faint arrow at the top of the screen with
  "Home · 420 m", shown when the den is farther than 60 m. Its angle is
  `DenCompass.bearing(camera forward, fox, den)` on absolute positions, so origin shifts do
  not move it. Settings → Interface → Home compass (`Settings.home_compass`, on / off).
- **Compass (`CompassStrip`, a CanvasLayer):** N, NE, E… slide past a mark at the top of the
  screen (180° of horizon, `heading_of(camera forward)`, north is −Z). Settings → Interface →
  Compass (`Settings.compass`, on / off). The home arrow moves below it while it shows. The map,
  always north up, has N, E, S and W on its edges (`MapScreen.compass_points()`).
- **Map:** the home den is a brown dome with a dark mouth. Director disabled (and compass
  freed) in the attract world.

### 7.v Rural hamlets (Phase 16, ADR-007)
- **`HamletPlan`** (pure and thread-safe; `data/hamlets/hamlets.tres`, `HamletSettings`, hung
  off `TerrainSettings.hamlets`) places hamlets; ADR-007 has the site rules.
  - **Layout:** the well at the centre, then 3–6 houses (three Quaternius variants) and a
    stable sharing a ring 18–28 m out, facing the well. The stable gets a 16-panel fenced pen
    beside it (`HamletLayout.pen`, for the farm animals of PR 2). Each house has 1–3 props
    (cart, barrel, hay, crate, bench).
  - Every piece is a `HamletPiece` (`data/hamlets/pieces/`): model, footprint radius, smoke,
    solid. No two pieces overlap (pen panels aside).
  - Layouts are cached per (seed, cell). Generating one costs ≈ 0.2 ms.
- **Clearings:** `VegetationScatterer.hamlets` (set by the `WorldStreamer`) asks
  `HamletPlan.circles_in(chunk rect)` once per chunk (usually nothing).
- **`HamletDirector`** (both world scenes):
  - Once a second it builds the hamlets within 300 m and frees those beyond 400 m. Building
    is spread over frames, ≤ 1 piece per frame.
  - A hamlet is one root node in the floating-origin group, with its pieces placed relative
    to the well. Models are scaled ×3 (the pack is modelled at a tenth of a metre).
  - Solid pieces get a box collider from the model's bounds on the world layer (1).
  - The `Windows` material surfaces share one emissive material, which glows warm with the
    darkness (the sky's stars).
  - Houses get chimney smoke (soft-dot `GPUParticles3D`, off on Low).
  - **Far plumes (Phase 16b):** hamlets within `plume_radius` (1.2 km)
    show one tall, slow grey smoke column (`plume_height` 60 m). It is a clue for
    finding them, since hamlets stay rare.
    - The plume is a `GPUParticles3D` of 48 soft dots, 16 m wide and growing as they rise.
      Its material sets `disable_fog`, so it reads above the hazy horizon.
    - It dims at night and is in the floating-origin group (`plume_of(cell)`).
    - It stays while the hamlet is built (from 300 m the houses cannot be made out yet) until
      the fox is within `plume_near` (120 m), where the chimneys take over: it stops and its
      last smoke drifts away. There are none on Low.
- **The map** marks the hamlets you have explored with a small house icon
  (`MapScreen.hamlet_marks()`).
- **`FarmLife`** (both world scenes) populates each hamlet as it's built
  (`HamletDirector.hamlet_built` / `hamlet_freed`). Its animals are children of the hamlet's
  root, so they follow the floating origin and go with the hamlet.
  - **Penned animals** (`FarmAnimalKind`, `data/hamlets/farm/`; Quaternius *Farm Animal Pack*,
    CC0): 3–5 sheep, pigs and cows in the stable's pen.
    - They stand 4–15 s, then move to a spot of the pen.
    - The cow walks with its Walk clip. The sheep and pig models have only Idle and Jump, so
      they move in **little hops** (one per Jump clip).
    - They keep `ROOM` (1.6 m) from each other's spot and landing point.
    - Models face +Z and are turned 180°. They're scaled so the cow's head is at ≈ 1.5 m, the
      sheep's ≈ 0.9 m, the pig's ≈ 0.65 m.
  - **Chickens** (all drawn by one winged `CritterModel`; `data/hamlets/farm/chicken.tres`, a `CritterKind` for their
    look, hops and hours): 3–6 pecking within 4 m of a spot in front of a house.
    - They **scatter** in quick hops when the fox runs within 5 m or comes within 1.5 m, and
      wander back after.
    - Indoors (hidden) 20:30–6:00.
  - Same interface as the critter systems (`count`, `position_of`, `kind_of`, `is_shown`).
    The journal's tracker reads it for the new `JournalEntry.Source.FARM` and for chickens.
- **`Villagers`** (both world scenes; `data/hamlets/villagers.tres`, `VillagerSettings`): 1–3
  people per hamlet, built with it as children of its root.
  - The model is Quaternius *Animated Human* (CC0). It ships no glTF, so it was exported from
    its .blend with `bpy`; see `assets/villagers/LICENSE.md`. Each villager gets one of six
    clothing palettes.
  - **Their day** (`activity(hour, offset)`, each villager ±0.5 h): home until 6:00, the well,
    work from 7:30 (by the pen, or in front of the stable; the Working clip), the well
    12:00–14:00, work, a rest by the door from 18:00, home from 20:30.
  - "Home" means walking to the door, then hidden. They walk between spots by way of the yard
    (radial lines from the well are clear of houses).
  - **Wary:**
    - inside their 120° field of view and within 12 m they stop and watch the fox
    - within 6 m (9 m while `set_food_alert(true)`, for PR 4) they **shoo** it: the Punch clip
      at 0.6× as a shove of the arm, and `EventBus.fox_shooed(from)`, with a 4 s cooldown
    - never from behind, and not when the fox is far
- **`Shooed`** (both scenes; runs after `PlayerInput`): on `fox_shooed`, for 1.2 s the
  player's move intent is a trot straight away from the villager (`camera_relative` off),
  with a small `CameraRig.jolt()`. Then control returns.
- **Food with a risk:**
  - **The plan:** each layout ends with a **vegetable patch** and a **hens' nest**, each by a
    house on the yard side. They are appended last, so every earlier piece is unchanged. They
    are pieces without a model (`HamletPiece.scene` null).
  - **`HamletFood`** (both scenes) gives each built hamlet a **`HamletPantry`**: an `Area3D`
    on the interactable layer with one sphere per item, and the provider protocol.
    - The patch: a dug bed with 6 cabbages (`vegetables.tres`, +25 hunger).
    - The nest: 3 eggs (`eggs.tres`, +35 hunger). The chickens peck around the nest.
    - The fox's (and husky's) diet now includes eggs and vegetables.
  - **Eaten items** are kept in the world's `ChunkDeltaStore` (id `hamlet_<food>`, the item's
    chunk), so they stay eaten when the hamlet is freed and rebuilt, and in saves. They
    regrow after a day (1440 game minutes).
  - **The risk:**
    - while the fox is within 3 m of an item still there, `Villagers.set_food_alert(true)`:
      they shoo from 9 m instead of 6
    - a shoo moves the fox, and moving cancels eating without effects (`PlayerInteractState`)
    - at night (villagers indoors) or unseen, eating is safe
  - **The hint:** the first time the fox comes within 15 m of hamlet food
    (`EventBus.hamlet_food_seen`), the hint "Hamlets have food… if nobody is looking" shows.
    It is learnt by eating eggs or vegetables.
- **`HamletSounds`** (both scenes; `data/audio/hamlet_sounds.tres`): positional, on SFX.
  - **Hens about the yard:** a looped player at the well, 6:00–20:30, each hamlet starting
    at its own point of the loop; −12 dB, heard to 70 m.
  - **The rooster** once a day per hamlet when the clock crosses 6:00 (`crosses()` ignores
    jumps over half a day, such as resting or loading).
  - **A sheep, cow or pig** calling from the pen every 12–35 s by day.
  - **Hand claps** where a villager shoos the fox.
  - **The sources:**
    - The sheep is a CC0 recording (AntumDeluge, *Sheep Baa*).
    - The hens, rooster, cow, pig and claps are synthesised by `tools/farm_sounds.py`
      (stdlib, tested; the hens' loop is mixed by `tools/frog_chorus.chorus`). The other
      recordings found were CC-BY or CC-BY-SA.
- **Journal (23 animals):** sheep, pig, cow and chicken. `JournalEntry.lives_in` ("Hamlets")
  replaces the biome list on the card.
- **`PortraitStudio`** frames farm models by their bones: their skinned meshes report boxes
  far from the pose.

## 8. Environment and audio

- Day/night cycle drives sun angle, sky colours and fog; temperature reacts to time of day.
- **Implemented (Phase 9):** `DayNightCycle` (both sandboxes) reads `GameState.time_of_day()`
  at 10 Hz — the Phase 7 clock: a 24-minute day, ×10 while resting — and drives:
  - the sun (`sun_direction()`: rises in the east at 06:00, 62° at midday towards −Z, sets in
    the west at 18:00, below the horizon at night; hidden and shadowless when its energy drops),
  - a dim bluish moon (opposite the sun, no shadows),
  - colour ambient light (the environment switches to `AMBIENT_SOURCE_COLOR`) and fog colour,
  - `shaders/sky.gdshader` (replaces the environment's sky material): horizon → zenith
    gradient, sun disk and glow, moon, stars fading in at night, and `cloud_cover` for the
    weather.
  Tracks per key hour live in `data/world/day_night.tres` (`DayNightSettings`), sampled with the
  pure `DayCurve` (linear, seamless across midnight). Nights are moonlit and readable
  (ambient luminance ≥ 0.2, user choice); fog takes the horizon colour and covers 35 % of the
  sky, so the streaming edge still dissolves.
- **Morning mist (Phase 14):** `Mist` (both sandboxes; `data/world/mist.tres`,
  `MistSettings`) closes the environment's depth fog in from 90–200 m to **12–70 m** and pales
  it, from 10 Hz updates.
  - **Strength** = hour × biomes at the player × `QualityPreset.mist` (Low 0.6):
    - hour: rising from 4:30, full 5:30–8:00, gone by 9:30
    - biomes: wetland 1, valley 0.35, through the resolver's blend, so it fades in over the
      150 m border
  - It eases towards that target (0.35 per second), so a clock jump or a border fades rather
    than switching.
  - The fog distances are interpolated from the environment's own values (captured at start),
    so with no mist the fog is exactly as before.
  - The colour is mixed in by `DayNightCycle` (`mist_color`, `mist_amount` = strength × 0.6),
    so the two never fight over `fog_light_color`.
- Weather states (clear, cloudy, rain) with GPU particles; rain boosts cooling, reduces thirst.
- **Implemented (Phase 9):** `WeatherModel` (pure Markov chain, one state per game-hour slot,
  seeded per (world seed, slot) so the same time brings the same weather; never rain straight
  from a clear sky) with `data/world/weather.tres`: ≈ 15 % rain in episodes of ~4 real minutes,
  ~38 % cloudy (user choice). `Weather` (both sandboxes) eases cloud cover and rain per game
  minute (resting ×10 speeds it), wets the ground in rain and dries it slowly, publishes
  `GameState.weather` and `EventBus.weather_changed`, sets the `wetness` global uniform (terrain
  35 % darker and a little glossier, foliage 15 % darker), dims the sun under clouds
  (`DayNightCycle.sunlight_factor`, down to 45 %) and feeds the sky's `cloud_cover`,
  strengthens the `wind` global in rain, and drives one camera-following `GPUParticles3D`
  (3000 streak drops, `amount_ratio` = rain). F3 shows the weather.
  **Dry biomes (Phase 18):** the weather stays global.
  - `Weather.terrain` lets it find the current biome. In a `dry` one (the desert) `shelter`
    eases to 1, and `rain_here = rain × (1 − shelter)` drives the particles, the wind and the
    ambience; the ground dries there.
- Ambient audio layered per biome with cross-fades on biome transitions; footsteps by surface.
- **Audio buses** (`default_bus_layout.tres`): Master → Music, SFX, Ambience. `Settings.volumes`
  holds a linear 0…1 volume per bus; `Settings.set_volume(bus, linear)` applies it in dB, mutes
  at 0 and emits `volume_changed` (the settings menu and persistence arrive in Phase 10).
- **Ambience** (`AmbienceDirector` in both sandboxes, `data/audio/ambience.tres`): one looping,
  non-positional player per `AmbienceLayer` on the Ambience bus — meadow birds, forest birds,
  river, wind, night crickets and rain (CC0, OpenGameArt; long recordings cut to 40 s mono loops
  by `tools/ambience_loop.py`). Each layer's volume comes from the biome
  (`GameState.current_biome`), the daylight (inverse of the sky's stars track) and the rain
  (`Weather.rain_here`: birds and crickets drowned out, the rain layer rises), and cross-fades over
  3 s. Silent layers are stopped. The birdsong is soft and **intermittent**
  (`AmbienceLayer.spells` / `pauses`): it comes in spells of 6–20 s separated by 15–70 s of
  quiet, gated by an RNG seeded from the world seed, each spell starting at a random point of
  its loop. A low continuous wind bed sits under every biome, so the pauses are never dead
  silence. There are no visible birds yet, which is why the birdsong stays sparse.
- **Music** (Phase 20, ADR-011): `MusicDirector` in `world.tscn`, `data/audio/music.tres`
  (`MusicSettings` with `MusicTheme`s). The music is original and all rights reserved
  (`assets/audio/music/LICENSE.md`). It is composed and mastered outside the repo, to
  −19 LUFS (night −22.5).
  - **Themes:** one per biome, each with its day, dawn, dusk and night streams; a missing
    moment plays the day's. The moments by hour are dawn 5–8, day 8–18, dusk 18–21 and
    night 21–5. All nine biomes have one (a test checks every biome of the terrain).
  - **Spells:** a whole theme, then 120–300 s of silence (×0.4 with `Settings.music_frequency`
    "often"; "never" is silent). The first theme of a game comes within 20–60 s, with a 4 s
    fade-in.
  - **Changes:** if the wanted theme changes mid-play, it fades out over 6 s and the new one
    may start after 6–12 s. Changes are a biome held for 8 s (so borders don't flicker) or a
    new moment.
  - **Silence:** in the rain (`Weather.rain_here` > 0.3), while resting (`clock_scale` > 1)
    and in a biome without a theme.
  - **Title screen:** the attract world (`WorldController.music.title_mode`) plays the meadow
    day theme at once and again after 20 s.
  - The director counts the time left itself, so `advance(delta)` is testable headless.
  - **Adding a theme:** master the OGGs with the music project's `tools/master.sh`, copy them
    to `assets/audio/music/`, and add a `MusicTheme` to `music.tres`.
- **Footsteps** (`FootstepAudio` on the Animal, `data/audio/footsteps.tres`): each
  `AnimationController.footstep` plays a random clip of the surface — water when wading
  (> 2 cm), bare ground in the hills, grass elsewhere — at a higher pitch (small paws) from a pool
  of 3 positional players on the SFX bus; steps closer than 80 ms of game time are skipped.
- **Animal calls** (`AnimalVoice` on each fauna agent, `FaunaSpecies.voice` / `voice_synth` /
  `call_interval`): donkeys bray (CC0 recording), the Shiba Inu yips (`SynthSounds.yip()`, made
  in code — no fitting CC0 recording), deer/stags/horses/alpacas are quiet. An animal calls back
  when greeted, and now and then on its own only in the full-detail AI tier (the director sets
  `enabled`).
- **Interface sounds** (`UiSounds` in the sandboxes, `data/audio/ui_sounds.tres`, Kenney CC0): a
  soft pluck when a prompt appears (once per appearance), a gentle chime when a need turns
  critical and a whoosh when sniffing.

## 9. Persistence

- `SaveData` (Resource, schema version): seed, world offset + player position, needs,
  time of day, species, discovered biomes, per-chunk deltas (depleted food, befriended fauna).
- Autosave on biome change and every N minutes; manual save from pause menu.
- Migration functions keyed by schema version.
- **Implemented (Phase 10):** saves are **JSON, not resources** (loading a `.tres` can run
  embedded scripts and save files are user-editable). `SaveData` (RefCounted, `VERSION` 2, now 3):
  world seed, **absolute** player position and yaw, need values, `game_minutes` (time — and so
  the deterministic weather), `ChunkDeltaStore.to_dict()`, biome, species path and save time;
  `to_dict()` / `from_dict()` coerce JSON numbers. `SaveMigrations.migrate()` upgrades step by
  step (v1 → v2: seed/pos renamed, game time 08:00, empty deltas, the fox) and rejects files
  without a version or from a newer game; the v1 format is kept as
  `tests/fixtures/save_v1.json`. `SaveSystem` keeps the one game (user decision) in
  `user://saves/save.json`: `write()` is atomic (temp file, then replace; a temp left by a
  crash is still read), `read()` returns null with `last_error` for missing or corrupt files,
  `erase()`, `exists()`, signal `saved`. Fauna is not saved (herds are deterministic per chunk).
- **Explored area (Phase 10b, SaveData v3):** `ExploredMap` is the fog of war for the map.
  - It holds a set of 32 m cells in absolute coordinates (`data/world/exploration.tres`), plus
    up to 64 scented-water marks (a new mark within 60 m replaces an old one).
  - `reveal(absolute, radius)` adds the cells whose centre is within the radius (a disc;
    49 checks for 96 m) and bumps `revision` when something is new.
  - JSON is `{version, cell_size, cells: [x0, z0, …], water: [[x, y, z], …]}`; cells saved with
    another cell size are dropped.
  - `ExplorationTracker` (in `world.tscn`) reveals 96 m around the Animal every 0.5 s and turns
    `Sniffer.water_scented` into marks. It is disabled in the attract world.
  - `WorldController` saves the map in `SaveData.explored` and restores it.
  - `SaveMigrations.v2_to_v3` adds a blank map (fixture `tests/fixtures/save_v2.json`).
  - `migrate()` rejects a step that does not raise the version instead of looping.
- **Animal journal (Phase 15, SaveData v4):** see §7.w. `WorldController` saves
  `EncounterTracker.journal` in `SaveData.journal` and restores it; `SaveMigrations.v3_to_v4`
  adds an empty journal (fixture `tests/fixtures/save_v3.json`). The journal dict has its own
  version (2 adds the biomes visited, Phase 16b; 3 the islands; 4 the landmarks, Phase 21), so
  `SaveData` does not change for them.
- **Travel log (Phase 21, SaveData v5):** see §7.u. `WorldController` saves
  `TravelTracker.trip` in `SaveData.travel` and restores it; `SaveMigrations.v4_to_v5` adds an
  empty trip, counted from then on (fixture `tests/fixtures/save_v4.json`).
- **Den (Phase 21, SaveData v6):** see §7.s. `WorldController` saves `DenDirector.home` in
  `SaveData.den` and restores it; `SaveMigrations.v5_to_v6` adds no home.
- **Friendship (Phase 23, SaveData v7):** see §7 (Friendship). `WorldController` saves
  `FriendshipTracker.friendship` in `SaveData.friendship` and restores it, with the companion
  (`CompanionKeeper.to_dict()`) under the optional key `companion`;
  `SaveMigrations.v6_to_v7` starts every species as a stranger.
- **Map screen (Phase 10b):** `MapScreen` (built in code by `GameFlow`, layer 55, values in
  `data/ui/map.tres`) opens with the `map` action (M, remappable) or the pause menu's Map
  button, and pauses the world.
  - It closes with M or Esc (Esc does not then open the pause menu). The camera zoom inputs
    switch between 1, 2 and 4 km across.
  - `MapRenderer` draws a 256 px image centred on the player (north, −Z, up) on a
    `WorkerThreadPool` task. It uses its own `HeightSampler` and a snapshot of the explored
    cells.
    - Explored land: the biome's ground colours with a north-west hillshade from neighbouring
      heights.
    - Water: shaded by depth.
    - Unexplored cells: fog, never sampled.
    - Budget: ≤ (size + 1)² samples, on the worker only.
  - The image is kept while the explored revision, the zoom and the player's position (within
    2 px) are unchanged.
  - Markers drawn on top: the player arrow (from its yaw), the start point and the
    scented-water marks.
- **World scene** (`scenes/main/world.tscn`, root `WorldController`): the sandbox's gameplay nodes
  without the debug free-fly camera and chunk gizmo. A new game seeds the world and starts at the
  spawn meadow; a saved game (`pending_save`, set before adding the scene) restores seed, game
  time, eaten food and needs, and places the local origin at the player's chunk
  (`FloatingOrigin.start_at()`) so a game saved kilometres away resumes near the local origin.
  `AnimalSpawner` (shared with the terrain sandbox) parks the animal until the ground under it
  has collision and drops it onto the terrain (a floating animal keeps its height on water).
  **Autosave** (`data/save/autosave.tres`): on `biome_entered` if the last save is ≥ 30 s old,
  and every 300 s; `save_now()` for the pause menu; never while parked or when
  `saving_enabled` is off (the attract world behind the menu). Positions are saved absolute, so
  rebases do not matter.
- **Menus and flow** (`GameFlow`, the main scene): the **main menu** (`MainMenu`, built in code)
  sits over an **attract-mode world** — the saved game's seed or a random one, no player, its UI
  layers freed, an `AttractCamera` gliding along +X 14 m above the terrain (user choice) —
  with Continue (only when a game is saved), **New game** (a random seed, editable, digits only;
  "Start over? Your current game will be replaced." before replacing a saved game), Settings
  and Quit. In game, **Esc** opens the `PauseMenu` (`get_tree().paused`; the menu keeps running):
  Resume, Save ("Saved" note), Settings, Main menu, Quit, and the world seed. The game saves when
  going back to the menu, when quitting and on `NOTIFICATION_WM_CLOSE_REQUEST`
  (`auto_accept_quit` off). World switches are deferred and free the old world before adding
  the new one, so its floating-origin clean-up never undoes the new set-up.

### Transitions (Phase 11)
- Menu pages (main menu pages, pause, settings, map) fade in over 0.15 s with
  `MenuStyle.fade_in()`. It is a `TWEEN_PAUSE_PROCESS` tween, so it also runs while paused.
  Closing stays instant, so flows never wait on a fade.
- `ScreenFade` (layer 100 in `GameFlow`) fades to near-black over 0.3 s before a menu-driven
  world switch (new game, continue, back to the menu). The world is swapped while fully
  covered, then the fade reveals the new one.

### Settings (Phase 10)
`Settings` (autoload) persists to `user://settings.cfg` (`ConfigFile`; `save_settings()` when the
settings menu closes, `load_settings()` on start; missing or broken values keep their defaults):
quality preset, fullscreen, window size (1280×720 … 2560×1440), render scale (0.5–1,
`scaling_3d_scale`), V-Sync, field of view (50–100°), mouse sensitivity multiplier (0.2–3) and
invert Y (the `CameraRig` multiplies its tuned sensitivity and follows FOV through
`Settings.changed`), volumes per bus, and **key bindings** for the gameplay actions in
`Settings.REMAPPABLE` (debug keys stay fixed): stored by physical key, mouse button, gamepad
button or gamepad axis direction (gamepad events use device −1, any pad); `rebind()` refuses an
input already used by another action and replaces only the action's bindings of the same kind
(keyboard/mouse or gamepad), and a file without gamepad entries keeps the default pad bindings;
`InputBinding` (`scripts/util/`) names inputs (`action_text(action, gamepad)`: "W", "RT");
right-stick sensitivity (0.2–3) scales `CameraRigSettings.stick_yaw/pitch_speed` (rad/s,
quadratic response); `restore_default_bindings()` reads the project InputMap. Choice settings go
through `set_choice(setting, value)` with their lists in `Settings.CHOICES` (other values are
ignored): `music_frequency` (often / sometimes / never) and `need_effects` (normal / gentle /
off, saved under `[gameplay]`, ADR-012; `NeedsComponent.intensity` follows it through
`NeedEffects.intensity_for()`). Window and V-Sync are skipped
headless. The `SettingsMenu` (Graphics / Audio / Controls / Interface / Gameplay tabs, built in
code) opens from the
main menu and the pause menu; changes apply at once; to rebind, click the action and press a key
or mouse button (Esc cancels).
Controls shows two binding buttons per action, keyboard/mouse and gamepad. A pad capture takes
every pad event (so B can be bound rather than cancel); Esc, or Menu unless binding pause,
cancels it; a stick or trigger counts past half way. `Settings.RESERVED` (the right stick's
`camera_look_*`) cannot be taken ("Already used by Camera").
**Without a mouse (gamepad backlog item):** `ui_accept` / `ui_cancel` add the pad's A / B to
Godot's defaults (in `project.godot`). Every menu gives its first visible button the focus
(`MenuStyle.focus_first`; pause and main menu also when shown again, deferred because a
`CanvasLayer` emits `visibility_changed` before its controls count as visible); B (`ui_cancel`)
goes back a page, cancels a capture or closes; LB / RB (`MenuStyle.shoulder_step`) switch the
settings and journal tabs; settings tabs scroll to follow the focus. Godot's GUI already turns a
held stick into one focus move, but `_unhandled_input` sees a "pressed" event per stick motion,
so screens that read `ui_*` there (journal tabs and scrolling) go through `StickPress`. In the
journal, navigation wins over the `journal` action (its pad default, D-pad left, is also
"previous tab"). Note: tests share the project's `user://` folder, so a
`settings.cfg` saved by playing in the same environment is loaded when the tests start.

- **Accessibility (Phase 11):**
  - **Text size:** 100–150 % in 10 % steps (Settings → Interface). It sets
    `get_tree().root.content_scale_factor` (the project uses `canvas_items` stretch), so menus,
    HUD, prompts, toasts and the map all scale.
  - **Sprint and rest:** "Hold" (default) or "Toggle" (Settings → Controls).
    `PlayerInput.sprint_intent()` / `rest_intent()` take the key state. In toggle mode a press
    flips the action (`PlayerInput.toggle_step`); stopping turns sprint off and moving gets up
    from rest.
  - **Camera shake** on/off.
  - All persisted in `settings.cfg` (`[controls]`, `[interface]`).

## 10. Quality presets

| Setting | Low | Medium | High |
|---|---|---|---|
| Load radius (chunks) | 3 | 4 | 6 |
| Vegetation density | 40 % | 70 % | 100 % |
| Shadows | 1 cascade, 1024 | 2 cascades, 2048 | 4 cascades, 4096 |
| SSAO / glow | off | glow only | on |
| Render scale (FSR 1) | 0.75 | 1.0 | 1.0 |

## 11. Testing strategy

| Level | What | Tool |
|---|---|---|
| Unit | NeedsModel, BiomeResolver, noise determinism, chunk math, save migration | gdUnit4 |
| Scene | Player spawns and moves on flat ground, interactor picks targets, streamer loads ring | gdUnit4 scene runner |
| Determinism | Same seed → identical chunk hash | gdUnit4 |
| Performance | **Streaming** probe (headless OK): `terrain_sandbox.tscn -- --auto-travel=<m>` — build spikes > 4 ms, holes, collision gaps (`docs/notes/terrain-streaming-perf.md`). **Frame-time** probe (needs the real GPU, Phase 11): `perf_probe.tscn` flies the real `world.tscn` (attract mode, seed 12345, noon with the clock frozen, V-Sync off) 3.6 km along +X through every biome and writes one CSV row per frame (real frame time, viewport render CPU/GPU ms, draw calls, primitives, chunks built, build ms, fauna, biome) after a `# {json}` header (GPU, driver, renderer, preset, resolution); `python -m tools.perf_report run.csv` → p50/p95/p99 overall and per biome, worst frames, PASS when p95 ≤ 16.6 ms (`docs/notes/perf/`) | Godot + Python |
| Manual | Game feel, camera, visuals | Checklist in each ROADMAP phase |

### Onboarding (Phase 12)
`HintDirector` (a CanvasLayer in `world.tscn`, so the attract world drops it) teaches the first
minutes with **one short hint at a time** at the bottom centre. Texts and triggers live in
`data/ui/hints.tres`. Each hint uses the player's own inputs for the device in use
(`InputDevice.action_text`; the four moves read "WASD" or "Left Stick") and says
"Hold" or "Press" following the hold-or-toggle settings. The rules are checked 4× a second; a
hint fades in while useful and is gone for good once learnt.

| Hint | Shows when | Learnt when |
|---|---|---|
| move | 1.5 s after landing | 6 m walked |
| run | move learnt | 1.5 s above trot speed |
| sniff | thirst or hunger < 75, or after 90 s | `Sniffer.sniffed` |
| water | water scented | a DRINK interaction |
| eat | sniff learnt and hunger < 70 | an EAT interaction |
| map | water scented, or after 4 min | `EventBus.map_opened` (new) |
| rest | energy < 50 | the Rest state |

Learnt hints live in `Settings.hints` (a `HintProgress`, `[onboarding]` in `settings.cfg`), so
a new game does not teach them again. Settings → Interface → "Show hints" turns them off, and
"Teach me again" resets them.

### Builds (Phase 12)
- `export_presets.cfg` has "Windows Desktop" (`export/windows/Trailpaw.exe`) and "Linux"
  (`export/linux/Trailpaw.x86_64`).
  - x86_64, release, the game data embedded in the executable (one file each).
  - `tests/`, `addons/gdUnit4/`, `tools/` and `docs/` are left out; `export/` is git-ignored.
- The **Export builds** CI job runs on every PR and push, after the import, in parallel with
  the tests:
  1. Downloads the pinned engine's export templates (SHA-512 verified; only the Windows and
     Linux x86_64 ones are kept and cached).
  2. Exports both presets and fails on export errors.
  3. Smoke-tests the Linux build by running it headless for 600 frames (no script errors).
  4. Uploads `trailpaw-windows` and `trailpaw-linux` as artifacts (14 days).
- `application/config/version` (0.14.0) is shown in a corner of the main menu, so playtest
  reports name their build.
- The export steps live in a composite action (`.github/actions/export-builds`), shared by CI
  and by **`release.yml`**. Pushing a `v*` tag builds both platforms, zips each with the
  README, LICENSE, `CREDITS.md` and `MUSIC-LICENSE.md` (the music is all rights reserved,
  ADR-011), and publishes them as a GitHub Release.
- `icon.svg` (a paw print, `application/config/icon`) is the window and taskbar icon. The
  Windows `.exe` file keeps Godot's icon: embedding it needs rcedit (`modify_resources`), which
  the Linux CI does not have.
- Playtests follow `docs/playtests/README.md` (protocol) and `TEMPLATE.md` (notes).

## 12. Architecture Decision Records

Stored in `docs/adr/NNN-title.md`. Initial set:
- [ADR-001](adr/001-custom-chunked-terrain.md) Custom procedural chunked terrain instead of a terrain plugin.
- [ADR-002](adr/002-gdscript-first.md) GDScript first, GDExtension (C++) only after profiling.
- [ADR-003](adr/003-no-death-soft-consequences.md) No death mechanic; soft consequences for critical needs.
- [ADR-004](adr/004-floating-origin.md) Floating origin instead of a double-precision engine build.
- [ADR-005](adr/005-biome-blended-terrain.md) Biome-blended terrain height function.
- [ADR-006](adr/006-wetland-band.md) A wetland band after the river valley.
- [ADR-007](adr/007-rural-hamlets.md) Rural hamlets placed on the existing terrain.
- [ADR-008](adr/008-mountain-band.md) A mountain band after the hills, with a relief profile and snow.
- [ADR-009](adr/009-desert-and-savanna.md) Desert and savanna after the mountains: dune and mesa layers.
- [ADR-010](adr/010-lake-band.md) Alpine lakes between the hills and the mountains: islands, clear water.
- [ADR-011](adr/011-original-music.md) Original music in its own licence; the music director.
- [ADR-012](adr/012-need-effects.md) Need effects: low and empty needs limit abilities, never health.
- [ADR-013](adr/013-landmarks.md) Landmarks: one per world cell, built from the nature kit.

New ADRs start from [`000-template.md`](adr/000-template.md).
