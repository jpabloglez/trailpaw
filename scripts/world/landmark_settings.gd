class_name LandmarkSettings
extends Resource
## Where landmarks are and when they are built ([LandmarkPlan], [LandmarkDirector]; Phase 21,
## ADR-013). Values live in [code]data/world/landmarks.tres[/code].

## Side of the square cells the world is cut into; each may hold one landmark (m).
@export_range(200.0, 5000.0, 10.0, "suffix:m") var cell_size: float = 1400.0
## Chance that a cell gets a landmark (when a fitting spot is found).
@export_range(0.0, 1.0, 0.01) var chance: float = 0.8
## Random spots tried per cell.
@export_range(1, 64) var tries: int = 16
## The spot must stand this far above the water, and so must its footprint's edge (m).
@export_range(0.0, 20.0, 0.1, "suffix:m") var above_water: float = 1.5
## How deep under the water a [member LandmarkKind.shallows] landmark may stand (m).
@export_range(0.0, 5.0, 0.1, "suffix:m") var shallow_depth: float = 0.8
## The ground may rise or fall at most this much across the footprint (m).
@export_range(0.0, 20.0, 0.1, "suffix:m") var max_rise: float = 3.0
## Keep this far from a hamlet's well, beyond its footprint (m).
@export_range(0.0, 500.0, 5.0, "suffix:m") var hamlet_gap: float = 120.0
## The kinds, each with the biomes it may stand in.
@export var kinds: Array[LandmarkKind] = []
@export_group("Building")
## Landmarks closer than this are built, and freed beyond [member free_radius] (m).
@export_range(50.0, 2000.0, 10.0, "suffix:m") var build_radius: float = 600.0
@export_range(50.0, 2500.0, 10.0, "suffix:m") var free_radius: float = 700.0
@export_group("Seen from afar")
## A silhouette fades in between these distances, where the distance fog hides the landmark
## itself (m; the fog runs from ≈ 90 to 200 m).
@export var far_fade := Vector2(110.0, 220.0)
## Its opacity at most, and how dark it is against the fog's colour (1: the fog's own colour).
@export_range(0.0, 1.0, 0.01) var far_alpha: float = 0.8
@export_range(0.0, 1.0, 0.01) var far_shade: float = 0.55
## Past this distance a silhouette grows with it, so it keeps the size it had here (a clue,
## like the hamlets' smoke; nothing beyond the fog shows the trick), up to [member far_max_scale].
@export_range(50.0, 2000.0, 10.0, "suffix:m") var far_ref_distance: float = 250.0
@export_range(1.0, 10.0, 0.1) var far_max_scale: float = 4.0
## Height of a hot spring's steam column seen from afar (m).
@export_range(5.0, 120.0, 1.0, "suffix:m") var steam_height: float = 30.0


## The farthest any kind is seen from (m).
func widest_far_radius() -> float:
	var widest := 0.0
	for candidate in kinds:
		widest = maxf(widest, candidate.far_radius)
	return widest


## The kinds that may stand in biome [param biome].
func kinds_for(biome: StringName) -> Array[LandmarkKind]:
	var out: Array[LandmarkKind] = []
	for candidate in kinds:
		if candidate.biomes.has(biome):
			out.append(candidate)
	return out


## The kind with id [param id], or null.
func find_kind(id: StringName) -> LandmarkKind:
	for candidate in kinds:
		if candidate.id == id:
			return candidate
	return null


## Problems with the values (empty when valid).
func validate() -> PackedStringArray:
	var problems := PackedStringArray()
	if far_fade.x >= far_fade.y:
		problems.append("far_fade must rise")
	if free_radius <= build_radius:
		problems.append("free_radius must exceed build_radius")
	var seen: Array[StringName] = []
	for candidate in kinds:
		problems.append_array(candidate.validate())
		if seen.has(candidate.id):
			problems.append("duplicate landmark kind %s" % candidate.id)
		seen.append(candidate.id)
	return problems
