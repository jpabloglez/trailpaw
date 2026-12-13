class_name LandmarkKind
extends Resource
## One kind of landmark (Phase 21, ADR-013): where it may stand, how it is built and how close
## the fox must come to find it. Values live in [code]data/landmarks/*.tres[/code].

## How a landmark is built ([LandmarkDirector]).
enum Shape { STANDING_STONES, GREAT_TREE, FALLEN_GIANT, ROOKERY, TOR, HOT_SPRING, ARCH }

## Stable id (saves, the journal).
@export var id: StringName = &""
## Name shown on the card, the map and the journal ("The great pine").
@export var display_name: String = ""
## Biomes it may stand in (the dominant biome at its place).
@export var biomes: Array[StringName] = []
## How it is built.
@export var shape: Shape = Shape.STANDING_STONES
## Vegetation type it is made of (the tree of a great tree; optional for the other shapes).
@export var vegetation: VegetationType
## A second vegetation type for details (mushrooms on a fallen giant; optional).
@export var accent: VegetationType
## Scale of its main piece (a great tree's scale; the other shapes size their parts from it).
@export_range(0.5, 40.0, 0.1) var size: float = 1.0
## Radius of the ground it needs: flat enough within it, and no tall plant grows inside (m).
@export_range(2.0, 40.0, 0.5, "suffix:m") var footprint: float = 10.0
## It may stand in shallow water, down to [member LandmarkSettings.shallow_depth] (a rookery).
@export var shallows: bool = false
## Its silhouette shows through the distance fog up to here (0: never; too low to see) (m).
@export_range(0.0, 3000.0, 10.0, "suffix:m") var far_radius: float = 0.0
## The fox finds it within this distance of its centre (m).
@export_range(2.0, 60.0, 0.5, "suffix:m") var discover_radius: float = 14.0
## Shade within this distance of its centre (0: none), like a tree's (m).
@export_range(0.0, 40.0, 0.5, "suffix:m") var shade_radius: float = 0.0
## Resting within this distance is as restful as a den (0: never) (m).
@export_range(0.0, 40.0, 0.5, "suffix:m") var cosy_radius: float = 0.0
## Colour of its card's swatch and its map mark.
@export var color: Color = Color(0.85, 0.8, 0.7)
## A line for the journal.
@export_multiline var blurb: String = ""


## Problems with the values (empty when valid).
func validate() -> PackedStringArray:
	var problems := PackedStringArray()
	if id == &"":
		problems.append("landmark kind without id")
	if display_name.is_empty():
		problems.append("%s: no display name" % id)
	if biomes.is_empty():
		problems.append("%s: no biome" % id)
	if shape == Shape.GREAT_TREE and vegetation == null:
		problems.append("%s: a great tree needs its vegetation type" % id)
	return problems
