## Tests for young animals (Phase 22): planned after the adults, each by its mother; spawned
## smaller with her, never without her; keeping to her side, grazing and resting when she
## does, and still fleeing and meeting the player on their own.
extends GdUnitTestSuite

const SETTINGS: FaunaSettings = preload("res://data/fauna/director.tres")
const TERRAIN: String = "res://data/world/terrain_settings.tres"
const AGENT_SCENE: String = "res://scenes/fauna/fauna_agent.tscn"
const DEER: FaunaSpecies = preload("res://data/fauna/deer.tres")
const STAG: FaunaSpecies = preload("res://data/fauna/stag.tres")
const SEED: int = 12345

var _saved_seed: int
var _saved_water: float


func before_test() -> void:
	_saved_seed = GameState.world_seed
	_saved_water = GameState.water_level
	GameState.world_seed = SEED
	GameState.water_level = -INF


func after_test() -> void:
	GameState.world_seed = _saved_seed
	GameState.water_level = _saved_water


func _biome(species: FaunaSpecies) -> BiomeDefinition:
	var biome := (load("res://data/biomes/meadow.tres") as BiomeDefinition).duplicate()
	var entry := FaunaEntry.new()
	entry.species = species
	var entries: Array[FaunaEntry] = [entry]
	biome.fauna = entries
	biome.fauna_chance = 1.0
	return biome


func _floor() -> void:
	var body: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 400)
	shape.shape = box
	shape.position.y = -0.5
	body.add_child(shape)
	add_child(body)


func _agent(at: Vector3, agent_seed: int, mother: FaunaAgent = null) -> FaunaAgent:
	var agent: FaunaAgent = auto_free(load(AGENT_SCENE).instantiate())
	agent.fauna = DEER
	agent.decision_seed = agent_seed
	agent.position = at
	if mother != null:
		agent.young = true
		agent.mother = mother
	add_child(agent)
	return agent


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _state(agent: FaunaAgent) -> StringName:
	return agent.state_machine.current_state_name()


func test_species_with_young_are_valid_and_fit_under_the_cap() -> void:
	var with_young := 0
	for path in DirAccess.get_files_at("res://data/fauna"):
		var species := load("res://data/fauna/" + path) as FaunaSpecies
		if species == null:
			continue
		assert_bool(species.is_valid()).is_true()
		assert_int(species.largest_herd()).is_less_equal(SETTINGS.max_agents)
		with_young += int(species.young_chance > 0.0)
	assert_int(with_young).is_greater_equal(6)
	assert_float(STAG.young_chance).is_equal(0.0)  # a lone stag brings none


func test_young_are_planned_after_the_adults_by_their_mother() -> void:
	var biome := _biome(DEER)
	var herds_with_young := 0
	for i in 200:
		var herd := FaunaPlan.roll(Vector2i(i, 3), 64.0, biome, SEED, 12.0)
		var adults := 0
		var young := 0
		for spawn: Array in herd:
			var mother: int = spawn[3]
			if mother < 0:
				assert_int(young).is_equal(0)  # every adult comes first
				adults += 1
				continue
			young += 1
			assert_int(mother).is_between(0, adults - 1)
			var near: Vector2 = herd[mother][1]
			assert_float((spawn[1] as Vector2).distance_to(near)).is_less_equal(
				FaunaPlan.YOUNG_SPREAD + 1e-3
			)
		assert_int(adults).is_between(DEER.herd_size.x, DEER.herd_size.y)
		if young > 0:
			herds_with_young += 1
			assert_int(young).is_between(DEER.young_count.x, DEER.young_count.y)
	assert_int(herds_with_young).is_between(50, 110)  # young_chance 0.4 of 200
	# Same chunk, same young; no young for a species without.
	var a := FaunaPlan.roll(Vector2i(7, 3), 64.0, biome, SEED, 12.0)
	var b := FaunaPlan.roll(Vector2i(7, 3), 64.0, biome, SEED, 12.0)
	assert_int(a.size()).is_equal(b.size())
	for i in a.size():
		assert_vector(a[i][1]).is_equal(b[i][1])
		assert_int(a[i][3]).is_equal(b[i][3])
	for i in 50:
		for spawn: Array in FaunaPlan.roll(Vector2i(i, 9), 64.0, _biome(STAG), SEED, 12.0):
			assert_int(spawn[3]).is_equal(-1)


