## Tests for the food of every biome (Phase 24): each band has something the fox can eat, near
## enough to find; a prickly pear's fruit sits on its pads; the new plants moved no old one.
extends GdUnitTestSuite

const SETTINGS: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const FOX: AnimalSpecies = preload("res://data/species/fox.tres")
const CHUNK_SCENE: PackedScene = preload("res://scenes/world/terrain_chunk.tscn")
const MATERIAL: Material = preload("res://data/world/terrain_material.tres")
const ANIMAL_SCENE: PackedScene = preload("res://scenes/player/animal.tscn")
const Places := preload("res://tests/world/places.gd")
const SEEDS: Array[int] = [12345, 777]
## The food each biome gained, and the plant it comes from.
const NEW_FOOD: Dictionary[StringName, Array] = {
	&"desert": [&"prickly_pear", &"cactus_prickly"],
	&"savanna": [&"marula", &"tree_plateau"],
	&"hills": [&"blackberries", &"blackberry_bush"],
	&"lakes": [&"cloudberries", &"cloudberry_bush"],
	&"mountains": [&"bilberries", &"bilberry_bush"],
}
const STRIDE: int = VegetationScatterer.FLOATS_PER_INSTANCE

var _scatterer: VegetationScatterer
var _library: VegetationLibrary
var _saved_minutes: float


func before() -> void:
	_scatterer = VegetationScatterer.new(SETTINGS.biomes)
	_library = VegetationLibrary.new(SETTINGS.biomes)


func before_test() -> void:
	_saved_minutes = GameState.game_minutes


func after_test() -> void:
	GameState.game_minutes = _saved_minutes


func _gen(coord: Vector2i, seed_value: int) -> ChunkData:
	return ChunkGenerator.generate_with(
		coord, 0, SETTINGS, HeightSampler.new(SETTINGS, seed_value), _scatterer, seed_value
	)


func _origin(buffer: PackedFloat32Array, index: int) -> Vector3:
	var o := index * STRIDE
	return Vector3(buffer[o + 3], buffer[o + 7], buffer[o + 11])


# A chunk near the middle of the first [param biome] band that has [param id].
func _chunk_with(id: StringName, biome: StringName, seed_value: int) -> ChunkData:
	var sampler := HeightSampler.new(SETTINGS, seed_value)
	for k in 60:
		var p := Places.point_in(SETTINGS, sampler, biome, 0.3 + 0.4 * (k % 5) / 4.0, k * 0.7)
		var data := _gen(Vector2i((p / SETTINGS.chunk_size).floor()), seed_value)
		if data.vegetation_count(id) > 0:
			return data
	return null


# --- data ---------------------------------------------------------------------------------


func test_every_biome_grows_something_the_fox_eats() -> void:
	for biome in SETTINGS.biomes.biomes:
		var foods: Array[StringName] = []
		for entry in biome.vegetation:
			for id: StringName in [entry.type.id, entry.type.drop.id if entry.type.drop else &""]:
				var definition := _library.interaction_for(id)
				if definition != null and FOX.diet.has(definition.food_kind):
					foods.append(id)
		assert_array(foods).override_failure_message(String(biome.id)).is_not_empty()
		if NEW_FOOD.has(biome.id):
			assert_array(foods).contains([NEW_FOOD[biome.id][0]])


func test_new_food_is_valid_feeds_and_grows_back() -> void:
	for biome in NEW_FOOD:
		var food := _library.interaction_for(NEW_FOOD[biome][0])
		assert_array(Array(food.get_validation_errors())).is_empty()
		assert_float(food.need_effects[&"hunger"]).is_greater(0.0)
		assert_float(food.regrowth_minutes).is_greater(0.0)
	var pear := _library.interaction_for(&"prickly_pear")
	assert_float(pear.need_effects[&"thirst"]).is_greater(0.0)  # juicy: the desert is dry


func test_mountain_bilberries_stay_below_the_snow() -> void:
	for biome in SETTINGS.biomes.biomes:
		for entry in biome.vegetation:
			if entry.type.id == &"bilberry_bush":
				assert_float(SETTINGS.sea_level + entry.max_height).is_less(SETTINGS.snow_line)


# --- placement ----------------------------------------------------------------------------


func test_food_is_never_far_on_dry_land() -> void:
	# From spots across each band, some new food within two chunks (≈ 30 s at a trot) in most.
	for biome in NEW_FOOD:
		var spots := 0
		var fed := 0
		for seed_value in SEEDS:
			var sampler := HeightSampler.new(SETTINGS, seed_value)
			for k in 6:
				var p := Places.point_in(SETTINGS, sampler, biome, 0.2 + 0.12 * k, k * 1.1)
				if sampler.height_at(p.x, p.y) < SETTINGS.sea_level:
					continue
				spots += 1
				fed += int(_has_near(NEW_FOOD[biome][0], p, seed_value))
		assert_int(spots).is_greater(2)
		(
			assert_float(float(fed) / spots)
			. override_failure_message("%s: %d of %d" % [biome, fed, spots])
			. is_greater_equal(0.6)
		)


func _has_near(id: StringName, p: Vector2, seed_value: int) -> bool:
	var centre := Vector2i((p / SETTINGS.chunk_size).floor())
	for ring in 3:
		for x in range(-ring, ring + 1):
			for z in range(-ring, ring + 1):
				if maxi(absi(x), absi(z)) != ring:
					continue
				if _gen(centre + Vector2i(x, z), seed_value).vegetation_count(id) > 0:
					return true
	return false


