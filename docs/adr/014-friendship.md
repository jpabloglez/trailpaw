# ADR-014: Friendship is trust per species, and it never goes down

- **Status:** Accepted
- **Date:** 2026-12-24

## Context
Phase 23 wants the animals to remember how the fox treats them. Wild animals have no identity:
`FaunaPlan` rolls the same herd again from the seed whenever its chunk comes back, and no
animal is saved. The game has no fail state and no pressure (ADR-003).

## Decision
Trust belongs to the **species**, not to the animal: 0–100 points earned by greeting and
playing, with a cap per species and game day, and three tiers (stranger, familiar, friend). It
**never goes down**: scaring a herd costs nothing. The values live in
`data/fauna/friendship.tres`; the points are saved in `SaveData.friendship` (v7).

The user confirmed this, and that the companion to come stays until the player says goodbye
and may be any adult of a friend species.

## Consequences
- The save stays small (one number per species) and herds stay deterministic.
- A deer met anywhere already knows the fox; there is no "that deer" to go back to.
- The daily cap paces it: a friend takes at least three game days (about 50 minutes).
- The companion will be the only animal with an identity, and only while it travels.
- Revisit if the playtest finds the cap slow, or if players miss knowing one animal.
