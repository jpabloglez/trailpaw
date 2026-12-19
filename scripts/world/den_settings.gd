class_name DenSettings
extends Resource
## Where den sites are and what a home den does ([DenPlan], [DenDirector], [DenCompass],
## Phase 21). Values live in [code]data/world/dens.tres[/code].

## Side of a den cell (m): at most one den site each.
@export_range(100.0, 2000.0, 10.0, "suffix:m") var cell_size: float = 320.0
@export_group("Placement")
## Cells whose centre lies within this distance of the start (m) always try for a site…
@export_range(0.0, 5000.0, 10.0, "suffix:m") var start_radius: float = 600.0
## …the others hold one with this chance.
@export_range(0.0, 1.0, 0.01) var chance: float = 0.4
## Spots tried in a cell before giving up.
@export_range(1, 16) var tries: int = 6
## A site stands at least this high above the sea (m)…
@export_range(0.0, 50.0, 0.5, "suffix:m") var above_water: float = 3.0
## …on ground no steeper than this (rise over run, measured this far round it, m)…
@export_range(0.0, 2.0, 0.01) var max_slope: float = 0.35
@export_range(0.5, 10.0, 0.5, "suffix:m") var slope_reach: float = 3.0
## …and this far from a hamlet, a landmark (beyond its footprint) or the start (m).
@export_range(0.0, 300.0, 5.0, "suffix:m") var clearance: float = 30.0
## Biomes whose dens are a hollow under rocks; elsewhere, under the roots of an old stump.
@export var rock_biomes: Array[StringName] = [&"desert", &"hills", &"mountains", &"savanna"]
@export_group("Building")
## Dens are built within this distance of the fox (m) and freed beyond the second.
@export_range(30.0, 1000.0, 10.0, "suffix:m") var build_radius: float = 180.0
@export_range(30.0, 1200.0, 10.0, "suffix:m") var free_radius: float = 220.0
## Size of a den (m across).
@export_range(1.0, 6.0, 0.1, "suffix:m") var size: float = 2.4
## Reach of a den's interaction (m).
@export_range(0.5, 5.0, 0.1, "suffix:m") var reach: float = 1.6
@export_group("Home")
## Seconds making a den your home takes.
@export_range(0.2, 10.0, 0.1, "suffix:s") var settle_seconds: float = 1.5
## Resting within this distance of your den (m) for this long (s) saves the game, once a rest.
@export_range(1.0, 20.0, 0.5, "suffix:m") var home_radius: float = 4.0
@export_range(0.5, 30.0, 0.5, "suffix:s") var save_after: float = 2.0
## Finds collected are shown on a ring this far round the den (m), each this much bigger.
@export_range(1.0, 10.0, 0.1, "suffix:m") var display_radius: float = 2.6
@export_range(0.5, 5.0, 0.1) var display_scale: float = 1.6
## The home compass shows when the den is farther than this (m).
@export_range(0.0, 2000.0, 5.0, "suffix:m") var compass_min_distance: float = 60.0


## Human-readable problems with the values; empty when valid.
func validate() -> PackedStringArray:
	var out := PackedStringArray()
	if free_radius < build_radius:
		out.append("free_radius must not be smaller than build_radius")
	if display_radius <= size * 0.5:
		out.append("display_radius must reach past the den")
	return out
