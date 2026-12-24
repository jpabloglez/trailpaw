# Phase 23 plan: friendship and a companion

Status: **approved on 2026-12-24.** It develops B2 of [next-features.md](next-features.md); progress
is in [ROADMAP.md](../../ROADMAP.md).

**Goal:** the animals remember how you treat them. Greeting and playing with a species earns its
trust; trusted animals let you come close, and one of them can travel with you.

**Exit:** a player has a favourite animal, knows how to befriend another, and can cross a biome
with a companion without losing it.

## What exists and what is missing

| Today | Gap |
|---|---|
| Greet, then play (friendly and curious animals); the shiba then follows for 75 s | Nothing is remembered afterwards |
| `FaunaProfile` holds every reaction distance, per temperament | It is a shared resource: trust must adapt a copy, never edit it |
| `FaunaFollowState` never sprints, and every species trots slower (2.6–3.8 m/s) than the fox (4.0 m/s) | A follower falls behind even when the fox only trots |
| `FaunaDirector` removes an animal when the chunk it spawned in stops being full detail (`lod0_radius` 1.5 chunks of 64 m) or it is over 120 m away | A companion would vanish on any real trip |
| Chunks roll the same herd again when they come back | A companion's double would appear at its old home |
| Animals refuse to walk into water | A companion cannot cross a river or lake |
| Saves are v6 and hold no animals | Trust and the companion need v7 |

## Design

### Trust

- **Per species, not per animal.** Animals have no identity: herds are rolled again from the seed.
- 0–100 points, three tiers: *Stranger* (0), *Familiar* (25), *Friend* (70).
- Greeting +5, playing +8, at most +25 per species and game day, so repeating the greeting on one
  animal does not finish it in a sitting. A friend therefore takes at least three game days.
- **Trust never goes down.** Scaring a herd costs nothing: no pressure and no punishment (ADR-003).
- All numbers live in `data/fauna/friendship.tres` and are first guesses for the playtest.

### What it changes

| Tier | Effect |
|---|---|
| Stranger | As today |
| Familiar | Flee and startle distances × 0.6 |
| Friend | Never flees from the fox; shy and calm species may also walk over to look; adults can be invited |

A herd alarm still spreads whatever the trust.

### The companion

- One at a time, an adult of a *Friend* species, invited after greeting it ("Travel with the deer").
- It stays **until you say goodbye**, and is saved with the game.
- It goes at the fox's side (right behind, it would be under the camera).
- It keeps up: walks, trots and sprints to match the fox. If it is left far behind it catches up
  out of sight, on valid ground behind the camera.
- At water it waits on the shore, then catches up once the fox is on land again.
- It does not go to drink or sleep with its old herd. It lies down when the fox rests.
- It never needs care: no hunger, no danger, no way to lose it.
- Goodbye: it wanders off and becomes an ordinary animal, and despawns as any other.

## Tasks (one PR each, in this order)

### 1. Trust store and journal (M)

- New `scripts/fauna/friendship.gd` (pure, `RefCounted`: points, daily cap, tiers,
  `to_dict`/`from_dict`), `friendship_settings.gd`, `data/fauna/friendship.tres`, and
  `docs/adr/014-friendship.md`.
- Fed by the existing `EventBus.animal_greeted` / `animal_played`; new signal
  `friendship_tier_reached(species_id, tier)`, shown by `DiscoveryCard`.
- Journal: trust shown as hearts on the cards of animals that can be greeted.
- `SaveData` v7 adds `friendship` (`trust` and `companion`), with a v6 → v7 migration, wired in
  `world_controller.gd`.
- **Tests:** points and daily cap, tiers fire once, never decreases, round-trip, v6 → v7, hearts.

### 2. Trusted animals come closer (S–M)

- New pure `FriendshipEffects.adapted(profile, tier)`: a cached copy per profile and tier.
  `FaunaAgent` gives it to its brain on spawn and when a tier is reached.
- **Tests:** the shared profile is untouched, every temperament stays valid at every tier, a
  running fox scares a stranger deer but not a friend, herd alarms still work.

### 3. Invite, follow, say goodbye (M–L)

- `invite.tres` and `goodbye.tres` in `data/interactions/`; the options after greeting move from
  `FaunaAgent` (285 lines) to a small component.
- Goodbye must not get in the way of food or water: a hold rather than a press, and a lower
  priority in `Interactor`. `InteractionScoring` has no priorities today, so this adds one.
- New `CompanionState`, and a `CompanionKeeper` that owns the animal in place of `FaunaDirector`:
  outside the 10-animal cap, never frozen or despawned, removed from its herd. If it was a mother,
  her young must be handed to another adult; without one, she cannot be invited.
- Catching up, waiting at the shore and lying down when the fox rests.
- **Tests:** only adult friends can be invited, one at a time, survives its chunk unloading and
  origin shifts, keeps up with a sprinting fox, catches up only onto dry ground out of view,
  food wins over goodbye, goodbye returns it to the director.

### 4. The companion in the save (S–M)

- Saved: species, decision seed, home chunk and slot. On load it appears beside the fox once the
  ground is ready.
- The director leaves out that chunk's slot while the animal is travelling, so there is no double.
- **Tests:** save and load, no double at its old home, an unknown species in the save is ignored.

### 5. Optional: life together (S–M)

- It plays when the fox stands still for a while, answers its call, and looks towards a nearby
  find or hinted landmark. It has its own marker on the map when it is waiting.
- As built: the fox has no call, so the companion answers its sniff (Q).

## Budget and risks

- **Performance:** one more full-rate animal. Ten cost about 0.65 ms per frame (WSL), so about
  0.07 ms more. The keeper must not allocate per frame.
- **Biggest risk:** following over rough ground without a navmesh. Task 3 starts with a sandbox
  test in hills and river valley; catching up out of sight is the safety net.
- **Only a playtest can tell:** how fast trust grows, whether the companion gets underfoot, and
  whether catching up is ever noticed.

## Decisions (confirmed by the user)

1. Trust is per species; per animal would need persistent animals and is far larger.
2. The companion stays until goodbye.
3. Any adult of a friend species can come.

## Out of scope

Several companions, naming them, riding, commands, breeding, critters, and farm animals of the
hamlets.
