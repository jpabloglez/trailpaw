## Tests for the companion (Phase 23): only a grown friend can be invited, one at a time and
## never leaving its young alone; it leaves its herd and its director, keeps up with a running
## fox even if its species is slower, waits on the shore, lies down by the resting fox, turns up
## out of sight on dry ground when left behind, stands frozen beyond the solid ground, and is a
## wild animal again after goodbye, which must be held and never wins over food.
extends GdUnitTestSuite

const ANIMAL_SCENE: PackedScene = preload("res://scenes/player/animal.tscn")
const AGENT_SCENE: PackedScene = preload("res://scenes/fauna/fauna_agent.tscn")
const FRIENDSHIP: FriendshipSettings = preload("res://data/fauna/friendship.tres")
const COMPANION: CompanionSettings = preload("res://data/fauna/companion.tres")
const DIRECTOR: FaunaSettings = preload("res://data/fauna/director.tres")
const TERRAIN: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const BERRIES: InteractionDefinition = preload("res://data/interactions/greet.tres")

var _minutes: float
var _water: float
var _fox: Animal
var _director: FaunaDirector
var _friends: FriendshipTracker
var _keeper: CompanionKeeper
var _eye: Camera3D


func before_test() -> void:
	_minutes = GameState.game_minutes
	_water = GameState.water_level
	GameState.game_minutes = 600.0
	GameState.water_level = -INF
	_floor(Vector3(0, -0.5, 0), Vector3(600, 1, 600))
	_fox = auto_free(ANIMAL_SCENE.instantiate())
	_fox.position = Vector3(0, 0.05, 0)
	add_child(_fox)
	_fox.get_node("%PlayerInput").set_physics_process(false)
	_fox.movement.camera_relative = false
	_eye = auto_free(Camera3D.new())  # behind the fox, looking the way it faces (−Z)
	_eye.position = Vector3(0, 2, 5)
	add_child(_eye)
	_friends = auto_free(FriendshipTracker.new())
	_friends.settings = FRIENDSHIP
	add_child(_friends)
	_friends.friendship.from_dict({"trust": {"deer": 100, "shiba_inu": 100, "horse": 30}})
	_director = auto_free(FaunaDirector.new())
	_director.settings = DIRECTOR
	_director.terrain = TERRAIN.duplicate()
	_director.terrain.biomes = null  # nothing spawns by itself
	_director.agent_scene = AGENT_SCENE
	_director.player = _fox
	_director.friends = _friends
	add_child(_director)
	_keeper = auto_free(CompanionKeeper.new())
	_keeper.settings = COMPANION
	_keeper.director = _director
	_keeper.friends = _friends
	_keeper.player = _fox
	_keeper.camera = _eye
	add_child(_keeper)


func after_test() -> void:
	GameState.game_minutes = _minutes
	GameState.water_level = _water
	GameState.origin_chunk = Vector2i.ZERO


func _floor(at: Vector3, size: Vector3) -> StaticBody3D:
	var body: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.position = at
	body.add_child(shape)
	add_child(body)
	return body


# An animal of the director at [param at], in [param herd] if given.
func _animal(
	id: String, at: Vector3, herd: FaunaHerd = null, mother: FaunaAgent = null
) -> FaunaAgent:
	var agent := AGENT_SCENE.instantiate() as FaunaAgent
	agent.fauna = load("res://data/fauna/%s.tres" % id)
	agent.position = at + Vector3.UP * 0.1
	agent.young = mother != null
	agent.mother = mother
	_director.add_child(agent)
	_director.adopt(agent)
	if herd != null:
		herd.add(agent)
	return agent


func _state(agent: FaunaAgent) -> String:
	return String(agent.state_machine.current_state_name())


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


# A deer that already travels with the fox.
func _travelling(at: Vector3 = Vector3(0, 0, 3), id: String = "deer") -> FaunaAgent:
	var agent := _animal(id, at)
	await _ticks(2)
	assert_bool(_keeper.invite(agent)).is_true()
	return agent


