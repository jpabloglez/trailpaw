## Tests for the kingfisher, the critter layer's fisher (Phase 22): it perches on a branch in the
## shallows, plunges for fish and comes back, and a running fox sends it to its other branch.
extends GdUnitTestSuite

const TERRAIN: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const SETTINGS: CritterSettings = preload("res://data/critters/system.tres")
const KINGFISHER: CritterKind = preload("res://data/critters/kingfisher.tres")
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


func _system() -> Array:
	var player: Node3D = auto_free(Node3D.new())
	player.position = Vector3(100000, 0, 100000)
	add_child(player)
	var system: CritterSystem = auto_free(CritterSystem.new())
	system.kinds = [KINGFISHER] as Array[CritterKind]
	system.settings = SETTINGS
	system.terrain = TERRAIN
	system.player = player
	add_child(system)
	system.set_physics_process(false)
	system.set_process(false)
	return [system, player]


func _step(system: CritterSystem) -> void:
	var step := 1.0 / SETTINGS.sim_hz
	system.tick(step)
	system.advance_hops(step)


func test_each_has_two_perches_in_the_shallows_of_its_chunk() -> void:
	var system: CritterSystem = _system()[0]
	system.sync(_around(WETLAND_CHUNK, 5))
	assert_int(system.count()).is_greater(2)
	assert_int(system.perches().count()).is_equal(system.count() * 2)
	var sampler := HeightSampler.new(TERRAIN, SEED)
	for i in system.count():
		var at := system.position_of(i)
		var chunk := Vector2i((Vector2(at.x, at.z) / TERRAIN.chunk_size).floor())
		var perches := system.perches().of(chunk)
		assert_int(perches.size()).is_equal(2)
		assert_bool(perches.has(at)).is_true()  # it sits on one of them
		assert_float(perches[0].distance_to(perches[1])).is_greater(12.0)
		for perch in perches:
			assert_float(perch.y).is_equal_approx(
				TERRAIN.sea_level + CritterCore.PERCH_HEIGHT, 0.01
			)
			var depth := TERRAIN.sea_level - sampler.height_at(perch.x, perch.z)
			assert_float(depth).is_between(KINGFISHER.wade_depth.x, KINGFISHER.wade_depth.y)
	system.sync([] as Array[Vector2i])
	assert_int(system.count()).is_equal(0)
	assert_int(system.perches().count()).is_equal(0)
	system.sync(_around(Vector2i.ZERO, 1))  # the spawn meadow has none
	assert_int(system.count()).is_equal(0)


func test_it_plunges_for_fish_and_flies_back_to_its_perch() -> void:
	var system: CritterSystem = _system()[0]
	system.sync(_around(WETLAND_CHUNK, 5))
	var perch := system.position_of(0)
	var dived := false
	var hidden := false
	var back := 0
	for t in int(120.0 * SETTINGS.sim_hz):
		_step(system)
		var at := system.position_of(0)
		assert_float(Vector2(at.x - perch.x, at.z - perch.z).length()).is_less(4.1)
		match system.state_of(0):
			CritterSystem.State.DIVE:
				dived = true
				assert_bool(system.is_shown(0)).is_true()
			CritterSystem.State.UNDER:
				hidden = true
				assert_bool(system.is_shown(0)).is_false()
				assert_bool(system.is_flying(0)).is_false()
				assert_float(at.y).is_equal_approx(TERRAIN.sea_level, 0.01)
			CritterSystem.State.IDLE:
				assert_vector(at).is_equal_approx(perch, Vector3.ONE * 0.01)
				back += int(hidden)
	assert_bool(dived and hidden).is_true()
	assert_int(back).is_greater(0)
	assert_int(system.plops).is_greater(1)


func test_a_running_fox_sends_it_to_its_other_perch_and_a_quiet_one_does_not() -> void:
	var made := _system()
	var system: CritterSystem = made[0]
	var player: Node3D = made[1]
	system.sync(_around(WETLAND_CHUNK, 5))
	var perch := system.position_of(0)
	var chunk := Vector2i((Vector2(perch.x, perch.z) / TERRAIN.chunk_size).floor())
	var both := system.perches().of(chunk)
	var other := both[1] if both[0] == perch else both[0]
	var away := (perch - other).normalized()
	player.position = perch + away * 6.0  # standing there
	system.tick(0.0)
	for t in 10:
		system.tick(0.0)
		assert_int(system.state_of(0)).is_not_equal(CritterSystem.State.FLEE)
	for t in int(0.4 * SETTINGS.sim_hz):  # running at it
		player.position -= away * 7.5 / SETTINGS.sim_hz
		_step(system)
	assert_int(system.state_of(0)).is_equal(CritterSystem.State.FLEE)
	assert_bool(system.is_flying(0)).is_true()
	for t in int(KINGFISHER.flee_hop.z * SETTINGS.sim_hz) + 2:
		_step(system)
	assert_vector(system.position_of(0)).is_equal_approx(other, Vector3.ONE * 0.01)
	assert_bool(system.is_flying(0)).is_false()


func test_bird_and_perches_follow_the_origin() -> void:
	var system: CritterSystem = _system()[0]
	system.sync(_around(WETLAND_CHUNK, 5))
	var before := system.position_of(0)
	var chunk := Vector2i((Vector2(before.x, before.z) / TERRAIN.chunk_size).floor())
	EventBus.origin_shifted.emit(Vector3(640, 0, 0))
	assert_vector(system.position_of(0)).is_equal(before - Vector3(640, 0, 0))
	assert_bool(system.perches().of(chunk).has(before - Vector3(640, 0, 0))).is_true()
