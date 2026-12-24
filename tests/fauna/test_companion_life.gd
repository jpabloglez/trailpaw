## Tests for life with the companion (Phase 23): it plays round a fox that stands still until
## the fox moves, looks towards finds and hinted landmarks with its head and, standing, its
## body, answers a sniff by looking farther, and looks ahead again after goodbye.
extends GdUnitTestSuite

const ANIMAL_SCENE: PackedScene = preload("res://scenes/player/animal.tscn")
const AGENT_SCENE: PackedScene = preload("res://scenes/fauna/fauna_agent.tscn")
const FRIENDSHIP: FriendshipSettings = preload("res://data/fauna/friendship.tres")
const DIRECTOR: FaunaSettings = preload("res://data/fauna/director.tres")
const TERRAIN: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const LOOK: HeadLookSettings = preload("res://data/player/head_look.tres")
const FIND_KEY: String = "1,1"

var _minutes: float
var _water: float
var _fox: Animal
var _director: FaunaDirector
var _keeper: CompanionKeeper
var _encounters: EncounterTracker
var _finds: FindDirector
var _life: CompanionLife


func before_test() -> void:
	_minutes = GameState.game_minutes
	_water = GameState.water_level
	GameState.game_minutes = 600.0
	GameState.water_level = -INF
	var body: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(600, 1, 600)
	shape.shape = box
	shape.position.y = -0.5
	body.add_child(shape)
	add_child(body)
	_fox = auto_free(ANIMAL_SCENE.instantiate())
	_fox.position = Vector3(0, 0.05, 0)
	add_child(_fox)
	_fox.get_node("%PlayerInput").set_physics_process(false)
	_fox.movement.camera_relative = false
	var friends: FriendshipTracker = auto_free(FriendshipTracker.new())
	friends.settings = FRIENDSHIP
	add_child(friends)
	friends.friendship.from_dict({"trust": {"deer": 100, "shiba_inu": 100}})
	_director = auto_free(FaunaDirector.new())
	_director.settings = DIRECTOR
	_director.terrain = TERRAIN.duplicate()
	_director.terrain.biomes = null  # nothing spawns by itself
	_director.agent_scene = AGENT_SCENE
	_director.player = _fox
	_director.friends = friends
	add_child(_director)
	var settings: CompanionSettings = load("res://data/fauna/companion.tres").duplicate()
	settings.play_after = 1.0
	_keeper = auto_free(CompanionKeeper.new())
	_keeper.settings = settings
	_keeper.director = _director
	_keeper.friends = friends
	_keeper.player = _fox
	add_child(_keeper)
	_encounters = auto_free(EncounterTracker.new())  # only its journal: not in the tree
	_finds = auto_free(FindDirector.new())
	_life = auto_free(CompanionLife.new())
	_life.settings = settings
	_life.look = LOOK
	_life.keeper = _keeper
	_life.finds = _finds
	_life.encounters = _encounters
	_life.sniffer = _fox.get_node("%Sniffer")
	_life.player = _fox
	add_child(_life)
	_life.set_physics_process(false)  # checked by hand


func after_test() -> void:
	GameState.game_minutes = _minutes
	GameState.water_level = _water


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


# A companion standing at the side of the fox.
func _companion(id: String = "deer") -> FaunaAgent:
	var agent := AGENT_SCENE.instantiate() as FaunaAgent
	agent.fauna = load("res://data/fauna/%s.tres" % id)
	agent.position = Vector3(2.5, 0.1, 0)
	_director.add_child(agent)
	_director.adopt(agent)
	await _ticks(2)
	assert_bool(_keeper.invite(agent)).is_true()
	await _ticks(30)
	return agent


func _state(agent: FaunaAgent) -> String:
	return String(agent.state_machine.current_state_name())


func _lay_find(at: Vector3) -> void:
	var found := Find.new()
	found.at = at
	_finds._built[FIND_KEY] = auto_free(Node3D.new())
	_finds._finds[FIND_KEY] = found


# Degrees between where [param agent] faces and [param point].
func _off(agent: FaunaAgent, point: Vector3) -> float:
	var to := point - agent.global_position
	return rad_to_deg(absf(angle_difference(agent.rotation.y, atan2(-to.x, -to.z))))


