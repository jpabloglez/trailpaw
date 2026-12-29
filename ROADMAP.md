# Trailpaw — Incremental Roadmap

Each phase ends in a **playable, testable build**. Never start a phase until the previous
one meets its exit criteria. Estimates assume part-time work (~8–10 h/week) with
Claude Code; one sprint = 2 weeks.

| Phase | Theme | Sprints | Cumulative |
|---|---|---|---|
| 0 | Project setup and tooling | 1 | 2 w |
| 1 | Placeholder movement and camera | 1 | 4 w |
| 2 | Procedural terrain chunks | 2 | 8 w |
| 3 | Distance-driven biomes | 1.5 | 11 w |
| 4 | Vegetation and props | 1.5 | 14 w |
| 5 | Quadruped character | 2 | 18 w |
| 6 | Needs system and HUD | 1 | 20 w |
| 7 | Interactions (eat, drink, cool off, rest) | 1.5 | 23 w |
| 8 | Fauna AI and social interactions | 2 | 27 w |
| 9 | Day/night, weather, audio | 1.5 | 30 w |
| 10 | Save/load, settings, menus | 1 | 32 w |
| 10b | Map and navigation (+ fauna tuning) | 1 | 34 w |
| 11 | Performance and polish | 2 | 38 w |
| 12 | Vertical slice release | 1 | 40 w |
| 13 | Biodiversity | 2 | 44 w |
| 14 | Wetlands | 2 | 48 w |
| 15 | Animal journal | 1 | 49 w |
| 15b | More animals (wolf, hedgehog, fish, squirrel, owl) | 1 | 50 w |
| 16 | Rural hamlets | 2 | 52 w |
| 16b | Distant smoke + biome atlas | 1 | 53 w |
| 17 | Mountains | 2 | 57 w |
| 18 | Desert and savanna | 2 | 61 w |
| 19 | Lakes | 2 | 63 w |
| 20 | Music | 1 | 64 w |
| 21 | Travel and discoveries | 4 | 68 w |

Milestones: **M1 "Walk the world"** (end of Phase 3), **M2 "A day in the life"**
(end of Phase 7), **M3 "Living world"** (end of Phase 10), **M4 Vertical slice** (Phase 12).

---

## Phase 0 — Project setup and tooling

- [x] Install pinned Godot 4.x stable; write version to `.godot-version`.
- [x] Create project with Forward+ renderer; set physics tick 60 Hz, window 1920×1080, stretch mode `canvas_items`.
- [x] Create folder layout from `CLAUDE.md` §3 with `.gitkeep` files.
- [x] Git + Git LFS (`.gitattributes`), `.gitignore` for `.godot/`, `*.import` cache, exports.
- [x] Install gdUnit4 in `addons/`; one smoke test passes headless.
- [x] `pip install gdtoolkit ruff pytest`; add `gdlintrc`, `requirements-dev.txt`.
- [x] Autoload stubs: `EventBus`, `GameState`, `Settings`, `SaveSystem`, `FloatingOrigin`.
- [x] Define full `InputMap` from ARCHITECTURE §4.5.
- [x] GitHub Actions: lint → headless import → tests.
- [x] `docs/adr/` with ADR-001…004 as short records.
- [x] Optional: `.claude/commands/` with custom commands (`/phase-status`, `/check` running lint + tests).

**Exit criteria:** fresh clone → `--import` clean → tests and lint green locally and in CI.

> Prompt idea: *"Read CLAUDE.md and ROADMAP.md. Execute Phase 0 task by task in plan
> mode. Stop after each task and show me the diff and the commands you ran."*

---

## Phase 1 — Placeholder movement and camera

