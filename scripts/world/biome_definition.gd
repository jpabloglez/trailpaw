class_name BiomeDefinition
extends Resource
## Data for one biome: its band width along the distance-from-spawn axis, how it reshapes
## the terrain and its ground palette. Lives under [code]data/biomes/[/code].
##
## Height modifiers are applied on top of [TerrainSettings]: offsets are added, scales
## multiply the layer amplitudes. Biomes are blended linearly by [code]BiomeResolver[/code],
## so the terrain changes smoothly across band boundaries. Defaults are neutral: values
## come from data (see [method get_validation_errors]).

## Stable identifier used in events and saves (e.g. [code]&"meadow"[/code]).
@export var id: StringName = &""
## Name shown to the player.
@export var display_name: String = ""
## Width of this biome's band along the distance-from-spawn axis.
@export_range(1.0, 10000.0, 1.0, "suffix:m") var band_width: float = 0.0

@export_group("Height")
## Added to the terrain height.
@export_range(-50.0, 150.0, 0.1, "suffix:m") var height_offset: float = 0.0
## Multiplier for the continental layer amplitude.
@export_range(0.0, 5.0, 0.01) var continental_scale: float = 0.0
## Multiplier for the detail layer amplitude.
@export_range(0.0, 5.0, 0.01) var detail_scale: float = 0.0
## Multiplier for the ridged layer amplitude.
@export_range(0.0, 5.0, 0.01) var ridged_scale: float = 0.0
## Relief at the band's edges relative to its middle (Phase 17, ADR-008): the height offset and
## the continental and ridged scales are multiplied by
## [code]lerp(edge_relief, 1, sin(π · t))[/code], t going 0 → 1 across the band, so a mountain
## band rises to a central crest and comes down gently on both sides. 1 = no profile.
@export_range(0.0, 1.0, 0.01) var edge_relief: float = 1.0
## Multipliers of the dunes and of the mesas ([TerrainSettings] "Sand" group; Phase 18,
## ADR-009). 0 = none.
@export_range(0.0, 5.0, 0.01) var dune_scale: float = 0.0
@export_range(0.0, 5.0, 0.01) var mesa_scale: float = 0.0
## How much the oases ([TerrainSettings] "Oases" group) sink the ground here (0 none, 1 full:
## the desert).
@export_range(0.0, 1.0, 0.01) var oasis_scale: float = 0.0
## Multiplier of the islands ([TerrainSettings] "Sand" group; Phase 19: the lakes). 0 = none.
@export_range(0.0, 5.0, 0.01) var island_scale: float = 0.0

@export_group("Climate")
## How warm the biome feels (-1 cool … +1 warm, up to ±2 for the desert). Warm biomes lower
## temperature comfort, cool ones restore it ([code]NeedsModel[/code]).
@export_range(-2.0, 2.0, 0.05) var warmth: float = 0.0
## How much colder it feels at midnight than at noon here (eased with the hour, like the
## global day warmth; Phase 18: the desert's chilly nights). 0 = no difference.
@export_range(0.0, 6.0, 0.05) var night_drop: float = 0.0
## Need id → rate multiplier while in this biome (e.g. thirst ×1.6 in the desert).
@export var need_multipliers: Dictionary[StringName, float] = {}
## No rain falls here (the desert): the weather's rain is not shown, heard or felt.
@export var dry: bool = false

@export_group("Water")
## How clear its water looks (0 the usual murky water … 1 crystal; Phase 19: the lakes), and
## the colour clear water takes.
@export_range(0.0, 1.0, 0.01) var water_clarity: float = 0.0
@export var water_tint: Color = Color(0.2, 0.67, 0.65)

@export_group("Vegetation")
## What grows in this biome and where (see [VegetationEntry]).
@export var vegetation: Array[VegetationEntry] = []
## Plants that grow together in shapes, on top of the scattered ones.
@export var patches: Array[VegetationPatch] = []
## Models it draws its plants with, instead of the common ones (null = the common ones).
@export var look: VegetationLook

@export_group("Fauna")
## Chance that a full-detail chunk of this biome hosts a herd.
@export_range(0.0, 1.0, 0.01) var fauna_chance: float = 0.0
## Species living here and their relative weights.
@export var fauna: Array[FaunaEntry] = []

@export_group("Ground palette")
## First ground colour; the terrain shader varies between A and B across the landscape.
@export var ground_color_a: Color = Color.BLACK
## Second ground colour.
@export var ground_color_b: Color = Color.BLACK


## Returns human-readable problems with the data; empty when valid.
func get_validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if id == &"":
		errors.append("id must not be empty")
	if display_name.strip_edges().is_empty():
		errors.append("display_name must not be empty")
	if band_width <= 0.0:
		errors.append("band_width must be > 0")
	if (
		continental_scale < 0.0
		or detail_scale < 0.0
		or ridged_scale < 0.0
		or dune_scale < 0.0
		or mesa_scale < 0.0
		or island_scale < 0.0
	):
		errors.append("height scales must be >= 0")
	if edge_relief < 0.0 or edge_relief > 1.0:
		errors.append("edge_relief must be within [0, 1]")
	if warmth < -2.0 or warmth > 2.0:
		errors.append("warmth must be within [-2, 2]")
	if look != null:
		for problem: String in look.get_validation_errors():
			errors.append("look: %s" % problem)
	for i in vegetation.size():
		if vegetation[i] == null:
			errors.append("vegetation[%d] is null" % i)
			continue
		for problem: String in vegetation[i].get_validation_errors():
			errors.append("vegetation[%d]: %s" % [i, problem])
	errors.append_array(_patch_errors())
	return errors


## Returns [code]true[/code] when [method get_validation_errors] finds no problems.
func is_valid() -> bool:
	return get_validation_errors().is_empty()


func _patch_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	var growing := {}
	for entry in vegetation:
		if entry != null and entry.type != null:
			growing[entry.type.id] = true
	for i in patches.size():
		if patches[i] == null:
			errors.append("patches[%d] is null" % i)
			continue
		for problem: String in patches[i].get_validation_errors():
			errors.append("patches[%d]: %s" % [i, problem])
		for type in patches[i].types:
			if type != null and not growing.has(type.id):
				errors.append("patches[%d]: %s is not in the vegetation" % [i, type.id])
	return errors
