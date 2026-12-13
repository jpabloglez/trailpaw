# Next features: options to grow Trailpaw

A menu of ideas to build gradually after Phase 20, grouped by what they add to the game. Each
item says what the player gets, how it could fit the systems that already exist, what it
changes in the save, how to test it and a rough size (S ≈ one PR, M ≈ 2–3 PRs, L ≈ a phase).
Group A is scheduled as **Phase 21 — Travel and discoveries** in [ROADMAP.md](../../ROADMAP.md);
the rest are candidates, to be picked one at a time.

Ground rules that apply to everything below: no death and soft consequences (ADR-003), no
timers or pressure, deterministic generation from the world seed, tunables in `data/*.tres`,
saves as plain JSON with a migration (`SaveMigrations`), and the map/journal/cards as the
places where progress shows.

What exists today and is reused a lot: the map with fog of war and markers (start, sniffed
water, hamlets), the journal (Animals and Biomes tabs, `AnimalJournal`), the discovery card
(`DiscoveryCard`: new animal, new biome, island treasure), hamlet smoke seen from 1.2 km, the
sniff trail of sparkles (`WaterScent`, `Sniffer`), deterministic site plans per world cell
(`HamletPlan`, `IslandPlan`) and the hint director.

---

## A. Exploration with goals (Phase 21)

The world is endless and changes with distance, but there are few reasons to head somewhere in
particular. These give the walk a direction and a memory.

### A1. Travel log (S)

- **Player:** a *Travel* tab in the journal: distance travelled (walking, running, swimming),
  the farthest point from the start, days lived, biomes visited, animals met, treasures found.
  Gentle milestone cards at 1, 2, 5, 10, 20, 50 km travelled and when a new "farthest" band is
  reached ("Farther than ever: 3.2 km from home").
- **Fit:** a `TravelLog` (pure, `RefCounted`) fed by the player's absolute horizontal position
  each physics tick; steps longer than a cap (teleports, loading, respawn) are ignored. Days
  come from `GameState.game_minutes`. Milestones go through `EventBus` to `DiscoveryCard`.
- **Data:** `data/journal/travel.tres` (milestones, step cap, card texts).
- **Save:** v5 adds `travel` (distances by mode, farthest, milestones reached); a v4 save starts
  at zero.
- **Tests:** distance adds up along a path, teleports are not counted, modes are split, each
  milestone fires once, save round-trip and v4 → v5 migration, the tab shows the numbers.

### A2. Landmarks (M)

- **Player:** rare, memorable places worth a detour, one or two kinds per biome: a giant old
  tree (forest), a waterfall (river valley), a stone circle (meadow, hills), a hot spring
  (mountains, comfort refill), an oasis with palms (desert), a huge baobab (savanna), a heron
  rookery (wetland), a sunken boat (lakes). Each is visible from far away (a silhouette above
  the trees, like the hamlet smoke), and reaching it gives a card and a journal entry.
- **Fit:** a `LandmarkPlan` like `HamletPlan`/`IslandPlan`: per world cell (≈ 1.5–2 km),
  seeded by (seed, cell), it may hold one landmark at a suitable site of the cell's biome;
  thread-safe cache; vegetation cleared around it. Kinds are `LandmarkKind` resources
  (`data/landmarks/*.tres`: biome, model/procedural mesh, far-sight height, reward). Placement
  must avoid hamlets and islands. A far impostor (one `MultiMesh` or billboard per kind) shows
  landmarks within ~1.5 km, handing over to the real scene when the chunk is near.
- **Save:** found landmarks by key (cell), like island treasures in `AnimalJournal`.
- **Tests:** deterministic per seed, at most one per cell, never in water/hamlets, each biome
  has its kinds, density in range over many seeds, found once, saved and loaded.
- **Open:** models (Quaternius/Kenney CC0 vs. procedural meshes); whether landmarks give a
  small gameplay perk (hot spring warms, oasis water) or are purely for the journal.

### A3. Hints on the map (S–M, after A2)