- [x] `debug/movement_sandbox.tscn`: flat plane, ramps, steps, obstacles.
- [x] `Animal` scene: `CharacterBody3D` + box/capsule placeholder with a visible "nose".
- [x] `MovementComponent`: camera-relative input, acceleration, arc turning, walk/trot/run, jump, gravity, slope limit.
- [x] `StateMachine` component (generic, reusable by fauna later) with Idle/Locomotion/Jump/Fall.
- [x] `CameraRig`: SpringArm3D, mouse orbit with captured cursor, zoom, collision, auto-recentre.
- [x] Tunables in `data/species/placeholder.tres` (`AnimalSpecies` resource).
- [x] Debug overlay (F3): FPS, speed, state, position.

**Tests:** state transitions; speed never exceeds species max; movement is camera-relative.
**Manual check:** controls feel responsive; camera never clips into geometry.
**Exit:** you can run, jump and orbit comfortably for 5 minutes without friction.

---

## Phase 2 — Procedural terrain chunks

- [x] `HeightSampler` (pure class): layered `FastNoiseLite`, seeded, deterministic.
- [x] `ChunkGenerator`: builds mesh arrays + collision data off the main thread.
- [x] `TerrainChunk` scene: MeshInstance3D + StaticBody3D + HeightMapShape3D.
- [x] `WorldStreamer`: load/unload ring with hysteresis, nearest-first queue, main-thread budget (N chunks/frame).
- [x] Seam-free edges (shared border vertices, consistent normals).
- [x] Two LOD resolutions for far chunks.
- [x] `FloatingOrigin` rebase with absolute-position tracking in `GameState`.
- [x] `debug/terrain_sandbox.tscn` with a free-fly camera and chunk-border gizmos.

**Tests:** same seed → identical chunk hash; neighbour chunk edges match; streamer loads
exactly the expected set for a given position; rebase preserves absolute position.
**Perf:** no main-thread spike > 4 ms while running at full speed.
**Exit:** run in a straight line for 10 km with no hitches, holes or jitter.

---

## Phase 3 — Distance-driven biomes → **M1**

- [x] `BiomeDefinition` resource + 4 biomes in `data/biomes/` (meadow, forest, river valley, hills).
- [x] `BiomeResolver.weights_at()` using distance bands + boundary noise + blend width.
- [x] Biome-dependent height parameters and ground vertex colours.
- [x] Terrain shader: blends ground palettes by weight, slope-based rock tint, distance fog.
- [x] Rivers/lakes v1: water plane at sea level in low areas (river valley biome raises frequency).
- [x] `EventBus.biome_entered` + HUD toast with biome name.

**Tests:** weights sum to 1; bands appear in configured order along any direction; transitions are continuous.
**Exit (M1):** walking outwards visibly changes landscape in a smooth, pleasing way.

---

## Phase 4 — Vegetation and props

- [x] Import CC0 low-poly plants/rocks/trees; record in `assets/CREDITS.md`.
- [x] `VegetationTable` per biome (type, density, slope/height limits, scale range).
- [x] Seeded scattering on worker threads → one `MultiMeshInstance3D` per type per chunk.
- [x] Collision only for trees and large rocks (simple shapes).
- [x] Visibility ranges and dithered fade; wind sway vertex shader for grass/foliage.
- [x] Density scales with the quality preset.

**Tests:** deterministic placement; nothing placed underwater or on steep slopes beyond limits.
**Perf:** Medium preset ≥ 60 FPS on GTX 1050 in the densest biome.
**Exit:** the world looks alive and still streams without hitches.

---

## Phase 5 — Quadruped character

- [x] Choose first species (e.g. capybara or dog); create `data/species/<name>.tres`.
- [x] Source or model a rigged animal in Blender (Quaternius animated animals are a good start); export `.glb`.
- [x] Animation set: idle, walk, trot, run, jump, fall, eat, drink, lie down, sniff, swim.
- [x] `AnimationController`: `AnimationTree` state machine + `BlendSpace1D` locomotion.
- [x] Ground alignment with front/rear raycasts, smoothed pitch/roll.
- [x] Swim state when in water (float at surface, slower speed).
- [x] Footstep events from animation for later audio.

