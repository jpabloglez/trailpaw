## Tests for grass that bends (Phase 24): who bends it, the shader uniforms, floating-origin
## shifts and which plants give way.
extends GdUnitTestSuite

const SETTINGS_PATH: String = "res://data/world/grass_bend.tres"
const TERRAIN_PATH: String = "res://data/world/terrain_settings.tres"
const AGENT_SCENE: String = "res://scenes/fauna/fauna_agent.tscn"
const BENDING: Array[StringName] = [
	&"grass",
	&"grass_large",
	&"grass_leafs",
	&"grass_leafsLarge",
	&"dry_grass",
	&"reeds",
	&"cattails",
	&"flower_redA",
	&"flower_yellowA",
	&"flower_purpleA",
	&"plant_flatTall",
	&"plant_flatShort",
]


## Animals to choose from, without spawning any.
class FakeDirector:
	extends FaunaDirector
	var list: Array[FaunaAgent] = []

	func _ready() -> void:
		set_process(false)

	func agents() -> Array[FaunaAgent]:
		return list


class FakeKeeper:
	extends CompanionKeeper
	var friend: FaunaAgent

	func _ready() -> void:
		set_physics_process(false)

	func companion() -> FaunaAgent:
		return friend


var _bender: GrassBender
var _player: Node3D
var _director: FakeDirector
var _keeper: FakeKeeper
var _quality: QualityPreset


func before_test() -> void:
	_quality = Settings.quality
	Settings.quality = load("res://data/quality/medium.tres")
	_player = auto_free(Node3D.new())
	add_child(_player)
	_director = auto_free(FakeDirector.new())
	add_child(_director)
	_keeper = auto_free(FakeKeeper.new())
	add_child(_keeper)
	_bender = auto_free(GrassBender.new())
	_bender.settings = load(SETTINGS_PATH)
	_bender.player = _player
	_bender.director = _director
	_bender.keeper = _keeper
	_bender.set_process(false)
	add_child(_bender)
	_bender.set_process(false)


func after_test() -> void:
	Settings.quality = _quality


## A real animal that does nothing.
func _still_agent() -> FaunaAgent:
	var agent := (load(AGENT_SCENE) as PackedScene).instantiate() as FaunaAgent
	agent.fauna = load("res://data/fauna/deer.tres")
	agent.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(agent)
	return agent


func _animal(x: float) -> FaunaAgent:
	var agent: FaunaAgent = auto_free(_still_agent())
	agent.global_position = Vector3(x, 0.0, 0.0)
	agent.reset_physics_interpolation()
	_director.list.append(agent)
	return agent


## Chooses and lets every fade end.
func _settle() -> void:
	_bender.choose()
	for i in 4:
		_bender.update(10.0)


func _present() -> Array[Node3D]:
	var present: Array[Node3D] = []
	for i in GrassBender.ANIMAL_SLOTS:
		if _bender.animal_at(i) != null:
			present.append(_bender.animal_at(i))
	return present


func test_the_settings_are_valid() -> void:
	var settings := load(SETTINGS_PATH) as GrassBendSettings
	assert_array(settings.get_validation_errors()).is_empty()
	assert_array(GrassBendSettings.new().get_validation_errors()).has_size(3)


func test_the_fox_always_bends_the_grass() -> void:
	_player.global_position = Vector3(3.0, 1.0, -2.0)
	_player.reset_physics_interpolation()
	_settle()
	var radius := _bender.settings.radius
	assert_vector(_bender.value(0)).is_equal(Vector4(3.0, 1.0, -2.0, radius))
	assert_vector(_bender.value(1)).is_equal(Vector4.ZERO)


func test_the_three_nearest_animals_are_chosen() -> void:
	var far := _animal(12.0)
	var near := [_animal(3.0), _animal(9.0), _animal(-5.0)]
	_animal(_bender.settings.animal_range + 5.0)
	_settle()
	assert_array(_present()).contains_exactly_in_any_order(near)
	assert_array(_present()).not_contains([far])


func test_animals_out_of_range_bend_nothing() -> void:
	_animal(_bender.settings.animal_range + 1.0)
	_settle()
	assert_array(_present()).is_empty()


