## Tests for critters with a model ([CritterModel]): the files' two meshes, their size and the
## data that moves their limbs, and the system drawing near ones in full and far ones lighter.
extends GdUnitTestSuite

const TERRAIN: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const SETTINGS: CritterSettings = preload("res://data/critters/system.tres")
const RABBIT: CritterKind = preload("res://data/critters/rabbit.tres")
const HARE: CritterKind = preload("res://data/critters/desert_hare.tres")
const MARMOT: CritterKind = preload("res://data/critters/marmot.tres")
const HEDGEHOG: CritterKind = preload("res://data/critters/hedgehog.tres")
const SQUIRREL: CritterKind = preload("res://data/critters/squirrel.tres")
const OTTER: CritterKind = preload("res://data/critters/otter.tres")
const BEAVER: CritterKind = preload("res://data/critters/beaver.tres")
const MODELLED: Array[CritterKind] = [RABBIT, HARE, MARMOT, HEDGEHOG, SQUIRREL, OTTER, BEAVER]
const FROG: CritterKind = preload("res://data/critters/frog.tres")
const SEED: int = 12345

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


func _triangles(mesh: Mesh) -> int:
	return (mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3


func test_models_have_a_full_and_a_lighter_mesh() -> void:
	for kind in MODELLED:
		var full := CritterModel.mesh_of(kind)
		var light := CritterModel.mesh_of(kind, true)
		assert_int(_triangles(full)).is_between(800, 2000)
		assert_int(_triangles(light)).is_less(450)
		for mesh: Mesh in [full, light]:
			var box := mesh.get_aabb()
			assert_float(box.position.y).is_equal_approx(0.0, 0.005)  # stands on its origin
			assert_float(box.size.y).is_between(0.1, 0.5)
			assert_float(box.size.z).is_greater(box.size.x)
		assert_float(light.get_aabb().size.y).is_equal_approx(full.get_aabb().size.y, 0.02)


func test_kinds_without_a_model_keep_their_mesh_built_in_code() -> void:
	assert_object(FROG.model).is_null()
	assert_object(CritterModel.mesh_of(FROG)).is_not_null()


func test_vertices_say_what_moves_them() -> void:
	for kind in MODELLED:
		var arrays := CritterModel.mesh_of(kind).surface_get_arrays(0)
		var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var limbs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var seen := {}
		for i in at.size():
			var limb := roundi(limbs[i].x)
			seen[limb] = true
			if at[i].y < 0.008 and not (kind == BEAVER and limb == 4):  # its tail drags
				assert_int(limb).is_between(1, 2)  # what touches the ground is a foot
		var nose := 0
		for i in at.size():
			nose = i if at[i].z < at[nose].z else nose
		assert_float(colours[nose].a).is_less(0.05)  # the nose goes with the head
		assert_bool(seen.has(0) and seen.has(1) and seen.has(2)).is_true()
		assert_bool(seen.has(4)).is_equal(kind in [MARMOT, SQUIRREL, OTTER, BEAVER])  # a tail
		assert_bool(seen.has(5)).is_equal(kind == HEDGEHOG)  # spines


func test_motion_settings_are_uniforms_of_the_shader() -> void:
	var known: Array[String] = []
	for uniform: Dictionary in preload("res://shaders/critter.gdshader").get_shader_uniform_list():
		known.append(uniform.name)
	for kind in MODELLED:
		for setting: StringName in kind.model_motion:
			assert_array(known).contains([String(setting)])


func test_motion_packs_what_the_shader_reads() -> void:
	var walking := CritterModel.motion(0.4, 0.45, 38.3, false, 0.0)
	assert_float(walking.g).is_equal_approx(0.45, 1e-4)
	assert_float(walking.b).is_between(0.0, 0.999)
	assert_float(CritterModel.motion(1.0, 1.0, 38.3, false, 0.0).g).is_equal(0.0)  # it has landed
	var swimming := CritterModel.motion(0.4, 0.45, 38.3, true, -1.0)
	assert_float(swimming.b).is_equal_approx(walking.b + 1.0, 1e-4)
	assert_float(swimming.a).is_equal(-1.0)


func test_moods_ease_in_and_a_scared_hedgehog_curls_up() -> void:
	var system: CritterSystem = auto_free(CritterSystem.new())
	system.kinds = [HEDGEHOG] as Array[CritterKind]
	system.settings = SETTINGS
	system.terrain = TERRAIN
	add_child(system)
	system.set_physics_process(false)
	system.set_process(false)
	for coord in 40:
		system.sync([Vector2i(coord, 0)] as Array[Vector2i])
		if system.count() > 0:
			break
	assert_int(system.count()).is_greater(0)
	system._out.fill(1)
	assert_float(system._mood_of(0, HEDGEHOG, false)).is_equal(0.0)
	system._state[0] = CritterSystem.State.FLEE
	assert_float(system._mood_of(0, HEDGEHOG, false)).is_equal(1.0)
	system.advance_hops(0.1)
	system.draw()
	assert_float(system._mood[0]).is_between(0.1, 0.9)
	for frame in 5:
		system.advance_hops(0.1)
		system.draw()
	assert_float(system._mood[0]).is_equal(1.0)


func test_near_ones_are_drawn_in_full_and_far_ones_lighter() -> void:
	var saved_seed := GameState.world_seed
	var saved_water := GameState.water_level
	GameState.world_seed = 12345
	GameState.water_level = TERRAIN.sea_level
	var player: Node3D = auto_free(Node3D.new())
	add_child(player)
	var system: CritterSystem = auto_free(CritterSystem.new())
	system.kinds = [RABBIT] as Array[CritterKind]
	system.settings = SETTINGS
	system.terrain = TERRAIN
	system.player = player
	add_child(system)
	system.set_physics_process(false)
	system.set_process(false)
	var coords: Array[Vector2i] = []
	for x in range(-2, 3):
		for z in range(-2, 3):
			coords.append(Vector2i(x, z))
	system.sync(coords)
	assert_int(system.count()).is_greater(1)
	player.position = system.position_of(0) + Vector3(3.0, 0.0, 0.0)
	var close := 0
	for i in system.count():
		var away := system.position_of(i).distance_to(player.position)
		close += 1 if away <= SETTINGS.light_model_distance else 0
	system.draw()
	var model: CritterModel = system._models[0]
	assert_int(close).is_greater(0)
	assert_int(model.near.visible_instance_count).is_equal(close)
	assert_int(model.far.visible_instance_count).is_equal(system.count() - close)
	system.draw()  # each frame starts afresh
	assert_int(model.near.visible_instance_count).is_equal(close)
	GameState.world_seed = saved_seed
	GameState.water_level = saved_water