**Tests:** alignment angles clamped; swim state enters/exits at water line.
**Manual check:** no foot sliding at normal speeds; transitions look natural.
**Exit:** the animal is charming to control and look at.

---

## Phase 6 — Needs system and HUD

- [x] `NeedDefinition` resources: hunger, thirst, temperature, energy.
- [x] `NeedsModel` (pure logic) + `NeedsComponent` (4 Hz tick, modifiers from activity/biome).
- [x] Soft consequences: slowed movement, tired idle animation, visual vignette hint.
- [x] Minimal, cozy HUD: four icon meters that fade when full.

**Tests:** decay rates, clamping, modifiers, critical-threshold signals.
**Exit:** needs create gentle motivation to explore without stress.

---

## Phase 7 — Interactions → **M2**

- [x] `Interactable` component and `Interactor` (shape-cast, target scoring, prompt UI).
- [x] EAT: berry bushes, grass patches, fallen fruit with depletion/regrowth.
- [x] DRINK and COOL_OFF: water edges and shallow water.
- [x] REST: shaded spots and dens (restores energy, advances time).
- [x] `sniff` action: highlights nearby resources briefly.
- [x] Per-chunk delta storage for depleted resources.

**Tests:** interactor picks correct target; effects applied once; regrowth timing; deltas persist across chunk reload.
**Exit (M2):** a full loop — explore, get thirsty, find water, drink, eat, rest — feels good.

---

## Phase 8 — Fauna AI and social interactions

- [x] `FaunaAgent` scene reusing `StateMachine` and a slimmed `MovementComponent`.
- [x] Behaviours: Wander, Graze, Flee, Approach, Follow, Rest; steering on terrain.
- [x] Species temperaments (shy/curious/friendly) in data.
- [x] `FaunaDirector`: spawn from biome tables per chunk, global cap, AI LOD by distance.
- [x] SOCIAL interaction: greet/sniff, play; friendly animals may follow for a while.
- [x] 3–4 species using CC0 models (birds, deer, ducks, other capybaras…).

**Tests:** FSM transitions; spawn caps; despawn with chunk; follow ends correctly.
**Perf:** AI ≤ 1.5 ms/frame with max population.
**Exit:** meeting animals feels like a highlight of the walk.

---

## Phase 9 — Day/night, weather and audio

- [x] Day/night cycle (sun, sky, fog colours, ambient light).
- [x] Weather state machine: clear, cloudy, rain (GPU particles, wet ground tint).
- [x] Temperature affected by time and weather.
- [x] Biome ambience with cross-fades, footsteps by surface, animal sounds, UI sounds.
- [x] Audio buses: Master, Music, SFX, Ambience.

**Exit:** a full in-game day is atmospheric and varied.

---

## Phase 10 — Save/load, settings and menus → **M3**

- [x] `SaveData` resource with schema version and migrations (JSON, see ARCHITECTURE §9).
- [x] Autosave (biome change + interval) and manual save.
- [x] Main menu (new game with seed, continue, settings, quit), pause menu.
- [x] Settings: quality presets, resolution/render scale, V-Sync, FOV, mouse sensitivity, invert Y, volumes, key remapping.

**Tests:** round-trip save/load equality; migration from v1 fixture; settings persist.
**Exit (M3):** you can quit anywhere and continue exactly where you were.

---

## Phase 10b — Map and navigation (+ fauna tuning)

Added after the M2 and Phase 8 playtests: the spawn meadow has no water (the nearest lake is
≈ 770 m away with seed 12345), and the animals felt skittish and sparse.

- [x] Long-range water scent: sniffing points a trail of sparkles towards water up to 1.5 km away.
- [x] Explored area remembered in the save (SaveData v3, fog of war).
- [x] Map screen (M): explored terrain, water, the player and scented water.
- [x] Fauna tuning: only running scares shy animals; bigger herds; more animals per biome.

