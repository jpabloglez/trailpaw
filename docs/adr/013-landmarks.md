# ADR-013: Landmarks, one per world cell, built from the nature kit

- **Status:** Accepted
- **Date:** 2026-12-13

## Context
Phase 21 (travel and discoveries) wants places worth a detour: rare, memorable, one or two
kinds per biome, found once and remembered in the journal and on the map. Later tasks show
them from afar and hint at them on the map, so they must be known before they are built.

The game already has two kinds of placed features:
- **Hamlets** (ADR-007): `HamletPlan`, one per cell, built by `HamletDirector`.
- **Island treasures** (Phase 19): `IslandPlan`, one per cell on a true island of the lakes,
  built by `IslandDirector` and recorded in the journal.

Both are pure, cached per (seed, cell) and thread-safe, so the chunk workers can clear
vegetation round them. Landmarks follow the same pattern.

The user left the choice of kinds and looks open ("continue with the next task"). The nature
kit (Kenney, CC0) has rocks, logs, mushrooms and trees but no buildings or monuments; no new
asset pack is added.

## Decision
- **One landmark per world cell** of 1400 m (`data/world/landmarks.tres`), with chance 0.8.
  - **`LandmarkPlan`** tries 16 random spots in the cell. A spot fits when:
    - its dominant biome has kinds;
    - the ground and 8 points on its footprint's edge are 1.5 m above the water;
    - the ground rises or falls at most 3 m across the footprint;
    - no hamlet is within the footprint + 120 m.
  - The first spot that fits gets one of its biome's kinds, at random.
  - Same pattern as the islands: a mutex-guarded cache per (seed, cell), `near()`,
    `circles_in()` for the `VegetationScatterer` (no tall plant within the footprint), and
    `is_cached()` so the director works out at most one new cell per lookup.
  - Landmarks are part of `TerrainSettings` (`landmarks`), like hamlets and islands.
- **Eight kinds** (`data/landmarks/*.tres`, `LandmarkKind`), one per land biome:

  | Kind | Biome | Built from |
  |---|---|---|
  | A ring of standing stones | meadow | 7 `rock_largeA` slabs stretched upright (≈ 4 m) round a fallen one |
  | A great pine | forest | `tree_pineTallA` ×20 (≈ 30 m), shade 9 m |
  | A fallen giant | river valley | `log_large` 22 × 2 m, mushroom groups along it |
  | A heron rookery | wetland | 4 bare trunks (9–11 m) with stick nests; may stand in the shallows |
  | A granite tor | hills | 3 stacked `rock_largeC` boulders, each a box the fox can climb |
  | A hot spring | mountains | a warm turquoise pool ringed by rocks, steaming; restful as a den |
  | A stone arch | desert | two `rock_largeA` pillars stretched upright (≈ 7 m) bridged by a `rock_largeC` |
  | A great acacia | savanna | `tree_plateau` ×17, shade 12 m |

  - The lakes have none: their island treasures play that part.
  - Rookeries may stand down to 0.8 m under the water (`shallows`). Without it, the wetland
    is too wet and only 4–9 fitted per 576 cells; with it, 38–60.
  - Pieces use the chunks' own meshes when the streamer has them (same colours as their kin),
    else the vegetation type's scene. Colliders are simple boxes and cylinders.
- **`LandmarkDirector`** builds landmarks within 600 m and frees them beyond 700 m.
  - Within a kind's `discover_radius` (10–15 m) it emits `EventBus.landmark_reached`.
  - It answers `is_shaded` (great trees) and `is_cosy` (hot springs) through the existing
    shade and cosy groups.
- **The journal** (`AnimalJournal`, format version 4) records landmarks like island treasures:
  key, kind id, time and place. `EncounterTracker` turns the first reach into
  `EventBus.landmark_discovered`.
  - The discovery card shows "Landmark!" with the kind's colour.
  - The map draws a diamond in that colour.
  - The Travel tab counts them.
  - `SaveData` stays v5: the journal has its own version.
- **Results** (seeds 12345, 777, 2024; 576 cells, ±16.8 km):
  - 441–466 landmarks, every kind on every seed;
  - ≈ 0.23 ms per cell to work out (slowest 2.2 ms), on a chunk worker or once a second on
    the main thread at most.

## Consequences
- Vegetation changes within the footprints (no trees, bushes or rocks there). The terrain
  itself does not change, so saved games and golden heights are unaffected.
- Landmarks along a ring of the same distance share a kind, because biomes are bands of
  distance. Walking outwards meets a new kind every band; a second kind per biome can be
  added later with one `.tres` each.
- Nothing shows landmarks from afar yet; the next PR adds far silhouettes, then the map
  hints (Phase 21).
- **Looks were checked in captures** (WSLg, Forward+, seed 12345, one per kind). Stretching a
  rock upright keeps its mossy top on top; standing it on its side showed the moss as a green
  face. The steam uses a soft radial puff, not bare quads. The fallen giant still reads a bit
  like a long bench from above; to review in a playtest.
