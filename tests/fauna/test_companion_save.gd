## Tests for the companion in the save (Phase 23): it round-trips through JSON and is back at
## the fox's side once there is ground, it is not lost by saving before that, malformed or
## unknown data means no companion, and its old herd spawns without it while it travels.
extends GdUnitTestSuite

const ANIMAL_SCENE: PackedScene = preload("res://scenes/player/animal.tscn")
const AGENT_SCENE: PackedScene = preload("res://scenes/fauna/fauna_agent.tscn")
const FRIENDSHIP: FriendshipSettings = preload("res://data/fauna/friendship.tres")
const COMPANION: CompanionSettings = preload("res://data/fauna/companion.tres")
const DIRECTOR: FaunaSettings = preload("res://data/fauna/director.tres")
const TERRAIN: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const DEER: FaunaSpecies = preload("res://data/fauna/deer.tres")

var _minutes: float
var _water: float
var _seed: int
var _fox: Animal
var _director: FaunaDirector
var _keeper: CompanionKeeper


func before_test() -> void:
	_minutes = GameState.game_minutes
	_water = GameState.water_level
	_seed = GameState.world_seed
	GameState.game_minutes = 600.0
	GameState.water_level = -INF
	GameState.world_seed = 12345
	var body: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1000, 1, 1000)
	shape.shape = box
	shape.position.y = -0.5
	body.add_child(shape)
	add_child(body)
	_fox = auto_free(ANIMAL_SCENE.instantiate())
	_fox.position = Vector3(0, 0.05, 0)
	add_child(_fox)
	_fox.get_node("%PlayerInput").set_physics_process(false)
	var friends: FriendshipTracker = auto_free(FriendshipTracker.new())
	friends.settings = FRIENDSHIP
	add_child(friends)
	friends.friendship.from_dict({"trust": {"deer": 100}})
	_director = auto_free(FaunaDirector.new())
	_director.settings = DIRECTOR
	_director.terrain = _deer_country()
	_director.agent_scene = AGENT_SCENE
	_director.player = _fox
	_director.friends = friends
	add_child(_director)
	_keeper = auto_free(CompanionKeeper.new())
	_keeper.settings = COMPANION
	_keeper.director = _director
	_keeper.friends = friends
	_keeper.player = _fox
	add_child(_keeper)
	_keeper.set_physics_process(false)  # checked by hand


func after_test() -> void:
	GameState.game_minutes = _minutes
	GameState.water_level = _water
	GameState.world_seed = _seed


# Terrain with one biome, where every chunk hosts deer.
func _deer_country() -> TerrainSettings:
	var biome := (load("res://data/biomes/meadow.tres") as BiomeDefinition).duplicate()
	var entry := FaunaEntry.new()
	entry.species = DEER
	var entries: Array[FaunaEntry] = [entry]
	biome.fauna = entries
	biome.fauna_chance = 1.0
	var table := BiomeTable.new()
	var biomes: Array[BiomeDefinition] = [biome]
	table.biomes = biomes
	table.cycle = true
	table.blend_width = 50.0
	var terrain: TerrainSettings = TERRAIN.duplicate()
	terrain.biomes = table
	return terrain


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


# Spawns the herd of chunk [param coord] and returns its animals.
func _herd_of(coord: Vector2i) -> Array[FaunaAgent]:
	_director.sync([coord])
	for i in 60:
		await get_tree().process_frame
		if _director.pending() == 0:
			break
	return _director.agents().duplicate()


# A chunk whose herd has young, and the slot of a mother: beyond the least spawn distance but
# within the one animals are removed at (hence the search over seeds, not chunks).
func _family() -> Array:
	var coord := Vector2i(1, 0)
	for world_seed in 60:
		GameState.world_seed = world_seed
		var spawns := FaunaPlan.roll(
			coord, 64.0, _director._biome_at(coord), GameState.world_seed, DIRECTOR.herd_spread
		)
		if spawns.back()[3] >= 0:
			return [coord, int(spawns.back()[3]), spawns.size()]
	return []


func _json(data: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(data))


func test_it_is_back_at_the_foxs_side() -> void:
	var saved := {"species": "deer", "seed": 77, "chunk": [4, -2], "slot": 1}
	_keeper.from_dict(_json(saved))
	assert_bool(_keeper.is_awaited()).is_true()
	assert_dict(_keeper.to_dict()).is_equal(saved)  # saving before it is back does not lose it
	_fox.movement.swimming = true
	_keeper.check(0.25)
	assert_object(_keeper.companion()).is_null()  # no ground for it yet
	_fox.movement.swimming = false
	await _ticks(20)
	_keeper.check(0.25)
	var deer := _keeper.companion()
	assert_object(deer).is_not_null()
	assert_bool(_keeper.is_awaited()).is_false()
	assert_float(deer.horizontal_distance_to(_fox.global_position)).is_less(3.0)
	assert_bool(_director.agents().has(deer)).is_false()
	assert_dict(_keeper.to_dict()).is_equal(saved)  # the same animal
	await _ticks(20)
	assert_str(String(deer.state_machine.current_state_name())).is_equal("Companion")


func test_nobody_and_nonsense_mean_no_companion() -> void:
	assert_dict(_keeper.to_dict()).is_empty()
	for data: Dictionary in [{}, {"species": "dragon", "slot": 0}, {"species": 4}]:
		_keeper.from_dict(data)
		assert_bool(_keeper.is_awaited()).is_false()
	_keeper.from_dict({"species": "deer", "seed": "x", "chunk": ["a", null], "slot": []})
	assert_bool(_keeper.is_awaited()).is_true()  # a deer from nowhere in particular
	assert_bool(_director.is_away(Vector2i.ZERO, 0)).is_false()


func test_its_old_herd_spawns_without_it_until_goodbye() -> void:
	var family := _family()
	var coord: Vector2i = family[0]
	var slot: int = family[1]
	var herd := await _herd_of(coord)
	assert_int(herd.size()).is_equal(family[2])
	var mother: FaunaAgent = null
	for agent in herd:
		if agent.origin_slot == slot:
			mother = agent
	assert_vector(Vector2(mother.origin_chunk)).is_equal(Vector2(coord))
	assert_bool(_keeper.invite(mother)).is_true()
	assert_int(int(_keeper.to_dict().slot)).is_equal(slot)
	_director.sync([])  # the chunk goes…
	herd = await _herd_of(coord)  # …and comes back
	assert_int(herd.size()).is_equal(int(family[2]) - 1)
	for agent in herd:
		assert_int(agent.origin_slot).is_not_equal(slot)
		if agent.young:
			assert_object(agent.mother_here()).is_not_null()  # another one looks after it
	_keeper.say_goodbye()
	_director.sync([])
	herd = await _herd_of(coord)
	assert_int(herd.size()).is_equal(family[2])