**Tests:** scent finds the spawn lake; migration from v2 fixture; map fog; shy animals ignore a trot.
**Exit:** you can find water from the start without knowing the map, and get back to places you
have seen.

---

## Phase 11 — Performance and polish

- [x] `tools/perf_probe`: scripted path through all biomes, logs frame times; Python report (p50/p95/p99).
- [ ] Profile with Godot's profiler; fix top offenders; consider GDExtension (C++) for chunk generation only if it is still the bottleneck.
- [x] Procedural foot IK, head-look at interesting objects.
- [x] Juice: dust puffs, water splashes, camera shake on landing (subtle), UI transitions.
- [x] Accessibility: text size, colour-blind-safe meters, hold-vs-toggle options. *(Colour-blind palette left out by user decision: the need icons already differ in shape.)*

**Exit:** p95 frame time ≤ 16.6 ms on Medium on the target PC.

---

## Phase 12 — Vertical slice release → **M4**

- [x] Export presets for Windows and Linux; CI export job producing artifacts.
- [x] Onboarding: first 5 minutes teach movement, sniff, drink and eat without text walls.
- [ ] Playtest with 3–5 people; collect feedback in `docs/playtests/`.
- [x] README with build instructions, credits and licences.

**Exit:** a stranger can download, play 30 minutes and want to keep going.

---

## Phase 13 — Biodiversity

Post-slice, from the playtests: birdsong with no birds in sight, and herds seen as 1–2 isolated
animals. Small animals are made in code (low-poly, procedural animation) and the fox can chase
them playfully; nothing is hunted.

- [x] Herd cohesion: herds spawn whole, wander around their centre and flee together.
- [x] Critter layer (light simulation + MultiMesh) and rabbits.
- [x] Birds: flocks that perch, fly and scatter; birdsong follows the birds nearby.
- [x] Ducks on lakes and rivers.
- [x] Butterflies by day, fireflies at night.

**Tests:** herds stay within their leash; critters deterministic per chunk, on the ground or
the water, flee from a running fox; birdsong silent with no birds; critter simulation ≤ 1 ms.
**Exit:** the world feels alive: you see the animals you hear, and chasing them is fun.

---

## Phase 14 — Wetlands

A water biome (user decision: wetlands, after the river valley; ADR-006).

- [x] The wetland band: shallow pools, channels and islets; every biome list knows it.
- [x] Reeds, cattails and water lilies (aquatic placement).
- [x] Frogs (banks, diving in) and the frog chorus at night (CC0 audio).
- [x] Herons and dragonflies.
- [x] Morning mist over the wetland.

**Tests:** wetland water coverage and depth; band order with five biomes; old saves land
safely; aquatic plants only at their depths; frogs dive and return; mist only at dawn there.
**Exit:** the wetland feels like its own place, and the most alive one for water.

---

## Phase 15 — Animal journal

A reason to explore: meet every animal of the world (user decisions: an encounter is seeing it
up close; a card shows the figure, name, biomes and a short line; a discreet "New!" card; a
journal modal like the map). Rural villages follow as Phase 16.

- [x] Record the animals the fox sees (encounters, journal, SaveData v4).
- [x] Portraits and the new-animal card.
- [x] The journal screen (J).

**Tests:** every animal has one entry; met only close, on screen and long enough, and only
once; old saves load with an empty journal; the card queues and never pauses; the screen
pauses and shows silhouettes for animals not met.
**Exit:** the journal makes the user want to explore and meet every animal.

---

## Phase 15b — More animals

The journal grows from 14 to 19 animals (user decision): the wolf from the Quaternius pack,
and four small animals built in code. Farm animals wait for the villages (Phase 16).

- [x] The wolf (forest and hills, shy, rare).
- [x] Hedgehogs at night and leaping fish.
- [x] Squirrels and owls in the trees.

**Tests:** every new animal has its journal entry; night animals only at night; fish hidden
except while leaping; tree dwellers spawn by trees, climb or fly off when scared.
**Exit:** the world feels busier, by day and especially at night.