func test_it_plays_when_the_fox_stands_still() -> void:
	var shiba := await _companion("shiba_inu")  # (a species that follows after playing)
	_life.check(0.5)
	assert_str(_state(shiba)).is_equal("Companion")
	_life.check(0.6)
	assert_str(_state(shiba)).is_equal("Play")
	await _ticks(60)
	assert_str(_state(shiba)).is_equal("Play")  # the brain lets it
	assert_bool(shiba.social.available).is_false()
	assert_float(shiba.movement.horizontal_speed()).is_greater(1.0)
	await _ticks(300)
	assert_str(_state(shiba)).is_equal("Companion")  # it does not follow for a while only
	_life.check(5.0)
	assert_str(_state(shiba)).is_equal("Companion")  # not again so soon
	assert_bool(shiba.social.available).is_true()


func test_it_stops_playing_when_the_fox_moves_on_and_not_while_it_rests() -> void:
	var deer := await _companion()
	_life.check(1.1)
	assert_str(_state(deer)).is_equal("Play")
	_fox.movement.move_input = Vector2(0, -1)
	await _ticks(20)
	_life.check(0.25)
	assert_str(_state(deer)).is_equal("Companion")
	_fox.movement.move_input = Vector2.ZERO
	await _ticks(60)
	_life.settings.play_every = 0.0
	_fox.state_machine.transition_to(&"Rest")
	_life.check(5.0)
	assert_str(_state(deer)).is_equal("Companion")


func test_it_turns_towards_a_find_nearby() -> void:
	var deer := await _companion()
	_life.settings.play_after = 600.0
	var spot := Vector3(6, 0, 12)  # behind it
	_lay_find(spot)
	assert_float(_off(deer, spot)).is_greater(90.0)
	_life.check(0.25)
	assert_vector(_life.point_of_interest()).is_equal(spot)
	await _ticks(150)
	assert_float(_off(deer, spot)).is_less(FaunaCompanionState.POINT_ANGLE + 2.0)
	assert_float(deer.horizontal_distance_to(_fox.global_position)).is_less(3.5)
	var head := deer.get_node("HeadLook") as HeadLook
	assert_bool(head.looking()).is_true()
	assert_object(head.modifier()).is_not_null()
	assert_float(head.modifier().influence).is_greater(0.8)
	assert_float(head.global_position.distance_to(spot)).is_less(0.5)
	_keeper.say_goodbye()
	_life.check(0.25)
	assert_bool(head.looking()).is_false()  # a wild animal again


func test_a_sniff_makes_it_look_farther() -> void:
	assert_bool(_life.answer()).is_false()  # nobody there
	await _companion()
	_life.settings.play_after = 600.0
	var far := Vector3(0, 0, -40)
	_lay_find(far)
	_life.check(0.25)
	assert_vector(_life.point_of_interest()).is_equal(Vector3.INF)
	(_fox.get_node("%Sniffer") as Sniffer).sniff_now()
	assert_vector(_life.point_of_interest()).is_equal(far)
	_life.check(_life.settings.keen_seconds + 0.1)
	assert_vector(_life.point_of_interest()).is_equal(Vector3.INF)


func test_it_looks_towards_a_hinted_landmark_until_it_is_found() -> void:
	await _companion()
	var journal := _encounters.journal
	var spot := Vector3(300, 0, -400)
	journal.hints.hint("a", &"stone_arch", spot, 200.0, 0.0)
	journal.hints.hint("b", &"stone_arch", spot * 10.0, 200.0, 0.0)
	assert_vector(_life.point_of_interest()).is_equal(Vector3.INF)  # the fox just stopped
	_life.check(0.25)
	var seen := _life.point_of_interest()
	assert_vector(Vector2(seen.x, seen.z)).is_equal(Vector2(300, -400))
	var find := Vector3(0, 0, -10)
	_lay_find(find)
	assert_vector(_life.point_of_interest()).is_equal(find)  # finds come first
	_finds._finds.clear()
	_finds._built.clear()
	journal.find_landmark("a", &"stone_arch", 1.0, spot)
	assert_vector(_life.point_of_interest()).is_equal(Vector3.INF)  # "b" is too far
