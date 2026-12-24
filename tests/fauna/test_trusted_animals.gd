## Tests for what trust changes (Phase 23): familiar animals flee later, friends do not flee
## from the fox and may come closer, the shared profiles stay as they are, a herd alarm still
## counts, and the director gives animals the reactions of their species' trust, also to those
## already out when it grows.
extends GdUnitTestSuite

const SETTINGS: FriendshipSettings = preload("res://data/fauna/friendship.tres")
const DIRECTOR: FaunaSettings = preload("res://data/fauna/director.tres")
const TERRAIN: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const AGENT_SCENE: PackedScene = preload("res://scenes/fauna/fauna_agent.tscn")
const DEER: FaunaSpecies = preload("res://data/fauna/deer.tres")
const TEMPERAMENTS: Array[FaunaProfile] = [
	preload("res://data/fauna/temperaments/shy.tres"),
	preload("res://data/fauna/temperaments/calm.tres"),
	preload("res://data/fauna/temperaments/curious.tres"),
	preload("res://data/fauna/temperaments/friendly.tres"),
]

var _saved_minutes: float
var _saved_water: float


func before_test() -> void:
	_saved_minutes = GameState.game_minutes
	_saved_water = GameState.water_level
	GameState.game_minutes = 600.0  # daytime
	GameState.water_level = -INF


func after_test() -> void:
	GameState.game_minutes = _saved_minutes
	GameState.water_level = _saved_water


func _adapted(profile: FaunaProfile, tier: Friendship.Tier) -> FaunaProfile:
	return FriendshipEffects.adapted(profile, tier, SETTINGS)


# What a grazing animal does with the fox running at it from [param distance].
func _choice(profile: FaunaProfile, distance: float, approach_roll: float = 1.0) -> StringName:
	var seen := FaunaPerception.new()
	seen.player_distance = distance
	seen.closing_speed = 7.5
	seen.player_speed = 7.5
	return FaunaDecision.decide(FaunaDecision.GRAZE, true, seen, profile, 0.0, approach_roll)


func test_every_temperament_stays_valid_and_untouched_at_every_tier() -> void:
	for profile in TEMPERAMENTS:
		var before := [profile.flee_radius, profile.safe_distance, profile.approach_radius]
		for tier: Friendship.Tier in Friendship.Tier.values():
			assert_array(_adapted(profile, tier).get_validation_errors()).is_empty()
		(
			assert_array([profile.flee_radius, profile.safe_distance, profile.approach_radius])
			. is_equal(before)
		)
		assert_object(_adapted(profile, Friendship.Tier.STRANGER)).is_same(profile)


func test_trust_lets_a_running_fox_come_closer() -> void:
	var shy := TEMPERAMENTS[0]
	var familiar := _adapted(shy, Friendship.Tier.FAMILIAR)
	var friend := _adapted(shy, Friendship.Tier.FRIEND)
	assert_str(_choice(shy, 7.0)).is_equal("Flee")
	assert_str(_choice(familiar, 7.0)).is_not_equal("Flee")
	assert_str(_choice(familiar, 4.0)).is_equal("Flee")
	assert_str(_choice(friend, 0.5)).is_not_equal("Flee")


func test_shy_friends_may_come_over_and_strangers_do_not() -> void:
	var shy := TEMPERAMENTS[0]
	assert_str(_choice(shy, 10.0, 0.0)).is_not_equal("Approach")
	assert_str(_choice(_adapted(shy, Friendship.Tier.FAMILIAR), 10.0, 0.0)).is_not_equal("Approach")
	assert_str(_choice(_adapted(shy, Friendship.Tier.FRIEND), 10.0, 0.0)).is_equal("Approach")
	# A friendly animal keeps its own, keener, curiosity.
	var friendly := TEMPERAMENTS[3]
	var friend := _adapted(friendly, Friendship.Tier.FRIEND)
	assert_float(friend.approach_radius).is_equal(friendly.approach_radius)
	assert_float(friend.approach_chance).is_equal(friendly.approach_chance)
	assert_float(friend.approach_stop_distance).is_equal(friendly.approach_stop_distance)


func test_the_director_follows_the_species_trust() -> void:
	var body: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2000, 1, 2000)
	shape.shape = box
	shape.position.y = -0.5
	body.add_child(shape)
	add_child(body)
	var player: Node3D = auto_free(Node3D.new())
	player.position = Vector3(60, 0, 0)
	add_child(player)
	var tracker: FriendshipTracker = auto_free(FriendshipTracker.new())
	tracker.settings = SETTINGS
	add_child(tracker)
	tracker.friendship.from_dict({"trust": {"deer": SETTINGS.friend_at - 1.0}})
	var director: FaunaDirector = auto_free(FaunaDirector.new())
	director.settings = DIRECTOR
	director.terrain = TERRAIN.duplicate()
	director.terrain.biomes = null  # nothing spawns by itself
	director.agent_scene = AGENT_SCENE
	director.player = player
	director.friends = tracker
	add_child(director)
	await get_tree().physics_frame
	var agents: Array[FaunaAgent] = []
	for x: float in [0.0, 3.0]:
		var agent := director._spawn([DEER, Vector2(x, 0.0), 7], Vector2i.ZERO)
		assert_object(agent).is_not_null()
		agents.append(agent)
	var profile := agents[0].brain.profile
	assert_float(profile.flee_radius).is_equal_approx(
		DEER.profile.flee_radius * SETTINGS.familiar_flee_scale, 1e-4
	)
	assert_object(agents[1].brain.profile).is_same(profile)  # one copy for the species
	EventBus.animal_greeted.emit(&"deer")  # a friend now
	for agent in agents:
		assert_float(agent.brain.profile.flee_radius).is_equal(0.0)
	# The alarm of a herd mate still counts.
	agents[0].brain.alarm(3.0)
	agents[0].brain.tick(0.2)
	assert_str(String(agents[0].state_machine.current_state_name())).is_equal("Flee")