---

## Phase 16 — Rural hamlets

Sparse hamlets to watch from a distance and visit carefully (user decisions: cautious villagers
who shoo the fox when it comes close; rare hamlets on flat, dry meadow or hills ground; food
with a risk). ADR-007.

- [x] Hamlets: placement, clearings, buildings, night windows, smoke, map icon.
- [x] Farm animals (sheep, pigs, cows) and chickens.
- [x] Villagers with daily routines, who shoo the fox.
- [x] Eggs and vegetables: food with a risk.
- [x] Sounds of the hamlets.

**Tests:** deterministic, flat and dry placement; clearings only near hamlets; animals stay in
their pen; routines follow the hour; shooing by distance and field of view; food regrows and
persists.
**Exit:** hamlets feel like quiet, inhabited places worth watching and visiting carefully.

---

## Phase 16b — Distant smoke and biome atlas

Hamlets stay rare and scattered (no guaranteed hamlet near the start), but their smoke can be
seen from afar; the journal also records the biomes visited. Mountains follow as Phase 17.

- [x] Far smoke plumes: hamlets within 1.2 km show a tall smoke column above the horizon.
- [x] Biome atlas: a Biomes tab in the journal, with a "New biome" card and the area explored.

**Tests:** plumes appear within the radius, hand over to the chimneys and are off on Low;
biome visits are recorded once, saved and loaded.
**Exit:** a column of smoke can lead the player to a hamlet; the journal shows where they've
been.

---

## Phase 17 — Mountains

A 1.2 km mountain band after the hills: snowy peaks with passes always crossable, cool air but
cold on the snow, and mountain animals (user decisions; ADR-008).

- [x] The mountain band: relief profile, snow line, pines and rocks, alpacas and deer.
- [x] Cold on the snow: a two-sided temperature, a frosty vignette.
- [x] Marmots that whistle and hide in their burrows.
- [x] A golden eagle soaring over the peaks.
- [x] The ibex (built in code with bpy), at home on the cliffs.

**Tests:** peaks above the snow line, passes crossable on a slope-limited grid, gentle edges,
plants below the snow; cold only on snow; each animal's behaviour, and the journal covers it.
**Exit:** the mountains feel high, cold at the top and alive, and are always crossable.

---

## Phase 18 — Desert and savanna

After the mountains: a desert of dunes and mesas, then a savanna back to the meadow (user
decisions; ADR-009). A gentle challenge: heat, thirst and cold nights, with rare oases.

- [x] The desert and savanna bands: dune and mesa layers, cacti and acacias.
- [x] Oases in the desert: pools ringed with palms.
- [x] Desert heat and thirst; cold desert nights; no rain over the desert.
- [x] Lizards and desert hares.
- [x] Vultures.
- [x] Zebras on the savanna.
- [x] The fennec (built in code with bpy).

**Tests:** dunes rise and fall across the wind; mesas flat-topped and high; the bands always
crossable; oases only in the desert, with water; heat and thirst only there; each animal's
behaviour, and the journal covers it.
**Exit:** the desert is beautiful and a gentle challenge, the savanna its own place, and both
alive.

---

## Phase 19 — Lakes

An alpine lake district between the hills and the mountains (user decisions; ADR-010): large,
clear turquoise lakes with beaches, wooded islands and shallow lagoons, and islands worth
swimming to.

- [x] The lake band: the island layer and clear water per chunk.
- [x] Island treasures: an ancient tree, rare flowers, an otter den.
- [x] Otters.
- [x] Beavers and their lodges.
- [x] Swans.

**Tests:** mostly deep water with islands on every seed; the band crossable by swimming;
only the lakes have clear water; treasures only on true islands; each animal's behaviour, and
the journal covers it.
**Exit:** the lakes look clear and inviting with the peaks behind them, swimming to an island
pays off, and the shores are alive.

---

## Phase 20 — Music

