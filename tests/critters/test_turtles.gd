## Tests for pond turtles (Phase 22), slow amphibians of the critter layer: they bask on the banks
## by day, crawl about, and slide into the water when the fox runs at them.
extends GdUnitTestSuite

const TERRAIN: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const SETTINGS: CritterSettings = preload("res://data/critters/system.tres")
const TURTLE: CritterKind = preload("res://data/critters/turtle.tres")
const FROG: CritterKind = preload("res://data/critters/frog.tres")
const SEED: int = 12345
## Chunks in the first wetland band with seed 12345 (≈ 2.4–3.2 km east of the spawn).
const WETLAND_CHUNK := Vector2i(44, 0)

var _saved_seed: int
var _saved_water: float
var _saved_minutes: float


func before_test() -> void:
	_saved_seed = GameState.world_seed
	_saved_water = GameState.water_level
	_saved_minutes = GameState.game_minutes
	GameState.world_seed = SEED
	GameState.water_level = TERRAIN.sea_level
	GameState.game_minutes = 12 * 60.0  # by day


func after_test() -> void:
	GameState.world_seed = _saved_seed
	GameState.water_level = _saved_water
	GameState.game_minutes = _saved_minutes


func _around(centre: Vector2i, radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for x in range(-radius, radius + 1):
		for z in range(-radius, radius + 1):
			out.append(centre + Vector2i(x, z))
	return out


func _system(kinds: Array[CritterKind] = [TURTLE]) -> Array:
	var player: Node3D = auto_free(Node3D.new())
	player.position = Vector3(100000, 0, 100000)
	add_child(player)
	var system: CritterSystem = auto_free(CritterSystem.new())
	system.kinds = kinds
	system.settings = SETTINGS
	system.terrain = TERRAIN
	system.player = player
	add_child(system)
	system.set_physics_process(false)
	system.set_process(false)
	return [system, player]


func _sync(system: CritterSystem, coords: Array[Vector2i]) -> void:
	system.sync(coords)
	for c in coords.size() * system.kinds.size():
		system.tick(0.0)


func test_turtles_crawl_about_on_the_banks() -> void:
	var system: CritterSystem = _system()[0]
	_sync(system, _around(WETLAND_CHUNK, 2))
	assert_int(system.count()).is_greater(4)
	var sampler := HeightSampler.new(TERRAIN, SEED)
	var fastest := 0.0
	var step := 1.0 / SETTINGS.sim_hz
	for t in int(30.0 * SETTINGS.sim_hz):
		var before := system.position_of(0)
		system.tick(step)
		system.advance_hops(step)
		fastest = maxf(fastest, before.distance_to(system.position_of(0)) / step)
	assert_float(fastest).is_between(0.01, 0.3)  # slow
	for i in system.count():
		var at := system.position_of(i)
		var height := sampler.height_at(at.x, at.z) - TERRAIN.sea_level
		assert_float(height).is_between(-0.08, TURTLE.bank_height + 0.03)


func test_a_running_fox_makes_one_slide_in_and_it_comes_out_again() -> void:
	var made := _system()
	var system: CritterSystem = made[0]
	var player: Node3D = made[1]
	_sync(system, _around(WETLAND_CHUNK, 2))
	var turtle := system.position_of(0)
	player.position = turtle + Vector3(5.0, 0.0, 0.0)
	system.tick(0.0)
	var step := 1.0 / SETTINGS.sim_hz
	for t in int(0.6 * SETTINGS.sim_hz):
		player.position.x -= 7.5 * step
		system.tick(step)
		system.advance_hops(step)
	player.position = Vector3(100000, 0, 100000)
	for t in int(2.0 * SETTINGS.sim_hz):
		system.tick(step)
		system.advance_hops(step)
	assert_int(system.state_of(0)).is_equal(CritterSystem.State.UNDER)
	assert_int(system.plops).is_greater(0)
	for t in int((TURTLE.dive_seconds.y + 3.0) * SETTINGS.sim_hz):
		system.tick(step)
		system.advance_hops(step)
	assert_int(system.state_of(0)).is_not_equal(CritterSystem.State.UNDER)


func test_they_are_out_by_day_only() -> void:
	assert_bool(TURTLE.is_out(12.0)).is_true()
	assert_bool(TURTLE.is_out(23.0)).is_false()


func test_turtles_and_frogs_are_rolled_one_kind_and_chunk_a_tick() -> void:
	var system: CritterSystem = _system([FROG, TURTLE] as Array[CritterKind])[0]
	var coords := _around(WETLAND_CHUNK, 1)
	system.sync(coords)
	assert_int(system.count()).is_equal(0)
	for c in coords.size() * 2:
		system.tick(0.0)
	assert_int(system.count_of(&"frog")).is_greater(0)
	assert_int(system.count_of(&"turtle")).is_greater(0)
	system.sync([] as Array[Vector2i])
	system.sync(coords)
	system.sync([] as Array[Vector2i])  # gone before they were rolled
	for c in coords.size() * 2:
		system.tick(0.0)
	assert_int(system.count()).is_equal(0)