- **Player:** undiscovered landmarks appear on the map as a soft "?" circle (not an exact
  point) once the player has a clue: seeing its silhouette, visiting a hamlet ("the villagers
  talk about a waterfall to the north"), or sniffing (a long sniff picks up an unusual scent).
  The circle shrinks as the player gets closer; it becomes a proper icon when found.
- **Fit:** `MapScreen._draw_markers` gains landmark markers (found and hinted); a
  `LandmarkHints` store fed by three sources: far-sight (impostor visible on screen), hamlets
  (each reveals the nearest one or two landmarks not yet known), sniff (extends `Sniffer` with
  a landmark scent beyond water). Hint texts in `data/ui/hints.tres`.
- **Save:** hinted landmark keys with their hint radius.
- **Tests:** each source adds a hint once; radius shrinks with distance; found replaces hint;
  the map draws them; save round-trip.

### A4. Lookouts (S–M)

- **Player:** climbing a high point (a peak in the hills or mountains, a tall rock) and
  resting there for a moment clears the fog of the map in a wide circle, and reveals hints of
  landmarks in view.
- **Fit:** lookout sites are local height maxima chosen per cell (pure, from `HeightSampler`);
  a small cairn marks them. `ExploredMap` gets a `reveal_circle(centre, radius)`. Uses the
  existing rest state as the "look around" moment.
- **Save:** lookouts used (keys); the revealed fog is already saved by `ExploredMap`.
- **Tests:** sites are maxima and deterministic; reveal marks the circle explored; hints added
  for landmarks within the radius; only once per lookout.

### A5. Finds (M)

- **Player:** small collectibles scattered by biome: feathers, shells, pine cones, flowers,
  antlers, fossils, desert roses. A *Finds* page in the journal, one row per biome, with
  silhouettes for the ones not found yet. Some are rare (dawn only, after rain, near water).
- **Fit:** a new vegetation-like drop type in `VegetationScatterer` with very low density, or
  a per-chunk pass seeded per (seed, chunk); `Interactor` picks them up (E); `ChunkDeltaStore`
  keeps picked ones gone. Kinds as `FindKind` resources in `data/finds/`.
- **Save:** finds collected (kind → count, first time).
- **Tests:** placement deterministic, conditions (time, weather) respected, pick-up recorded
  once per item, the page lists them, save round-trip.

### A6. The den (M)

- **Player:** choose a den (a hollow under roots or rocks) as home. Resting there restores
  energy faster and saves the game; finds are displayed around it; a faint compass arrow on
  the HUD points home when it is far (can be turned off).
- **Fit:** den sites from the same per-cell plans (a few candidates near the start, more far
  away); a `Den` interactable; the HUD arrow reads the den's absolute position; map marker.
- **Save:** the chosen den (absolute position), finds placed.
- **Tests:** only one den at a time, rest bonus applied, the arrow points right after origin
  shifts, save round-trip.

---

## B. A livelier world

### B1. Fauna per biome (M–L)

- **Player:** each biome gets one or two species of its own (fennec in the desert, marmot in
  the mountains, heron in the wetland, owl at night) and richer routines: drinking at water at
  dusk, young following mothers, nocturnal animals.
- **Fit:** new `Species` resources and fauna scenes; routines as new states in the fauna AI;
  journal entries come for free. Limited by CC0 animated models: check Quaternius packs first,
  otherwise simple procedural/low-poly ones.
- **Tests:** spawn by biome and time, routines trigger at their hours, journal entries.

### B2. Friendship and a companion (L)

- **Player:** greeting and playing with a species raises its trust; trusted animals let you
  get closer, and one can follow you for a while as a companion.
- **Fit:** a `Friendship` store per species; trust changes flee distances; a follow state.
- **Save:** trust per species, current companion.

### B3. Interactive flora (M)

- **Player:** berry bushes that are emptied and grow back, edible plants per biome, tall grass
  that bends as you pass and where you can hide.
- **Fit:** regrowth in `ChunkDeltaStore` (time-stamped deltas), grass bending in the
  vegetation shader (player position uniform), new food kinds in `data/`.

### B4. Seasons (L)

- **Player:** a slow cycle of seasons: palette changes, snow in winter in the north bands,
  migrations, food that changes with the season.
- **Fit:** `GameState` season from game days; biome palettes per season; weather tables per
  season. Large: touches terrain, vegetation, weather, fauna and needs. Needs an ADR.

---

## C. The fox and how it feels

### C1. Mousing pounce (M)

- **Player:** the fox's signature arched jump: you hear a mouse rustling under grass or snow,
  stand still, listen (a sound cue gets clearer as you face it) and pounce. A catch is food;
  a miss is fine. A playful way to eat that rewards skill.
- **Fit:** a `PounceState` in the player state machine, hidden "mouse spots" from a seeded
  per-chunk pass, spatial audio cue, `Interactor`-free (the jump itself catches).
- **Tests:** spots deterministic, the cue strengthens when aimed, landing on the spot catches,
  hunger refills.

### C2. Photo mode (S–M)

- **Player:** a free camera with a few filters; pictures saved to the user folder and shown
  in the journal.
- **Fit:** pause the world, detach the camera, hide the HUD; save PNGs under `user://photos`.

### C3. Wider sniff (S)

- **Player:** the sniff trail also points to animals not yet in the journal, to finds and to
  hinted landmarks, not only to water and food.
- **Fit:** extend `Sniffer`/`WaterScent` with targets by kind; shares work with A3.

---

## D. Validation and reach

### D1. Playtest (Phase 12, open)

3–5 people, with `docs/playtests/TEMPLATE.md`. Balancing of need effects and the new music
waits for it. Best done before or alongside Phase 21, with the same build.

### D2. Performance profiling (Phase 11, open)

Profile with Godot's profiler on the target GPU, fix the top offenders; GDExtension only if
chunk generation is still the bottleneck.

### D3. Distribution

itch.io with butler from CI (needs a page and an API key as a repository secret); a Steam
Deck input/graphics profile; Steam later (Steamworks account and fee are the owner's steps;
needs an ADR for GodotSteam).