Original ambient music (composed in SuperCollider outside the repo; ADR-011), in spells
between silences, by biome and moment of the day.

- [x] The music director, the frequency setting and the meadow theme (also the title theme).
- [x] Themes for the other biomes: forest, river valley, wetland, hills, lakes, mountains,
      desert, savanna. Each is its OGGs and a `MusicTheme` line in `data/audio/music.tres`.

**Tests:** spells, fades on a change of biome or moment, settled biomes, silence in the rain
and while resting, the frequency setting, the title screen.
**Exit:** the music accompanies without tiring: it comes, it goes, and it is welcome.

---

## Phase 21 — Travel and discoveries

The world is endless and changes with distance, but there are few reasons to head somewhere in
particular. This phase gives the walk a direction and a memory: a travel log, landmarks seen
from afar, hints on the map, lookouts, finds and a den. Details, data and tests for each task
are in [docs/notes/next-features.md](docs/notes/next-features.md) (group A); one PR per task,
in this order.

- [x] Travel log: a Travel tab in the journal (distance by walking/running/swimming, farthest
      from the start, days, biomes, animals, treasures) and milestone cards (SaveData v5).
- [x] Landmarks: a deterministic `LandmarkPlan` per world cell, one or two kinds per biome,
      visible from afar, a card and a journal entry when reached (needs an ADR).
  - [x] Placement, eight kinds built from the nature kit, journal, card and map (ADR-013).
  - [x] Seen from afar: hazy silhouettes past the fog, 1.1–1.6 km, a steam column for hot springs.
- [x] Hints on the map: undiscovered landmarks as soft "?" circles from far sight, hamlets and
      sniffing; the circle shrinks as you approach.
- [x] Lookouts: resting on a high point clears the map fog around it and hints at landmarks.
- [x] Finds: collectibles by biome, some rare (dawn, after rain, near water), and a Finds page.
- [x] The den: a chosen home that restores and saves, displays finds, with an optional compass.

**Tests:** travel distance ignores teleports and fires each milestone once; landmark placement
is deterministic, sparse and on valid ground; hints and lookouts reveal once; finds respect
their conditions; every new record survives save/load and migration.
**Exit:** a player always has somewhere they want to go next, and the journal remembers the
trip.

---

## Phase 22 — Animal routines

Most biomes already have animals of their own (B1 in
[docs/notes/next-features.md](docs/notes/next-features.md)); what they lack are routines that
make them feel like they live there. One PR per task, in this order.

- [x] Young with their mothers: some herds bring 1–2 young, smaller, at their mother's side.
- [x] Drinking at dusk: herds near water walk to the shore, drink and go back.
- [x] Day and night: daytime herds sleep at night, closer together; running wakes them.
- [x] (Optional) Gaps: a procedural critter for the thinnest biomes (wetland turtles, a
      kingfisher).

**Tests:** young spawn with their herd and keep to their mother; herds go to water only at
dusk and only when it is near; herds sleep only at night and wake on a running fox.
**Exit:** watching a herd for a minute shows a family going about its day.

---

## Phase 23 — Friendship and a companion

The animals remember how you treat them: a species you greet and play with comes to trust you,
and one of its animals can travel with you (B2 in
[docs/notes/next-features.md](docs/notes/next-features.md); design and tests in
[docs/notes/phase-23-friendship.md](docs/notes/phase-23-friendship.md)). One PR per task, in
this order.

- [x] Trust per species: earned by greeting and playing, saved (SaveData v7, ADR-014), shown as
      hearts in the journal, with a card for each tier.
- [x] Trusted animals come closer: they flee later, and friends do not flee from the fox at all.
- [x] A companion: invite a friend, it keeps up with you, until you say goodbye.
- [x] The companion is saved with the game.
- [x] (Optional) Life together: it plays, answers a sniff and looks towards things nearby; a
      heart on the map shows where it waits.

