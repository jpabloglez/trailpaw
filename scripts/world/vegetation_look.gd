class_name VegetationLook
extends Resource
## How a biome draws its plants when it does not use the common models
## ([member BiomeDefinition.look]). Only the drawing changes: where plants grow, their size,
## collision, shade and fruit still come from their [VegetationType].
##
## [member scene] holds one mesh per vegetation type, in a node named after the type's id and in
## the size of the type's own model; [code]<id>_far[/code] is the version for distant chunks.
## Types without a mesh here keep their common look.

## Suffix of a mesh for distant chunks.
const FAR_SUFFIX: String = "_far"

## Model file with the meshes.
@export var scene: PackedScene
## Material name → tint at the plant's foot (white when missing).
@export var low_colors: Dictionary[String, Color] = {}
## Material name → tint at the plant's top (white when missing).
@export var top_colors: Dictionary[String, Color] = {}
## Materials drawn in their tint alone; a texture only gives the outline.
@export var outline_only: Array[String] = []
## Materials with see-through parts (leaf and petal cards).
@export var cutout: Array[String] = []


## Returns human-readable problems with the data; empty when valid.
func get_validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if scene == null:
		errors.append("scene must be set")
	for material: String in low_colors:
		if not top_colors.has(material):
			errors.append("top_colors lacks '%s'" % material)
	return errors


## Returns [code]true[/code] when [method get_validation_errors] finds no problems.
func is_valid() -> bool:
	return get_validation_errors().is_empty()
