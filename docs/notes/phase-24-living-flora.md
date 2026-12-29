# Phase 24 plan: living flora

Status: **approved on 2026-12-27.** It develops B3 of
[next-features.md](next-features.md); progress will be in [ROADMAP.md](../../ROADMAP.md).

**Goal:** plants answer the fox. Grass parts as it passes, tall grass hides it, and every biome
has something of its own to eat.

**Exit:** a hungry fox finds food in any biome, and a player crosses tall grass on purpose to get
close to a herd.

## What exists and what is missing

| Today | Gap |
|---|---|
| Berries, apples and mushrooms are emptied, grow back after 3–5 game hours and are saved (`ChunkDeltaStore`) | Nothing to build: this part of B3 is done |
| Plant food in forest, meadow, river valley and wetland | **Desert, savanna, hills, lakes and mountains have none the fox can eat** |
| `foliage.gdshader` sways plants with the wind | Plants ignore the fox and the animals |
| The tallest meadow grass is about 0.5 m, evenly mixed | No tall patches to hide in |
| `FaunaPerception` knows distance and speed | It does not know whether the fox is hidden |

## Tasks (one PR each, in this order)

### 1. Food in every biome (M)

One food per biome that has none, built from the existing `VegetationType` + `VegetationDrop`:

| Biome | Food | Kind in the diet | Notes |
|---|---|---|---|
| Desert | Prickly pears | `fruit` | Also a little water, like the apple |
| Savanna | Marula fruit under some plateau trees | `fruit` | On the ground, seen from afar by its tree |
| Hills | Blackberries | `berries` | Bush, dark clusters |
| Lakes | Cloudberries near the shore | `berries` | Low bush, amber clusters |
| Mountains | Bilberries below the snow line | `berries` | Low bush, blue clusters |

- As built: the desert has its own prickly pear plant instead of fruit on the tall cactus, whose
  tops are out of the fox's reach. New plants are numbered after the old ones
  (`VegetationType.added_round`), so nothing moves in saved worlds.
- New plant and interaction `.tres` files and entries in the five biomes. The diet does not
  change, so sniffing (Q) finds them already.
- Density: food within a few minutes' trot, scarcer than in the meadow. First guess, to balance.
- **Tests:** every biome has a plant the fox can eat; over many seeds there is food within a set
  distance on land; eaten food grows back; existing saves load.

### 2. Grass bends (S–M)

- A global shader uniform with the positions of the fox and up to three nearby animals (the
  companion first), updated once per frame. Plants with `sway` lean away within about 1 m and
  come back up behind.
- Trees do not bend: a per-type `bend` value, 0 by default.
- Must be right after origin shifts. In Low quality only the fox bends the grass.
- As built: one uniform per animal (`bender_0`…`bender_3`), since a global shader uniform cannot
  be an array. Plants come back up as the animal leaves, without a trail behind it. On WSL
  (Compatibility renderer, 1080p, 9 meadow chunks at High density) the difference was about
  0.03 ms, within the noise; Forward+ on Windows is still to be measured.
- **Tests:** the nearest animals are chosen, the uniform follows an origin shift, only grass-like
  types bend.

### 3. Tall grass to hide in (M)

- A new tall grass (about 0.9 m) in clear patches, in meadow, river valley and savanna; reeds and
  cattails count as cover too.
- The fox is hidden when it is inside a patch and not running. Animals then notice it from half
  as far. Running gives it away.
- Feedback: a soft rustle, and a first-time hint. No meter on screen.
- Cover must not hide the fox from the player: plants close to the camera fade.
- **Tests:** cover only inside patches; flee distance halves when hidden and not when running;
  trust effects still combine; no per-frame allocation.

- **Dropped on 2026-12-28:** built, but the look did not convince. Also, herds only flee from
  something closing in at more than 5 m/s, so hiding changed little.

### 3b. Fuller plants in the meadow (M)

- Chosen after a visual trial inside the game. The meadow draws its plants with models from
  Quaternius' Stylized Nature MegaKit (CC0) in the game's greens; the other biomes do not change.
- Plants stay where they were and keep their size, collision, shade and fruit (`VegetationLook`).
- The trial showed that trees are nearly all the cost, so distant chunks use lighter ones.
- Measured on Windows (GTX 1050, Forward+, 1080p, Medium; `--perf-probe`, 500 m of meadow, two
  runs each): frame time p50 5.4 → 6.4 ms and p95 6.9 → 8.2 ms, against a budget of 16.6 ms.
  Triangles stay about the same; the rest is the see-through leaf cards. A forest has many more
  trees: measure before giving it a look like this.
- **Tests:** only the drawing changes, a pooled chunk changes look with its biome, distant trees
  are lighter, sizes match the models they replace.

### 3c. Meadow in groups, and no more popping (M)

- From the playtest of 3b: grass and flowers appeared all at once when entering a new area, and
  were spread evenly, each one alone.
- **Popping:** the draw distance was measured to the middle of each 64 m chunk, so a whole chunk
  of grass came or went at once, sometimes right next to the fox. Now each small plant grows in
  by itself. This is for every biome.
- **Groups**, meadow only: over half of the ground has no grass, the rest has clumps. Few flowers
  stand alone; most are in drifts led by one colour, sometimes in a double ring, a ribbon of three
  colours or a spiral, and now and then in a wide field in bands of colour.
- Trees, bushes, rocks and dens stay where they were. Grass and flowers of the meadow move, so
  grass eaten in an old save may show at another place until it grows back.
- More plants are drawn, so grass and flower models lost detail that cannot be seen (grass 494 →
  196 triangles, yellow flower 642 → 179, the others 285 → 126).
- Measured on Windows (as in 3b, two runs each): frame time p50 6.3 → 6.7 ms and p95 8.1 →
  8.5 ms; longest frame 14.5 ms, against a budget of 16.6 ms.
- **Tests:** shapes repeat exactly and stay in reach, chunk borders see the same patches, flowers
  stand together with open ground between, other plants do not move, near-only plants are gone
  before the next chunk has to be loaded.

### 4. Optional: small answers (S)

- Bushes shake and drop a few leaves when brushed; seeds fly from the flowers at a run.

## Budget and risks

- **Performance:** grass is the most repeated thing on screen, so task 2 adds vertex cost to every
  blade. Target: under 0.3 ms at 1080p Medium on the GTX 1050. It has to be measured on Windows;
  WSL figures do not count.
- **Biggest risk:** tall grass in front of a low camera. Task 3 starts with captures of that alone.
- **Save:** no new version expected; the new food uses the existing records.
- **Only a playtest can tell:** whether food is now too easy, and whether hiding is noticed.

## Decisions (approved with the plan)

1. Hiding makes animals notice the fox later; it never makes it invisible.
2. Food appears in all five biomes, the desert included, but scarcer than in the meadow.
3. Seasons (B4) stay out: they are larger and need their own ADR.

## Out of scope

Planting, crops, carrying food, crafting, fire and seasons.
