class_name VegetationLibrary
extends RefCounted
## Meshes and render settings for every [VegetationType] in a biome table, extracted once on
## the main thread and shared by all chunks' MultiMeshes (one mesh resource per type). Each
## surface gets a foliage [ShaderMaterial] (wind sway) with the imported colour, optionally
## recoloured by a [VegetationPalette]. A biome with its own [VegetationLook] has a second set of
## meshes for its chunks.

## Foliage shader used for every vegetation surface.
const FOLIAGE_SHADER: Shader = preload("res://shaders/foliage.gdshader")
## Shader of the meshes that come from a [VegetationLook].
const TEXTURED_SHADER: Shader = preload("res://shaders/foliage_textured.gdshader")
## Draw distance cap of drops (small props).
const DROP_RANGE: float = 45.0
## Draw distance cap of plants that only full-detail chunks have. Those reach at least one chunk
## (64 m) around the player; the rest is time to load the next ones.
const NEAR_RANGE: float = 56.0

var _meshes: Dictionary[StringName, Mesh] = {}
var _ranges: Dictionary[StringName, float] = {}
var _shrinks: Dictionary[StringName, bool] = {}
var _shadows: Dictionary[StringName, bool] = {}
var _collision: Dictionary[StringName, Vector2] = {}
var _sway: Dictionary[StringName, float] = {}
var _interactions: Dictionary[StringName, InteractionDefinition] = {}
var _drops: Array[StringName] = []
var _shade: Dictionary[StringName, float] = {}
## Biome id → type id → [near mesh, far mesh], for biomes with a [VegetationLook].
var _looks: Dictionary[StringName, Dictionary] = {}


func _init(table: BiomeTable, palette: VegetationPalette = null) -> void:
	for biome in table.biomes:
		for entry in biome.vegetation:
			var type := entry.type
			if _meshes.has(type.id):
				continue
			if type.procedural_shape != &"":
				_meshes[type.id] = _procedural_foliage(type)
			else:
				var root := type.scene.instantiate()
				var mesh_instance := root.find_children("*", "MeshInstance3D", true, false)[0]
				_meshes[type.id] = _foliage_mesh(
					(mesh_instance as MeshInstance3D).mesh, type, palette
				)
				root.free()
			_sway[type.id] = type.sway
			_ranges[type.id] = _range_of(type)
			if type.near_only:
				_shrinks[type.id] = true
			# Small near-only plants skip shadows: many instances, little visual gain.
			_shadows[type.id] = not type.near_only
			if type.has_collision():
				_collision[type.id] = Vector2(type.collision_radius, type.collision_height)
			if type.shade_radius > 0.0:
				_shade[type.id] = type.shade_radius
			if type.interaction != null:
				_interactions[type.id] = type.interaction
			if type.drop != null:
				_add_drop(type.drop, type.visibility_range)
		if biome.look != null:
			_looks[biome.id] = _look_meshes(biome)


## Mesh shared by every instance of type [param id]: the one of biome [param look] when it has
## its own ([param far]: for distant chunks), else the common one.
func mesh_for(id: StringName, look: StringName = &"", far: bool = false) -> Mesh:
	if _looks.has(look) and _looks[look].has(id):
		return _looks[look][id][1 if far else 0]
	return _meshes.get(id)


## Draw distance of type [param id] (m).
func visibility_range(id: StringName) -> float:
	return _ranges.get(id, 0.0)


## Whether each plant of type [param id] shrinks away by itself before its draw distance, instead
## of its whole chunk fading at once.
func shrinks_away(id: StringName) -> bool:
	return _shrinks.has(id)


## Whether instances of type [param id] cast shadows.
func casts_shadows(id: StringName) -> bool:
	return _shadows.get(id, false)


## Collision cylinder (radius, height) in model units for type [param id]; zero if none.
func collision_for(id: StringName) -> Vector2:
	return _collision.get(id, Vector2.ZERO)


## Type ids known to the library.
func ids() -> Array[StringName]:
	return _meshes.keys()


## Shade radius of type [param id] in model units (0 = none).
func shade_for(id: StringName) -> float:
	return _shade.get(id, 0.0)


## Ids of the drops (props derived from other types: plain material, no wind).
func drop_ids() -> Array[StringName]:
	return _drops


## What interacting with an instance of type (or drop) [param id] does, or null.
func interaction_for(id: StringName) -> InteractionDefinition:
	return _interactions.get(id)


## Sway multiplier of type [param id].
func sway_for(id: StringName) -> float:
	return _sway.get(id, 0.0)


## Mesh for [param drop] ([ProceduralMeshes], 1 m across) with a plain material.
static func drop_mesh(drop: VegetationDrop) -> ArrayMesh:
	var shape := &"berry_cluster" if drop.shape == VegetationDrop.Shape.BERRY_CLUSTER else &"fruit"
	var mesh := ProceduralMeshes.build(shape)
	var material := StandardMaterial3D.new()
	material.albedo_color = drop.color
	material.roughness = 0.55
	mesh.surface_set_material(0, material)
	return mesh


