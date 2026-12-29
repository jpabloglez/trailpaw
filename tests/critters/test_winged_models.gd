## Tests for the birds' models ([CritterModel] with [code]shaders/winged.gdshader[/code]): their
## size, their open wings, the settings the shader reads, and the systems that draw them.
extends GdUnitTestSuite

const TERRAIN: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const SETTINGS: CritterSettings = preload("res://data/critters/system.tres")
const BIRDS: BirdSettings = preload("res://data/critters/birds.tres")
const EAGLE: SoarerSettings = preload("res://data/critters/eagle.tres")
const VULTURE: SoarerSettings = preload("res://data/critters/vulture.tres")
const OWL: CritterKind = preload("res://data/critters/owl.tres")
const KINGFISHER: CritterKind = preload("res://data/critters/kingfisher.tres")
const HERON: CritterKind = preload("res://data/critters/heron.tres")
const DUCK: CritterKind = preload("res://data/critters/duck.tres")
const SWAN: CritterKind = preload("res://data/critters/swan.tres")
const CHICKEN: CritterKind = preload("res://data/hamlets/farm/chicken.tres")
const KINDS: Array[CritterKind] = [OWL, KINGFISHER, HERON, DUCK, SWAN, CHICKEN]
const WING: int = 6
const SEED: int = 12345
## A lake with ducks with that seed (see test_ducks.gd).
const LAKE_CHUNK := Vector2i(3, -11)

var _saved_seed: int
var _saved_water: float


func before_test() -> void:
	_saved_seed = GameState.world_seed
	_saved_water = GameState.water_level
	GameState.world_seed = SEED
	GameState.water_level = TERRAIN.sea_level


func after_test() -> void:
	GameState.world_seed = _saved_seed
	GameState.water_level = _saved_water


func _all() -> Array[Resource]:
	var out: Array[Resource] = [BIRDS, EAGLE, VULTURE]
	out.append_array(KINDS)
	return out


# Bounding box of the body (with [param wings] false) or of the open wings.
func _box(mesh: Mesh, wings: bool) -> AABB:
	var arrays := mesh.surface_get_arrays(0)
	var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var limbs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var out := AABB()
	var first := true
	for i in at.size():
		if (roundi(limbs[i].x) == WING) == wings:
			out = AABB(at[i], Vector3.ZERO) if first else out.expand(at[i])
			first = false
	return out


func test_birds_have_their_size_and_wings_as_wide_as_their_kind() -> void:
	var sizes := {  # height of the body, span of the wings (m)
		BIRDS: Vector2(0.125, 0.3),
		EAGLE: Vector2(0.21, 2.1),
		VULTURE: Vector2(0.26, 2.4),
		OWL: Vector2(0.37, 0.82),
		KINGFISHER: Vector2(0.18, 0.34),
		HERON: Vector2(0.98, 1.6),
		DUCK: Vector2(0.25, 0.8),
		SWAN: Vector2(0.87, 2.06),
		CHICKEN: Vector2(0.35, 0.49),
	}
	for bird in _all():
		var scene: PackedScene = bird.get(&"model")
		for light: bool in [false, true]:
			var mesh := CritterModel.mesh_in(scene, light)
			var count := (mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
			assert_int(count / 3).is_between(300 if light else 1200, 620 if light else 2100)
			var body := _box(mesh, false).size
			var wings := _box(mesh, true).size
			assert_float(body.y).is_equal_approx(sizes[bird].x, sizes[bird].x * 0.15)
			assert_float(wings.x).is_equal_approx(sizes[bird].y, sizes[bird].y * 0.1)
	for kind: CritterKind in [OWL, KINGFISHER, HERON, CHICKEN]:  # they stand on their origin
		var feet := _box(CritterModel.mesh_of(kind), false).position.y
		assert_float(feet).is_between(-0.03, 0.01)
	for kind: CritterKind in [DUCK, SWAN]:  # they float, their feet under the water
		assert_float(_box(CritterModel.mesh_of(kind), false).position.y).is_less(-0.05)


func test_motion_settings_are_uniforms_of_the_shader() -> void:
	var known: Array[String] = []
	for uniform: Dictionary in preload("res://shaders/winged.gdshader").get_shader_uniform_list():
		known.append(uniform.name)
	for bird in _all():
		var motion: Dictionary = bird.get(&"model_motion")
		assert_array(motion.keys()).contains([&"shoulder", &"neck"])
		for setting: StringName in motion:
			assert_array(known).contains([String(setting)])
	assert_int(BIRDS.palette.size()).is_less_equal(8)  # tints in the shader


func test_flight_packs_what_the_shader_reads() -> void:
	var perched := CritterModel.flight(0.0, 7.3, false, -1.0, 3)
	assert_float(perched.r).is_equal(0.0)
	assert_float(perched.g).is_between(0.0, 0.999)
	assert_float(perched.b).is_equal(-1.0)
	assert_float(perched.a).is_equal(3.0)
	assert_float(CritterModel.flight(1.0, 7.3, true).g).is_equal_approx(perched.g + 1.0, 1e-4)


func test_wings_open_taking_off_and_fold_landing() -> void:
	assert_float(CritterModel.wings_at(0.0, 2.0)).is_equal(0.0)
	assert_float(CritterModel.wings_at(0.5, 2.0)).is_equal(1.0)
	assert_float(CritterModel.wings_at(0.98, 2.0)).is_between(0.05, 0.6)
	assert_float(CritterModel.wings_at(1.0, 2.0)).is_equal(0.0)


func test_a_flock_is_drawn_near_or_far_and_pecks_only_on_the_ground() -> void:
	var player: Node3D = auto_free(Node3D.new())
	add_child(player)
	var flocks: BirdFlocks = auto_free(BirdFlocks.new())
	flocks.settings = BIRDS
	flocks.terrain = TERRAIN
	flocks.player = player
	add_child(flocks)
	flocks.set_process(false)
	flocks.set_physics_process(false)
	flocks._add_flock(Vector2i.ZERO, [5, 2, Vector2(20.0, 20.0)])
	player.global_position = flocks.position_of(0)
	flocks.draw()
	assert_int(flocks._model.near.visible_instance_count).is_equal(5)
	var data := flocks._look_of(0)
	assert_float(data.r).is_equal(0.0)  # wings folded
	assert_float(data.b).is_equal(0.0)  # on the ground: it pecks
	assert_float(data.a).is_equal(2.0)  # its flock's colour
	flocks._f_on_tree[0] = 1
	assert_float(flocks._look_of(0).b).is_equal(-1.0)  # in a tree: it only looks about
	player.global_position += Vector3(100.0, 0.0, 0.0)
	flocks.draw()
	assert_int(flocks._model.near.visible_instance_count).is_equal(0)
	assert_int(flocks._model.far.visible_instance_count).is_equal(5)


func test_a_scared_duck_flaps_along_the_water() -> void:
	var system: CritterSystem = auto_free(CritterSystem.new())
	system.kinds = [DUCK] as Array[CritterKind]
	system.settings = SETTINGS
	system.terrain = TERRAIN
	add_child(system)
	system.set_process(false)
	system.set_physics_process(false)
	var lake: Array[Vector2i] = []
	for x in range(-2, 3):
		for z in range(-2, 3):
			lake.append(LAKE_CHUNK + Vector2i(x, z))
	system.sync(lake)
	assert_int(system.count()).is_greater(0)
	assert_float(system._wings_of(0, DUCK)).is_equal(0.0)
	system._state[0] = CritterSystem.State.FLEE
	system._t[0] = 0.2
	assert_float(system._wings_of(0, DUCK)).is_equal(1.0)
