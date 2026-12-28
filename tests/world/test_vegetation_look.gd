extends GdUnitTestSuite
## A biome's own plant models (VegetationLook): the meadow draws its plants with them, and nothing
## but the drawing changes.

const TERRAIN_PATH: String = "res://data/world/terrain_settings.tres"
const MATERIAL_PATH: String = "res://data/world/terrain_material.tres"
const CHUNK_SCENE: String = "res://scenes/world/terrain_chunk.tscn"
const SEED: int = 12345
## A chunk near the start (meadow) and one in the forest band.
const MEADOW := Vector2i(1, 1)
const FOREST := Vector2i(17, 0)
## Every plant of the meadow kit.
const KIT: Array[StringName] = [
	&"tree_oak",
	&"tree_default",
	&"berry_bush",
	&"grass",
	&"grass_large",
	&"plant_bushSmall",
	&"rock_smallA",
	&"flower_yellowA",
	&"flower_redA",
	&"flower_purpleA",
]
const TREES: Array[StringName] = [&"tree_oak", &"tree_default"]

var _settings: TerrainSettings
var _library: VegetationLibrary


func before() -> void:
	_settings = load(TERRAIN_PATH) as TerrainSettings
	_library = VegetationLibrary.new(_settings.biomes)


func _triangles(mesh: Mesh) -> int:
	var total := 0
	for s in mesh.get_surface_count():
		total += (mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	return total


func _generate(coord: Vector2i, lod: int) -> ChunkData:
	return ChunkGenerator.generate_with(
		coord,
		lod,
		_settings,
		HeightSampler.new(_settings, SEED),
		VegetationScatterer.new(_settings.biomes),
		SEED
	)


func _chunk() -> TerrainChunk:
	var chunk: TerrainChunk = auto_free(load(CHUNK_SCENE).instantiate())
	add_child(chunk)
	return chunk


func test_the_meadow_has_its_own_models() -> void:
	for id in KIT:
		var own := _library.mesh_for(id, &"meadow")
		assert_object(own).override_failure_message(id).is_not_null()
		assert_object(own).override_failure_message(id).is_not_same(_library.mesh_for(id))


func test_other_biomes_and_other_plants_keep_the_common_models() -> void:
	for look: StringName in [&"", &"forest", &"river_valley"]:
		assert_object(_library.mesh_for(&"tree_oak", look)).is_same(_library.mesh_for(&"tree_oak"))
	assert_object(_library.mesh_for(&"den_log", &"meadow")).is_same(_library.mesh_for(&"den_log"))


func test_models_are_about_the_size_of_those_they_replace() -> void:
	# Collision, shade and fruit are in the common model's units.
	for id in KIT:
		var old := _library.mesh_for(id).get_aabb()
		for far: bool in [false, true]:
			var new := _library.mesh_for(id, &"meadow", far).get_aabb()
			var ratio := new.end.y / old.end.y
			assert_float(ratio).override_failure_message("%s: %.2f" % [id, ratio]).is_between(
				0.6, 1.7
			)


func test_distant_trees_are_much_lighter_and_as_tall() -> void:
	for id in TREES:
		var near := _library.mesh_for(id, &"meadow")
		var far := _library.mesh_for(id, &"meadow", true)
		assert_int(_triangles(near)).is_less(4000)
		assert_int(_triangles(far)).is_less(800)
		assert_float(far.get_aabb().end.y).is_equal_approx(near.get_aabb().end.y, 0.15)
	assert_object(_library.mesh_for(&"grass", &"meadow", true)).is_same(
		_library.mesh_for(&"grass", &"meadow")
	)


func test_materials_sway_and_bend_like_their_type() -> void:
	for id in KIT:
		var type := load("res://data/vegetation/%s.tres" % id) as VegetationType
		var mesh := _library.mesh_for(id, &"meadow")
		for s in mesh.get_surface_count():
			var mat := mesh.surface_get_material(s) as ShaderMaterial
			assert_object(mat.shader).is_same(VegetationLibrary.TEXTURED_SHADER)
			assert_float(mat.get_shader_parameter("sway")).is_equal(type.sway)
			assert_float(mat.get_shader_parameter("bend")).is_equal(type.bend)


func test_the_look_names_materials_that_exist() -> void:
	var look := (load("res://data/biomes/meadow.tres") as BiomeDefinition).look
	assert_array(look.get_validation_errors()).is_empty()
	var known := {}
	for id in KIT:
		var mesh := _library.mesh_for(id, &"meadow")
		for s in mesh.get_surface_count():
			known[mesh.surface_get_material(s).resource_name] = true
	for material: String in look.low_colors.keys() + look.outline_only + look.cutout:
		assert_bool(known.has(material)).override_failure_message(material).is_true()


func test_a_look_without_a_scene_is_not_valid() -> void:
	var look := VegetationLook.new()
	assert_bool(look.is_valid()).is_false()
	look.scene = PackedScene.new()
	assert_bool(look.is_valid()).is_true()
	look.low_colors["Grass"] = Color.GREEN
	assert_bool(look.is_valid()).is_false()


func test_a_chunk_takes_the_look_of_its_biome_and_distance() -> void:
	var chunk := _chunk()
	var material := load(MATERIAL_PATH)
	var near := _generate(MEADOW, 0)
	assert_str(near.look).is_equal("meadow")
	chunk.apply(near, material, _library)
	assert_object(chunk.vegetation_node(&"grass").multimesh.mesh).is_same(
		_library.mesh_for(&"grass", &"meadow")
	)
	# The same pooled chunk, used again in the forest: common models.
	var forest := _generate(FOREST, 0)
	assert_str(forest.look).is_equal("forest")
	chunk.apply(forest, material, _library)
	for id: StringName in forest.vegetation:
		assert_object(chunk.vegetation_node(id).multimesh.mesh).is_same(_library.mesh_for(id))


func test_distant_chunks_draw_the_far_trees() -> void:
	var chunk := _chunk()
	var seen := false
	for x in 6:
		var data := _generate(Vector2i(x, 2), 1)
		if data.look != &"meadow" or data.vegetation_count(&"tree_oak") == 0:
			continue
		seen = true
		chunk.apply(data, load(MATERIAL_PATH), _library)
		assert_object(chunk.vegetation_node(&"tree_oak").multimesh.mesh).is_same(
			_library.mesh_for(&"tree_oak", &"meadow", true)
		)
	assert_bool(seen).is_true()


func test_the_look_moves_no_plant() -> void:
	var data := _generate(MEADOW, 0)
	var plain := (load(TERRAIN_PATH) as TerrainSettings).duplicate() as TerrainSettings
	plain.biomes = plain.biomes.duplicate() as BiomeTable
	var biomes: Array[BiomeDefinition] = plain.biomes.biomes.duplicate()
	biomes[0] = biomes[0].duplicate() as BiomeDefinition
	biomes[0].look = null
	plain.biomes.biomes = biomes
	var without := ChunkGenerator.generate_with(
		MEADOW,
		0,
		plain,
		HeightSampler.new(plain, SEED),
		VegetationScatterer.new(plain.biomes),
		SEED
	)
	assert_str(data.content_hash()).is_equal(without.content_hash())