func test_the_companion_comes_first() -> void:
	for x: float in [2.0, 3.0, 4.0]:
		_animal(x)
	_keeper.friend = _animal(10.0)
	_settle()
	assert_array(_present()).contains([_keeper.friend])
	assert_array(_present()).has_size(3)


func test_in_low_quality_only_the_fox_bends_it() -> void:
	_animal(2.0)
	Settings.quality = load("res://data/quality/low.tres")
	_settle()
	assert_array(_present()).is_empty()
	assert_float(_bender.value(0).w).is_greater(0.0)


func test_animals_fade_in_and_out() -> void:
	var animal := _animal(2.0)
	_bender.choose()
	_bender.update(0.0)
	assert_object(_bender.animal_at(0)).is_same(animal)
	assert_float(_bender.value(1).w).is_equal(0.0)
	_bender.update(_bender.settings.fade_seconds * 0.5)
	assert_float(_bender.value(1).w).is_equal_approx(_bender.settings.radius * 0.5, 1e-4)
	_director.list.clear()
	_bender.choose()
	_bender.update(_bender.settings.fade_seconds * 0.25)
	assert_float(_bender.value(1).w).is_equal_approx(_bender.settings.radius * 0.25, 1e-4)
	_bender.update(_bender.settings.fade_seconds)
	assert_object(_bender.animal_at(0)).is_null()
	assert_vector(_bender.value(1)).is_equal(Vector4.ZERO)


func test_an_animal_that_is_removed_leaves_its_place() -> void:
	var gone := _still_agent()
	_director.list.append(gone)
	_settle()
	assert_array(_present()).has_size(1)
	_director.list.clear()
	gone.free()
	_bender.update(0.1)
	assert_array(_present()).is_empty()
	assert_vector(_bender.value(1)).is_equal(Vector4.ZERO)


func test_the_uniforms_follow_an_origin_shift_at_once() -> void:
	_player.global_position = Vector3(130.0, 2.0, -64.0)
	_player.reset_physics_interpolation()
	_settle()
	EventBus.origin_shifted.emit(Vector3(128.0, 0.0, -64.0))
	assert_vector(_bender.value(0)).is_equal(Vector4(2.0, 2.0, 0.0, _bender.settings.radius))
	# Places without anybody stay empty.
	assert_vector(_bender.value(1)).is_equal(Vector4.ZERO)


func test_leaving_the_world_leaves_no_bent_grass() -> void:
	_settle()
	remove_child(_bender)
	assert_vector(_bender.value(0)).is_equal(Vector4.ZERO)
	add_child(_bender)


func test_the_uniforms_are_declared() -> void:
	var code := (load("res://shaders/foliage_motion.gdshaderinc") as ShaderInclude).code
	for param in GrassBender.PARAMS:
		var entry: Dictionary = ProjectSettings.get_setting("shader_globals/%s" % param)
		assert_str(entry["type"]).is_equal("vec4")
		assert_str(code).contains("global uniform vec4 %s" % param)


func test_only_grass_like_plants_bend() -> void:
	var library := VegetationLibrary.new((load(TERRAIN_PATH) as TerrainSettings).biomes)
	var bending: Array[StringName] = []
	for id: StringName in library.ids():
		if library.drop_ids().has(id):
			continue
		var type := load("res://data/vegetation/%s.tres" % id) as VegetationType
		var mat := library.mesh_for(id).surface_get_material(0) as ShaderMaterial
		assert_float(mat.get_shader_parameter("bend")).is_equal(type.bend)
		if type.bend > 0.0:
			bending.append(id)
	assert_array(bending).contains_exactly_in_any_order(BENDING)


func test_a_plant_with_collision_cannot_bend() -> void:
	var type := (load("res://data/vegetation/tree_oak.tres") as VegetationType).duplicate()
	assert_array(type.get_validation_errors()).is_empty()
	type.bend = 0.5
	assert_array(type.get_validation_errors()).has_size(1)


func test_the_world_has_a_bender() -> void:
	var state := (load("res://scenes/main/world.tscn") as PackedScene).get_state()
	var names: Array[StringName] = []
	for i in state.get_node_count():
		names.append(state.get_node_name(i))
	assert_array(names).contains([&"GrassBender"])
