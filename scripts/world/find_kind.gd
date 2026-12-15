class_name FindKind
extends Resource
## A kind of find (Phase 21): a small thing the fox can pick up and keep, such as a pine cone or
## a heron's feather. Lives in [code]data/finds/[/code], listed by [member FindSettings.kinds].

## How it is drawn ([FindDirector]).
enum Shape { FEATHER, SHELL, CONE, FLOWER, ANTLER, FOSSIL, CRYSTAL, PEBBLE, ROSE, QUILL, CLOVER }
## When it can be found.
enum When { ANY, DAWN, NIGHT, AFTER_RAIN }

## Stable id (saves).
@export var id: StringName = &""
## Name in the journal and on its card ("Pine cone").
@export var display_name: String = ""
## Biomes it lies in ([member BiomeDefinition.id]).
@export var biomes: Array[StringName] = []
## Its look: shape, main and second colour, size (m).
@export var shape: Shape = Shape.PEBBLE
@export var color: Color = Color(0.6, 0.55, 0.5)
@export var accent: Color = Color(0.9, 0.9, 0.85)
@export_range(0.05, 1.5, 0.01, "suffix:m") var size: float = 0.2
## How often it is chosen against the other kinds of its biome (rare ones are small).
@export_range(0.01, 10.0, 0.01) var weight: float = 1.0
## When it shows; at other times its spot is empty.
@export var when: When = When.ANY
## Only at the water's edge.
@export var near_water: bool = false
## A short line for the journal.
@export_multiline var blurb: String = ""


## Whether it is rare (shown as such in the journal).
func is_rare() -> bool:
	return weight < 0.5 or when != When.ANY


## Problems with the data ([code][][/code] when fine).
func validate() -> PackedStringArray:
	var out := PackedStringArray()
	if id == &"":
		out.append("id must not be empty")
	if display_name.strip_edges().is_empty():
		out.append("%s: display_name must not be empty" % id)
	if biomes.is_empty():
		out.append("%s: biomes must not be empty" % id)
	return out