func test_young_spawn_small_with_their_mother_and_never_without_her() -> void:
	_floor()
	var player: Node3D = auto_free(Node3D.new())
	player.position = Vector3(150, 0, 150)
	add_child(player)
	var director: FaunaDirector = auto_free(FaunaDirector.new())
	director.settings = SETTINGS
	var terrain := (load(TERRAIN) as TerrainSettings).duplicate()
	director.terrain = terrain
	director.agent_scene = load(AGENT_SCENE)
	director.player = player
	add_child(director)
	var herd := FaunaHerd.new()
	var mother: FaunaAgent = director.call(
		&"_spawn", [DEER, Vector2(10, 10), 11, -1], Vector2i.ZERO, herd
	)
	herd.add(mother, 0)
	var calf: FaunaAgent = director.call(
		&"_spawn", [DEER, Vector2(11, 10), 12, 0], Vector2i.ZERO, herd
	)
	herd.add(calf, 1)
	assert_object(calf).is_not_null()
	assert_bool(calf.young).is_true()
	assert_object(calf.mother).is_same(mother)
	assert_float(calf.size_scale()).is_equal(DEER.young_scale)
	assert_vector(calf.model_root.scale).is_equal_approx(
		Vector3.ONE * DEER.young_scale, Vector3.ONE * 1e-4
	)
	var adult_capsule := (mother.get_node("CollisionShape3D") as CollisionShape3D).shape
	var young_capsule := (calf.get_node("CollisionShape3D") as CollisionShape3D).shape
	assert_float((young_capsule as CapsuleShape3D).radius).is_less(
		(adult_capsule as CapsuleShape3D).radius
	)
	assert_bool(mother.young).is_false()
	assert_float(mother.size_scale()).is_equal(1.0)
	# A young one whose mother did not spawn is left out.
	var orphan: Variant = director.call(
		&"_spawn", [DEER, Vector2(12, 10), 13, 5], Vector2i.ZERO, herd
	)
	assert_object(orphan).is_null()


func test_young_choice_keeps_to_the_mother_but_not_in_a_scare() -> void:
	var w := FaunaDecision.WANDER
	assert_str(FaunaDecision.young_choice(w, FaunaDecision.WANDER, 1.0)).is_equal("TagAlong")
	assert_str(FaunaDecision.young_choice(w, FaunaDecision.GRAZE, 1.0)).is_equal("Graze")
	assert_str(FaunaDecision.young_choice(w, FaunaDecision.REST, 1.0)).is_equal("Rest")
	assert_str(FaunaDecision.young_choice(FaunaDecision.REST, FaunaDecision.REST, 9.0)).is_equal(
		"TagAlong"
	)  # too far: back to her first
	for own in FaunaDecision.OWN_CHOICES:
		assert_str(FaunaDecision.young_choice(own, FaunaDecision.REST, 9.0)).is_equal(own)


func test_a_young_one_tags_along_and_rests_when_its_mother_does() -> void:
	_floor()
	var mother := _agent(Vector3(0, 0.1, 0), 21)
	var calf := _agent(Vector3(1.5, 0.1, 0), 22, mother)
	await _frames(3)
	# She walks off 14 m: it follows and stays close.
	mother.state_machine.transition_to(FaunaDecision.WANDER)
	(mother.state_machine.get_state(FaunaDecision.WANDER) as FaunaWanderState).set_target(
		Vector3(14, 0, 0)
	)
	var farthest := 0.0
	for i in 360:
		await get_tree().physics_frame
		if _state(mother) != FaunaDecision.WANDER:
			mother.state_machine.transition_to(FaunaDecision.WANDER)
			(mother.state_machine.get_state(FaunaDecision.WANDER) as FaunaWanderState).set_target(
				Vector3(14, 0, 0)
			)
		if i > 120:
			farthest = maxf(farthest, calf.horizontal_distance_to(mother.global_position))
	assert_float(calf.global_position.x).is_greater(6.0)
	assert_float(farthest).is_less(FaunaDecision.YOUNG_STRAY + 2.0)
	# She lies down: it lies down by her.
	mother.state_machine.transition_to(FaunaDecision.REST)
	(mother.state_machine.get_state(FaunaDecision.REST) as FaunaRestState).enter(&"")
	var rested := false
	for i in 120:
		await get_tree().physics_frame
		if _state(mother) != FaunaDecision.REST:
			mother.state_machine.transition_to(FaunaDecision.REST)
		rested = rested or _state(calf) == FaunaDecision.REST
	assert_bool(rested).is_true()


func test_a_young_one_without_its_mother_lives_on_alone() -> void:
	_floor()
	var mother := _agent(Vector3(0, 0.1, 0), 31)
	var calf := _agent(Vector3(1.5, 0.1, 0), 32, mother)
	await _frames(3)
	mother.queue_free()
	await _frames(3)
	assert_object(calf.mother_here()).is_null()
	await _frames(30)  # its current bout ends at the next brain tick
	var seen := {}
	for i in 200:
		await get_tree().physics_frame
		seen[_state(calf)] = true
	assert_bool(seen.has(FaunaDecision.TAG_ALONG)).is_false()
	assert_bool(calf.young).is_true()  # still small


func test_a_mother_gone_while_her_herd_spawns_is_not_found() -> void:
	_floor()
	var herd := FaunaHerd.new()
	var mother := _agent(Vector3.ZERO, 1)
	herd.add(mother, 0)
	assert_object(herd.member_at(0)).is_same(mother)
	mother.free()
	assert_object(herd.member_at(0)).is_null()