func test_the_settings_are_valid() -> void:
	assert_array(COMPANION.get_validation_errors()).is_empty()
	for definition: InteractionDefinition in [FaunaSocial.INVITE, FaunaSocial.GOODBYE]:
		assert_array(definition.get_validation_errors()).is_empty()


func test_only_a_grown_friend_can_be_invited_one_at_a_time() -> void:
	var herd := FaunaHerd.new()
	var mother := _animal("deer", Vector3(5, 0, 0), herd)
	var young := _animal("deer", Vector3(6, 0, 0), herd, mother)
	var horse := _animal("horse", Vector3(9, 0, 0))
	await _ticks(2)
	assert_bool(_keeper.can_invite(young)).is_false()
	assert_bool(_keeper.can_invite(horse)).is_false()  # only familiar
	assert_bool(_keeper.can_invite(mother)).is_false()  # her young would be alone
	var aunt := _animal("deer", Vector3(7, 0, 0), herd)
	await _ticks(2)
	assert_bool(_keeper.invite(mother)).is_true()
	assert_object(young.mother).is_same(aunt)
	assert_object(mother.herd).is_null()
	assert_int(herd.size()).is_equal(2)
	assert_bool(_keeper.can_invite(aunt)).is_false()  # one at a time


func test_it_outlives_its_chunk_and_goes_back_to_the_wild_after_goodbye() -> void:
	var told: Array[String] = []
	var joined := func(id: StringName) -> void: told.append("joined " + id)
	var left := func(id: StringName) -> void: told.append("left " + id)
	EventBus.companion_joined.connect(joined)
	EventBus.companion_left.connect(left)
	var deer := await _travelling()
	var none: Array[Vector2i] = []
	_director.sync(none)  # every chunk is gone
	_director.update_agents()
	assert_bool(deer.is_queued_for_deletion()).is_false()
	assert_bool(_director.agents().has(deer)).is_false()
	_keeper.say_goodbye()
	EventBus.companion_joined.disconnect(joined)
	EventBus.companion_left.disconnect(left)
	assert_array(told).contains_exactly(["joined deer", "left deer"])
	assert_object(_keeper.companion()).is_null()
	assert_bool(_director.agents().has(deer)).is_true()
	assert_str(_state(deer)).is_equal("Wander")
	_director.sync(none)
	assert_bool(deer.is_queued_for_deletion()).is_true()  # as any other


func test_a_slow_species_keeps_up_with_a_running_fox() -> void:
	var shiba := await _travelling(Vector3(0, 0, 3), "shiba_inu")
	_fox.movement.move_input = Vector2(0, -1)
	_fox.movement.sprint = true
	var farthest := 0.0
	for i in 360:  # six seconds at 7.5 m/s; the shiba runs at 5.5 by itself
		await get_tree().physics_frame
		farthest = maxf(farthest, shiba.horizontal_distance_to(_fox.global_position))
	assert_float(_fox.global_position.z).is_less(-30.0)
	assert_float(farthest).is_less(9.0)
	var beside := shiba.global_position - _fox.global_position
	assert_float(absf(beside.x)).is_between(1.2, 4.0)  # at its side, not under the camera
	assert_float(absf(beside.z)).is_less(2.5)
	assert_str(_state(shiba)).is_equal("Companion")
	_fox.movement.move_input = Vector2.ZERO
	await _ticks(90)
	var yaw := shiba.rotation.y
	await _ticks(60)
	assert_float(absf(angle_difference(shiba.rotation.y, yaw))).is_less(0.05)  # no turning back
	assert_float(absf(angle_difference(shiba.rotation.y, _fox.rotation.y))).is_less(0.6)
	assert_float(shiba.horizontal_distance_to(_fox.global_position)).is_between(0.8, 4.5)
	assert_float(shiba.movement.horizontal_speed()).is_less(0.2)  # there, and calm


