## Tests for the models of the cold-blooded animals and insects: their size, the limbs, fins and
## wings that move, the settings the shaders read, and insects drawn near and far.
extends GdUnitTestSuite

const FROG: CritterKind = preload("res://data/critters/frog.tres")
const TURTLE: CritterKind = preload("res://data/critters/turtle.tres")
const LIZARD: CritterKind = preload("res://data/critters/lizard.tres")
const FISH: CritterKind = preload("res://data/critters/fish.tres")
const BUTTERFLIES: FlitterKind = preload("res://data/critters/butterflies.tres")
const DRAGONFLIES: FlitterKind = preload("res://data/critters/dragonflies.tres")
const SMALL_LIFE: SmallLifeSettings = preload("res://data/critters/small_life.tres")
const WALKERS: Array[CritterKind] = [FROG, TURTLE, LIZARD]
const INSECTS: Array[FlitterKind] = [BUTTERFLIES, DRAGONFLIES]


func _limbs(mesh: Mesh) -> Array:
	var seen := {}
	for limb in mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2] as PackedVector2Array:
		seen[roundi(limb.x)] = true
	var out := seen.keys()
	out.sort()
	return out


func _uniforms(shader: Shader) -> Array[String]:
	var out: Array[String] = []
	for uniform: Dictionary in shader.get_shader_uniform_list():
		out.append(uniform.name)
	return out


func test_they_have_their_size_up_close_and_far_away() -> void:
	var sizes := {  # width, height, length (m)
		FROG.model: Vector3(0.11, 0.075, 0.10),
		TURTLE.model: Vector3(0.29, 0.118, 0.41),
		LIZARD.model: Vector3(0.15, 0.057, 0.36),
		FISH.model: Vector3(0.09, 0.14, 0.33),
		BUTTERFLIES.model: Vector3(0.10, 0.012, 0.077),
		DRAGONFLIES.model: Vector3(0.094, 0.011, 0.073),
		SMALL_LIFE.firefly_model: Vector3(0.0107, 0.0076, 0.028),
	}
	for scene: PackedScene in sizes:
		for light: bool in [false, true]:
			var mesh := CritterModel.mesh_in(scene, light)
			var count := (mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
			assert_int(count / 3).is_between(200 if light else 600, 560 if light else 2400)
			var size := mesh.get_aabb().size
			var wanted: Vector3 = sizes[scene]
			for axis in 3:
				assert_float(size[axis]).is_equal_approx(wanted[axis], wanted[axis] * 0.2)


func test_walkers_stand_on_their_feet_and_the_others_float() -> void:
	for kind in WALKERS:
		var mesh := CritterModel.mesh_of(kind)
		assert_float(mesh.get_aabb().position.y).is_equal_approx(0.0, 0.004)
		assert_array(_limbs(mesh)).is_equal([0, 1, 2])
		var arrays := mesh.surface_get_arrays(0)
		var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var limbs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		for i in at.size():
			if at[i].y < 0.004 and not (kind == LIZARD and at[i].z > 0.1):  # its tail drags
				assert_int(roundi(limbs[i].x)).is_between(1, 2)
	assert_array(_limbs(CritterModel.mesh_of(FISH))).is_equal([0])
	for kind in INSECTS:
		assert_array(_limbs(CritterModel.mesh_in(kind.model))).is_equal([0, 6])


func test_motion_settings_are_uniforms_of_their_shader() -> void:
	var skins := _uniforms(preload("res://shaders/critter.gdshader"))
	for kind: CritterKind in [FROG, TURTLE, LIZARD, FISH]:
		assert_dict(kind.model_motion).is_not_empty()
		for setting: StringName in kind.model_motion:
			assert_array(skins).contains([String(setting)])
	var wings := _uniforms(preload("res://shaders/winged.gdshader"))
	for kind in INSECTS:
		assert_int(kind.palette.size()).is_between(1, 8)  # tints in the shader
		for setting: StringName in kind.model_motion:
			assert_array(wings).contains([String(setting)])


func test_insects_are_drawn_flying_in_their_colour_near_and_far() -> void:
	var player: Node3D = auto_free(Node3D.new())
	add_child(player)
	var butterflies: Flitters = auto_free(Flitters.new())
	butterflies.kind = BUTTERFLIES
	butterflies.player = player
	butterflies.spot_source = func() -> PackedVector3Array: return PackedVector3Array()
	add_child(butterflies)
	butterflies.set_process(false)
	butterflies._spots = PackedVector3Array()
	for i in BUTTERFLIES.spots_per_flier * 4:
		butterflies._spots.append(Vector3(3.0, 0.0, 0.0))
	butterflies._balance(Vector3.ZERO)
	assert_int(butterflies.count()).is_equal(4)
	butterflies.draw()
	assert_int(butterflies._model.near.visible_instance_count).is_equal(4)
	assert_int(butterflies._model.far.visible_instance_count).is_equal(0)
	for i in 4:
		var look := butterflies._look_of(i)
		assert_float(look.r).is_equal(1.0)  # wings open
		assert_int(roundi(look.a)).is_between(0, BUTTERFLIES.palette.size() - 1)
	player.position = Vector3(20.0, 0.0, 0.0)
	butterflies.draw()
	assert_int(butterflies._model.near.visible_instance_count).is_equal(0)
	assert_int(butterflies._model.far.visible_instance_count).is_equal(4)