static func _range_of(type: VegetationType) -> float:
	return minf(type.visibility_range, NEAR_RANGE) if type.near_only else type.visibility_range


# Only plants without shadows shrink: the shadow pass has another camera.
static func _shrink_distance(type: VegetationType) -> float:
	return _range_of(type) if type.near_only else 0.0


## Copy of [param source] whose surfaces use foliage materials.
static func _foliage_mesh(source: Mesh, type: VegetationType, palette: VegetationPalette) -> Mesh:
	var mesh := source.duplicate() as Mesh
	var height := maxf(source.get_aabb().end.y, 0.01)
	for s in mesh.get_surface_count():
		var original := source.surface_get_material(s) as BaseMaterial3D
		var color := original.albedo_color if original != null else Color.WHITE
		if palette != null and original != null and palette.colors.has(original.resource_name):
			color = palette.colors[original.resource_name]
		var mat := ShaderMaterial.new()
		mat.shader = FOLIAGE_SHADER
		mat.resource_name = original.resource_name if original != null else "foliage"
		mat.set_shader_parameter("albedo", color)
		mat.set_shader_parameter("sway", type.sway)
		mat.set_shader_parameter("bend", type.bend)
		mat.set_shader_parameter("draw_distance", _shrink_distance(type))
		mat.set_shader_parameter("model_height", height)
		mesh.surface_set_material(s, mat)
	return mesh


## The meshes that [param biome]'s look has for its plants: type id → [near, far].
static func _look_meshes(biome: BiomeDefinition) -> Dictionary:
	var found := {}
	var root := biome.look.scene.instantiate()
	for entry in biome.vegetation:
		var type := entry.type
		var near := root.find_child(String(type.id), true, false) as MeshInstance3D
		if near == null:
			continue
		var far := (
			root.find_child(String(type.id) + VegetationLook.FAR_SUFFIX, true, false)
			as MeshInstance3D
		)
		var mesh := _textured_mesh(near.mesh, type, biome.look)
		found[type.id] = [mesh, _textured_mesh(far.mesh, type, biome.look) if far != null else mesh]
	root.free()
	return found


## Copy of [param source] whose surfaces use the textured foliage shader, tinted by [param look].
static func _textured_mesh(source: Mesh, type: VegetationType, look: VegetationLook) -> Mesh:
	var mesh := source.duplicate() as Mesh
	for s in mesh.get_surface_count():
		var original := source.surface_get_material(s) as BaseMaterial3D
		var id := original.resource_name
		var mat := ShaderMaterial.new()
		mat.shader = TEXTURED_SHADER
		mat.resource_name = id
		mat.set_shader_parameter("albedo_texture", original.albedo_texture)
		mat.set_shader_parameter("low_color", look.low_colors.get(id, Color.WHITE))
		mat.set_shader_parameter("top_color", look.top_colors.get(id, Color.WHITE))
		mat.set_shader_parameter("outline_only", look.outline_only.has(id))
		mat.set_shader_parameter("cutout", look.cutout.has(id))
		mat.set_shader_parameter("sway", type.sway)
		mat.set_shader_parameter("bend", type.bend)
		mat.set_shader_parameter("draw_distance", _shrink_distance(type))
		mat.set_shader_parameter("model_height", maxf(source.get_aabb().end.y, 0.01))
		mesh.surface_set_material(s, mat)
	return mesh


func _add_drop(drop: VegetationDrop, parent_range: float) -> void:
	_meshes[drop.id] = drop_mesh(drop)
	_drops.append(drop.id)
	_ranges[drop.id] = minf(parent_range, DROP_RANGE)
	_shadows[drop.id] = false
	_sway[drop.id] = 0.0
	if drop.interaction != null:
		_interactions[drop.id] = drop.interaction


## A code-built mesh ([ProceduralMeshes]) with the foliage shader in the type's colour.
static func _procedural_foliage(type: VegetationType) -> Mesh:
	var mesh := ProceduralMeshes.build(type.procedural_shape)
	var mat := ShaderMaterial.new()
	mat.shader = FOLIAGE_SHADER
	mat.resource_name = String(type.procedural_shape)
	mat.set_shader_parameter("albedo", type.procedural_color)
	mat.set_shader_parameter("sway", type.sway)
	mat.set_shader_parameter("bend", type.bend)
	mat.set_shader_parameter("draw_distance", _shrink_distance(type))
	mat.set_shader_parameter("model_height", maxf(mesh.get_aabb().end.y, 0.01))
	mat.set_shader_parameter("vertex_colors", ProceduralMeshes.COLOURED.has(type.procedural_shape))
	mesh.surface_set_material(0, mat)
	return mesh
