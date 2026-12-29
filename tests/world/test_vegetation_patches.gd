extends GdUnitTestSuite
## Plants that grow together in shapes ([VegetationPatch]) and the bare ground between them
## ([member VegetationEntry.bare_ground]).

const SETTINGS_PATH: String = "res://data/world/terrain_settings.tres"
const SEED: int = 12345
const FLOWERS: Array[StringName] = [&"flower_redA", &"flower_yellowA", &"flower_purpleA"]

var _settings: TerrainSettings
var _meadow: BiomeDefinition
var _scatterer: VegetationScatterer


func before() -> void:
	_settings = load(SETTINGS_PATH)
	_meadow = load("res://data/biomes/meadow.tres")
	_scatterer = VegetationScatterer.new(_settings.biomes)


func _generate(coord: Vector2i, lod: int = 0) -> ChunkData:
	return ChunkGenerator.generate_with(
		coord, lod, _settings, HeightSampler.new(_settings, SEED), _scatterer, SEED
	)


func _patch(id: StringName) -> VegetationPatch:
	for patch in _meadow.patches:
		if patch.id == id:
			return patch
	return null


# Absolute XZ of every plant of these types in the 5 × 5 chunks around the start.
func _plants(ids: Array[StringName]) -> PackedVector2Array:
	var out := PackedVector2Array()
	for x in range(-2, 3):
		for z in range(-2, 3):
			var data := _generate(Vector2i(x, z))
			for id in ids:
				var buffer: PackedFloat32Array = data.vegetation.get(id, PackedFloat32Array())
				for o in range(0, buffer.size(), VegetationScatterer.FLOATS_PER_INSTANCE):
					out.append(Vector2(x, z) * _settings.chunk_size)
					out[-1] += Vector2(buffer[o + 3], buffer[o + 11])
	return out


# Share of the 4 m squares of that area with none of these plants.
func _empty_share(plants: PackedVector2Array) -> float:
	var used := {}
	for p in plants:
		used[Vector2i((p / 4.0).floor())] = true
	var side := _settings.chunk_size * 5.0 / 4.0
	return 1.0 - used.size() / (side * side)


func test_the_meadow_patches_are_valid() -> void:
	assert_array(_meadow.get_validation_errors()).is_empty()
	assert_int(_meadow.patches.size()).is_greater(0)
	assert_bool(VegetationPatch.new().is_valid()).is_false()


func test_a_patch_of_a_plant_the_biome_lacks_is_not_valid() -> void:
	var biome := _meadow.duplicate() as BiomeDefinition
	var patch := _meadow.patches[0].duplicate() as VegetationPatch
	patch.types = [load("res://data/vegetation/reeds.tres")]
	biome.patches = [patch]
	assert_array(biome.get_validation_errors()).has_size(1)


func test_every_shape_stays_within_reach_and_repeats_exactly() -> void:
	for shape: VegetationPatch.Shape in VegetationPatch.Shape.values():
		var patch := _patch(&"flower_shape").duplicate() as VegetationPatch
		patch.shapes = [shape]
		for patch_seed in 20:
			var centre := Vector2(100.0, -40.0)
			var plants := patch.points(centre, patch_seed)
			assert_that(patch.points(centre, patch_seed)).is_equal(plants)
			assert_int(plants.size() / VegetationPatch.STRIDE).is_between(
				30, VegetationPatch.MAX_PLANTS
			)
			var farthest := 0.0
			for o in range(0, plants.size(), VegetationPatch.STRIDE):
				farthest = maxf(farthest, centre.distance_to(Vector2(plants[o], plants[o + 1])))
				assert_int(int(plants[o + 2])).is_between(0, patch.types.size() - 1)
			assert_float(farthest).is_less(patch.reach())


func test_no_patch_is_over_the_limit_of_plants() -> void:
	for patch in _meadow.patches:
		for patch_seed in 30:
			var count := patch.points(Vector2.ZERO, patch_seed).size() / VegetationPatch.STRIDE
			assert_int(count).is_less_equal(VegetationPatch.MAX_PLANTS)


func test_neighbouring_areas_find_the_same_patches() -> void:
	# What one big area finds, its halves find too: a patch never stops at a chunk border.
	for patch in _meadow.patches:
		var whole := patch.centres_in(Rect2(-128, -64, 256, 128), SEED)
		var halves := {}
		for half: Rect2 in [Rect2(-128, -64, 128, 128), Rect2(0, -64, 128, 128)]:
			for centre in patch.centres_in(half, SEED):
				halves[centre] = true
		assert_int(halves.size()).is_equal(whole.size())
		for centre in whole:
			assert_bool(halves.has(centre)).is_true()


func test_flowers_grow_together_with_open_ground_between() -> void:
	var flowers := _plants(FLOWERS)
	var grouped := 0
	for i in range(0, flowers.size(), 20):
		var near := 0
		for p in flowers:
			near += int(flowers[i].distance_squared_to(p) < 4.0)
		grouped += int(near > 5)  # itself and five more within 2 m
	assert_float(grouped / ceilf(flowers.size() / 20.0)).is_greater(0.6)
	assert_float(_empty_share(flowers)).is_greater(0.7)


func test_grass_leaves_open_ground() -> void:
	assert_float(_empty_share(_plants([&"grass", &"grass_large"]))).is_between(0.3, 0.7)


func test_distant_chunks_have_no_patches() -> void:
	var data := _generate(Vector2i(1, 1), 1)
	for id: StringName in FLOWERS + [&"grass"]:
		assert_int(data.vegetation_count(id)).is_equal(0)


func test_patches_do_not_move_or_change_other_plants() -> void:
	var plain := _settings.duplicate() as TerrainSettings
	plain.biomes = plain.biomes.duplicate() as BiomeTable
	var biomes: Array[BiomeDefinition] = plain.biomes.biomes.duplicate()
	biomes[0] = biomes[0].duplicate() as BiomeDefinition
	biomes[0].patches = []
	plain.biomes.biomes = biomes
	var with := _generate(Vector2i(1, 1))
	var without := ChunkGenerator.generate_with(
		Vector2i(1, 1),
		0,
		plain,
		HeightSampler.new(plain, SEED),
		VegetationScatterer.new(plain.biomes),
		SEED
	)
	for id: StringName in without.vegetation:
		var before: PackedFloat32Array = without.vegetation[id]
		var after: PackedFloat32Array = with.vegetation[id]
		assert_that(after.slice(0, before.size())).is_equal(before)


func test_a_meadow_chunk_does_not_need_more_food_targets_than_reserved() -> void:
	var reserve := (
		(load("res://data/world/streaming_settings.tres") as StreamingSettings).food_shape_reserve
	)
	for x in range(-2, 3):
		var data := _generate(Vector2i(x, 1))
		var targets := data.vegetation_count(&"grass_large") + data.vegetation_count(&"berries")
		assert_int(targets).is_less_equal(reserve)