func test_prickly_pears_sit_on_the_pads_one_each() -> void:
	var data := _chunk_with(&"prickly_pear", &"desert", SEEDS[0])
	assert_object(data).is_not_null()
	var plants: PackedFloat32Array = data.vegetation[&"cactus_prickly"]
	var fruit: PackedFloat32Array = data.vegetation[&"prickly_pear"]
	var taken := {}
	for f in data.vegetation_count(&"prickly_pear"):
		var at := _origin(fruit, f)
		var on := -1
		for p in data.vegetation_count(&"cactus_prickly"):
			if on < 0 or at.distance_to(_origin(plants, p)) < at.distance_to(_origin(plants, on)):
				on = p
		var o := on * STRIDE
		var basis := Basis(
			Vector3(plants[o], plants[o + 4], plants[o + 8]),
			Vector3(plants[o + 1], plants[o + 5], plants[o + 9]),
			Vector3(plants[o + 2], plants[o + 6], plants[o + 10])
		)
		var local := basis.inverse() * (at - _origin(plants, on))
		var pad := atan2(local.z, local.x) / TAU * ProceduralMeshes.PRICKLY_PEAR_PADS
		assert_float(absf(pad - roundf(pad))).is_less(0.02)
		var key := Vector2i(on, posmod(roundi(pad), ProceduralMeshes.PRICKLY_PEAR_PADS))
		assert_bool(taken.has(key)).is_false()
		taken[key] = true


func test_the_new_plants_moved_no_old_one() -> void:
	# The same table without this round of plants: everything else must stand where it stood.
	var before_table := SETTINGS.biomes.duplicate() as BiomeTable
	var biomes: Array[BiomeDefinition] = []
	for biome in SETTINGS.biomes.biomes:
		var copy := biome.duplicate() as BiomeDefinition
		var kept: Array[VegetationEntry] = []
		for entry in biome.vegetation:
			if entry.type.added_round == 0:
				kept.append(entry)
		copy.vegetation = kept
		biomes.append(copy)
	before_table.biomes = biomes
	var old_settings := SETTINGS.duplicate() as TerrainSettings
	old_settings.biomes = before_table
	var old := VegetationScatterer.new(before_table)
	assert_int(old.type_ids().size()).is_less(_scatterer.type_ids().size())
	for biome in NEW_FOOD:
		var now := _chunk_with(NEW_FOOD[biome][0], biome, SEEDS[0])
		var was := ChunkGenerator.generate_with(
			now.coord, 0, old_settings, HeightSampler.new(old_settings, SEEDS[0]), old, SEEDS[0]
		)
		assert_dict(was.vegetation).is_not_empty()
		for id: StringName in was.vegetation:
			(
				assert_bool(now.vegetation.get(id) == was.vegetation[id])
				. override_failure_message("%s: %s moved" % [biome, id])
				. is_true()
			)


# --- eating -------------------------------------------------------------------------------


func test_new_food_is_eaten_and_grows_back() -> void:
	for biome in NEW_FOOD:
		var id: StringName = NEW_FOOD[biome][0]
		var chunk: TerrainChunk = auto_free(CHUNK_SCENE.instantiate())
		add_child(chunk)
		chunk.apply(_chunk_with(id, biome, SEEDS[0]), MATERIAL, _library, FOX.diet)
		var target := _target_of(chunk, id)
		assert_object(target).override_failure_message(String(id)).is_not_null()
		GameState.game_minutes = 1000.0
		target.consume()
		assert_bool(target.is_available()).is_false()
		GameState.game_minutes += target.definition.regrowth_minutes
		chunk.regrow()
		assert_bool(target.is_available()).is_true()


func test_the_fox_reaches_a_prickly_pear() -> void:
	var chunk: TerrainChunk = auto_free(CHUNK_SCENE.instantiate())
	add_child(chunk)
	var data := _chunk_with(&"prickly_pear", &"desert", SEEDS[0])
	chunk.apply(data, MATERIAL, _library, FOX.diet)
	var target := _target_of(chunk, &"prickly_pear")
	var plants: PackedFloat32Array = data.vegetation[&"cactus_prickly"]
	var plant := _origin(plants, 0)
	for p in data.vegetation_count(&"cactus_prickly"):
		if _origin(plants, p).distance_to(target.position) < plant.distance_to(target.position):
			plant = _origin(plants, p)
	var out := target.position - plant
	out = Vector3(out.x, 0.0, out.z).normalized()
	var animal: Animal = auto_free(ANIMAL_SCENE.instantiate())
	animal.get_node("%PlayerInput").set_physics_process(false)
	add_child(animal)
	animal.global_position = plant + out * 1.5 + Vector3.UP * 0.6
	animal.look_at(animal.global_position - out)
	for i in 60:
		await get_tree().physics_frame
	var interactor := animal.get_node("%Interactor") as Interactor
	interactor.probe()
	assert_object(interactor.current_target()).is_not_null()
	assert_str(interactor.current_target().definition.prompt).is_equal("Eat prickly pear")


func _target_of(chunk: TerrainChunk, id: StringName) -> InteractionTarget:
	for i in chunk.food_count():
		if chunk.interaction_target(i).definition.id == id:
			return chunk.interaction_target(i)
	return null
