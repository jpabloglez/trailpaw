## Tests for critters with a model ([CritterModel]): the files' two meshes, their size and the
## data that moves their limbs, and the system drawing near ones in full and far ones lighter.
extends GdUnitTestSuite

const TERRAIN: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const SETTINGS: CritterSettings = preload("res://data/critters/system.tres")
const RABBIT: CritterKind = preload("res://data/critters/rabbit.tres")
const HARE: CritterKind = preload("res://data/critters/desert_hare.tres")
const FROG: CritterKind = preload("res://data/critters/frog.tres")


func _triangles(mesh: Mesh) -> int:
	return (mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3


func test_models_have_a_full_and_a_lighter_mesh() -> void:
	for kind: CritterKind in [RABBIT, HARE]:
		var full := CritterModel.mesh_of(kind)
		var light := CritterModel.mesh_of(kind, true)
		assert_int(_triangles(full)).is_between(800, 1800)
		assert_int(_triangles(light)).is_less(450)
		for mesh: Mesh in [full, light]:
			var box := mesh.get_aabb()
			assert_float(box.position.y).is_equal_approx(0.0, 0.005)  # stands on its origin
			assert_float(box.size.y).is_between(0.28, 0.5)
			assert_float(box.size.z).is_greater(box.size.x)
		assert_float(light.get_aabb().size.y).is_equal_approx(full.get_aabb().size.y, 0.02)


func test_kinds_without_a_model_keep_their_mesh_built_in_code() -> void:
	assert_object(FROG.model).is_null()
	assert_object(CritterModel.mesh_of(FROG)).is_not_null()


func test_vertices_say_what_moves_them() -> void:
	for kind: CritterKind in [RABBIT, HARE]:
		var arrays := CritterModel.mesh_of(kind).surface_get_arrays(0)
		var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var limbs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var seen := {}
		for i in at.size():
			var limb := roundi(limbs[i].x)
			seen[limb] = true
			if at[i].y < 0.008:  # what touches the ground is a foot
				assert_int(limb).is_between(1, 2)
			if at[i].z < kind.model_neck.y - 0.09:  # the muzzle goes with the head
				assert_float(colours[i].a).is_less(0.05)
		assert_int(seen.size()).is_equal(4)  # body, fore legs, hind legs, ears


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