func test_ahead_of_its_place_it_goes_on_instead_of_turning_back() -> void:
	var state: FaunaCompanionState = auto_free(FaunaCompanionState.new())
	var forward := Vector3.FORWARD
	var place := Vector3(2.5, 0.0, 0.0)
	# The fox is stopping and it is 1.2 m ahead, a little to the side: on, almost straight.
	var on := state.way_to(Vector3(2.6, 0.0, -1.2), place, forward, 0.3)
	assert_float(on.normalized().dot(forward)).is_greater(0.99)
	assert_float(on.x).is_equal_approx(-0.1, 1e-4)  # still drifting to its side
	# Behind its place it heads for the point ahead of it, as before.
	var after := state.way_to(Vector3(0.0, 0.0, 3.0), place, forward, 4.0)
	assert_vector(after).is_equal_approx(Vector3(2.5, 0.0, -7.0), Vector3.ONE * 1e-4)


func test_no_fear_no_bedtime_while_travelling() -> void:
	var deer := await _travelling()
	GameState.game_minutes = 23.0 * 60.0
	deer.brain.alarm(5.0)
	deer.brain.tick(0.2)
	assert_str(_state(deer)).is_equal("Companion")
	_keeper.say_goodbye()
	assert_bool(deer.sleepy()).is_false()  # not at the fox's feet: it walks off first


func test_it_lies_down_by_the_resting_fox_and_gets_up_with_it() -> void:
	var deer := await _travelling()
	var state := deer.state_machine.get_state(&"Companion") as FaunaCompanionState
	await _ticks(20)
	deer.brain.set_physics_process(false)  # what it perceives is set by hand
	deer.brain.perception.player_state = &"Rest"
	deer.brain.perception.player_distance = 3.0
	await _ticks(60)
	assert_bool(state.is_lying()).is_true()
	assert_str(String(deer.animation.current_state())).is_equal("rest")
	deer.brain.perception.player_state = &"Idle"
	await _ticks(5)
	assert_bool(state.is_lying()).is_false()
	assert_str(String(deer.animation.current_state())).is_equal("locomotion")


func test_it_waits_on_the_shore_while_the_fox_swims() -> void:
	var deer := await _travelling(Vector3(40, 0, 0))
	GameState.water_level = 1.0  # deep water all round: no way on
	var state := deer.state_machine.get_state(&"Companion") as FaunaCompanionState
	deer.brain.set_physics_process(false)
	deer.brain.perception.player_state = &"Swim"
	deer.brain.perception.to_player = Vector3.LEFT
	deer.brain.perception.player_distance = 40.0
	var from := deer.global_position
	await _ticks(60)
	assert_bool(state.is_waiting()).is_true()
	assert_float(deer.horizontal_distance_to(from)).is_less(0.5)
	_fox.movement.swimming = true
	_keeper.check(0.25)  # far behind, but the fox is still in the water
	assert_float(deer.horizontal_distance_to(from)).is_less(0.5)


func test_left_behind_it_turns_up_near_the_fox_out_of_sight() -> void:
	var deer := await _travelling()
	await _ticks(10)
	deer.global_position = Vector3(0, 0.1, 50)  # far behind, and behind the camera
	_keeper.check(0.25)
	assert_float(deer.horizontal_distance_to(_fox.global_position)).is_equal_approx(
		COMPANION.arrive_distance, 0.5
	)
	assert_bool(EncounterTracker.on_screen(_eye, deer.global_position)).is_false()
	deer.global_position = Vector3(0, 0.1, -50)  # far ahead, in plain sight
	_keeper.check(0.25)
	assert_float(deer.global_position.z).is_equal(-50.0)


func test_stuck_for_a_while_counts_as_left_behind() -> void:
	var deer := await _travelling()
	await _ticks(10)
	deer.global_position = Vector3(0, 0.1, 20)
	_keeper.check(COMPANION.stuck_seconds * 0.5)
	assert_float(deer.global_position.z).is_equal(20.0)
	_keeper.check(COMPANION.stuck_seconds * 0.6)
	assert_float(deer.global_position.z).is_less(12.0)