**Tests:** trust is capped per day, never drops and survives save/load and migration; friends
do not flee; the companion outlives its chunk, keeps up and never doubles.
**Exit:** a player has a favourite animal and can cross a biome with a companion without losing
it.

---

## Phase 24 — Living flora

Plants answer the fox: food in every biome, grass that parts, fuller plants (B3 in
[docs/notes/next-features.md](docs/notes/next-features.md); design and tests in
[docs/notes/phase-24-living-flora.md](docs/notes/phase-24-living-flora.md)). One PR per task, in
this order.

- [x] Food in every biome: desert, savanna, hills, lakes and mountains had none.
- [x] Grass bends around the fox and nearby animals.
- [ ] ~~Tall grass to hide in~~: built and dropped, its look did not convince.
- [x] Fuller plants in the meadow: trees with leaves and bark, bushes, rocks, grass and flowers
      from Quaternius' MegaKit, with lighter trees far away.
- [x] Meadow in groups: open ground, grass clumps and flowers in drifts, rings, ribbons, spirals
      and fields; small plants grow in one by one with distance, in every biome.
- [ ] (Optional) Small answers: bushes shake, seeds fly.

**Exit:** a hungry fox finds food in any biome, and the meadow's plants look alive up close.

---

## Phase 25 — Animal looks

The animals built from overlapping balls get one continuous skin and moving limbs, up to the
standard of the pack models. The big animals keep their Quaternius models. The user judges the
look and the movement after the first task, before the rest.

- [x] Zebra from the horse (striped coat, grazes), rabbit and desert hare with a single skin,
      hopping legs, and ears that lie back.
- [x] Small mammals: marmot, hedgehog, squirrel, otter, beaver.
- [x] Birds: songbird, eagle and vulture of their own, owl, kingfisher, heron, duck, swan, hen.
- [x] Water and insects: frog, turtle, lizard, fish, butterfly, dragonfly, firefly.

**Exit:** every small animal is recognised by its silhouette and moves its limbs, within the
frame budget.

---

## Gamepad support (backlog item)

Play and use every menu with a gamepad (Xbox-style names; Godot's SDL mapping covers other pads).

- [x] Default pad bindings, right-stick camera with its own sensitivity, rebinding per kind of
      device, pad bindings saved.
- [x] Menu navigation: focus, B to go back or close, LB / RB for tabs, journal scrolling.
- [x] Prompts and hints name the inputs of the device in use (`InputDevice`).
- [x] Gamepad column in Settings → Controls to rebind pad inputs.

**Tests:** default bindings, stick look, rebinding and persistence, menu focus and B / LB / RB,
device switching, pad capture.
**Exit (needs a real pad):** the game can be played start to finish without touching the
keyboard or mouse, and the camera and stick feel comfortable.

---

## Need effects (backlog item)

Needs that run low or empty change what the animal can do, each in its own way, without ever
taking away control (ADR-012, extends ADR-003).

- [x] Tiers (normal / low / empty) and per-need effects as data (`NeedEffect`,
      `NeedEffectTable`), combined by the pure `NeedEffects`.
- [x] Abilities: sprint bursts / no sprint, jump height and speed per need; a blocked action
      pulses its meter with a soft sound (replaces `critical_speed_factor`).
- [x] Drains between needs (capped) and the nose helping with the remedy.
- [x] Body language and audio: pant, growl, tired, shiver; first-time hints.
- [x] Setting Off / Gentle / Normal (Settings → Gameplay) and the feeling-well bonus; the
      balancing pass waits for the playtest.

**Tests:** tiers and hysteresis, effect validation, combination rules, cap, intensity modes,
sprint bursts, blocked feedback, drains between needs.
**Exit (playtest):** low needs are felt and understood from the animal itself, the remedy is
always close, and the game never feels punishing.

---

## Backlog (post-slice ideas)

More species selectable at start · seasons · photo mode · collectible
discoveries journal · companion system · more biomes (wetlands, coast, snow) · Steam Deck profile.