func test_there_is_no_turning_up_in_the_water() -> void:
	await _travelling()
	await _ticks(10)
	assert_bool(_keeper.arrival_spot() != Vector3.INF).is_true()
	GameState.water_level = 0.5
	assert_bool(_keeper.arrival_spot() == Vector3.INF).is_true()


func test_far_away_it_is_frozen_until_there_is_ground_again() -> void:
	var deer := await _travelling()
	await _ticks(10)
	deer.global_position = Vector3(0, 0.1, -70)  # in view: it cannot turn up
	_keeper.check(0.25)
	assert_int(deer.process_mode).is_equal(Node.PROCESS_MODE_DISABLED)
	deer.global_position = Vector3(0, 0.1, -20)
	_keeper.check(0.25)
	assert_int(deer.process_mode).is_equal(Node.PROCESS_MODE_INHERIT)


func test_it_follows_across_an_origin_shift() -> void:
	var deer := await _travelling()
	await _ticks(30)
	var apart := deer.global_position - _fox.global_position
	FloatingOrigin.configure(64.0, 100.0)
	FloatingOrigin.track(_fox)
	for node: Node3D in [_fox, deer]:
		node.global_position += Vector3(128, 0, 0)
	FloatingOrigin.rebase_now()
	assert_vector(deer.global_position - _fox.global_position).is_equal_approx(
		apart, Vector3.ONE * 0.01
	)
	await _ticks(60)
	FloatingOrigin.reset()
	assert_float(deer.horizontal_distance_to(_fox.global_position)).is_less(5.0)


func test_greet_invite_and_hold_to_say_goodbye() -> void:
	var deer := _animal("deer", Vector3(0, 0, -1.4))
	deer.reactions = _director._reactions_of(deer.fauna)
	await _ticks(3)
	deer.state_machine.transition_to(&"Graze")
	var interactor := _fox.get_node("%Interactor") as Interactor
	var prompts: Array[String] = []
	interactor.target_changed.connect(
		func(target: InteractionTarget) -> void:
			if target != null:
				prompts.append(target.definition.prompt)
	)
	await _ticks(15)
	assert_str(interactor.current_target().definition.prompt).is_equal("Greet the deer")
	interactor.request_interaction()
	await get_tree().create_timer(2.3).timeout
	assert_str(prompts.back()).is_equal("Travel with the deer")  # the prompt on screen follows
	interactor.request_interaction()
	await get_tree().create_timer(1.8).timeout
	assert_object(_keeper.companion()).is_same(deer)
	# Goodbye: a press is not enough.
	deer.global_position = _fox.global_position + Vector3(0, 0.05, -1.4)
	interactor.probe()
	assert_str(interactor.current_target().definition.prompt).is_equal(
		"Say goodbye to the deer (hold)"
	)
	interactor.request_interaction()
	await get_tree().create_timer(0.3).timeout
	assert_bool(interactor.is_busy()).is_false()
	assert_object(_keeper.companion()).is_same(deer)
	# Something else in reach goes first, even if farther off.
	var food: Interactable = auto_free(Interactable.new())
	food.definition = BERRIES
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	food.add_child(shape)
	add_child(food)
	food.global_position = _fox.global_position + Vector3(0.9, 0.2, -1.2)
	deer.global_position = _fox.global_position + Vector3(0, 0.05, -0.9)
	await _ticks(2)
	interactor.probe()
	assert_object(interactor.current_target().source).is_same(food)
	food.available = false
	deer.global_position = _fox.global_position + Vector3(0, 0.05, -1.4)
	interactor.probe()
	interactor.interact_held = true
	interactor.request_interaction()
	await get_tree().create_timer(1.8).timeout
	interactor.interact_held = false
	assert_object(_keeper.companion()).is_null()
