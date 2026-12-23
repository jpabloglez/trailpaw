## Tests for sleep (Phase 22): the species' hours, by night or (the fennec) by day; the huddle's
## places, young by their mothers; the choice to sleep; and herds that go to bed at night, let a
## quiet fox come close, wake all together when it runs, and get up in the morning.
extends GdUnitTestSuite

const AGENT_SCENE: String = "res://scenes/fauna/fauna_agent.tscn"
const DEER: FaunaSpecies = preload("res://data/fauna/deer.tres")
const FENNEC: FaunaSpecies = preload("res://data/fauna/fennec.tres")
const WOLF: FaunaSpecies = preload("res://data/fauna/wolf.tres")
const NIGHT: float = 24 * 60.0
const NOON: float = 36 * 60.0

var _saved_water: float
var _saved_minutes: float
var _saved_origin: Vector2i
var _saved_chunk: float


func before_test() -> void:
	_saved_water = GameState.water_level
	_saved_minutes = GameState.game_minutes
	_saved_origin = GameState.origin_chunk
	_saved_chunk = GameState.chunk_size
	GameState.water_level = -INF
	GameState.origin_chunk = Vector2i.ZERO


func after_test() -> void:
	GameState.water_level = _saved_water
	GameState.game_minutes = _saved_minutes
	GameState.origin_chunk = _saved_origin
	GameState.chunk_size = _saved_chunk


func _floor() -> void:
	var body: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(300, 1, 300)
	shape.shape = box
	shape.position.y = -0.5
	body.add_child(shape)
	add_child(body)


# A deer herd: three adults some metres apart, and a calf of the first one.
func _herd() -> FaunaHerd:
	var herd := FaunaHerd.new()
	var places := [Vector3(0, 0.1, 0), Vector3(7, 0.1, 0), Vector3(0, 0.1, 7), Vector3(1.5, 0.1, 1)]
	for i in places.size():
		var agent: FaunaAgent = auto_free(load(AGENT_SCENE).instantiate())
		agent.fauna = DEER
		agent.decision_seed = 41 * (i + 1) + 20  # no stagger
		agent.position = places[i]
		if i == 3:
			agent.young = true
			agent.mother = herd.members[0]
		add_child(agent)
		herd.add(agent, i)
	return herd


func _player(at: Vector3) -> Node3D:
	var player: Node3D = auto_free(Node3D.new())
	player.position = at
	add_child(player)
	player.add_to_group(Animal.PLAYER_GROUP)
	return player


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _lying(agent: FaunaAgent) -> bool:
	var state := agent.state_machine.get_state(FaunaDecision.SLEEP) as FaunaSleepState
	return agent.is_asleep() and state.is_lying()


func _all_lying(herd: FaunaHerd) -> bool:
	return herd.members.all(_lying)


# Waits (up to [param limit] frames) until the whole herd lies asleep.
func _until_asleep(herd: FaunaHerd, limit: int = 1500) -> void:
	for i in limit:
		if _all_lying(herd):
			return
		await get_tree().physics_frame


func test_species_sleep_by_night_and_the_fennec_by_day() -> void:
	assert_bool(DEER.sleeps_at(0.0)).is_true()
	assert_bool(DEER.sleeps_at(12.0)).is_false()
	assert_bool(FENNEC.sleeps_at(12.0)).is_true()
	assert_bool(FENNEC.sleeps_at(0.0)).is_false()
	assert_bool(WOLF.sleeps_at(0.0)).is_false()  # up all night
	for path in DirAccess.get_files_at("res://data/fauna"):
		var species := load("res://data/fauna/" + path) as FaunaSpecies
		if species == null or species.sleep_hours == Vector2.ZERO:
			continue
		assert_float(species.sleep_sink).is_greater(0.0)
		for half_hour in 48:  # never thirsty and sleepy at once
			var hour := half_hour * 0.5
			assert_bool(species.sleeps_at(hour) and species.drinks_at(hour)).is_false()


func test_sleepy_animals_ignore_a_quiet_player_but_finish_what_they_are_at() -> void:
	var sleep := FaunaDecision.SLEEP
	for calm in FaunaDecision.CALM_CHOICES + [FaunaDecision.APPROACH]:
		assert_str(FaunaDecision.sleep_choice(FaunaDecision.GRAZE, calm)).is_equal(sleep)
	assert_str(FaunaDecision.sleep_choice(sleep, FaunaDecision.FLEE)).is_equal(sleep)
	for own: StringName in [FaunaDecision.FLEE, FaunaDecision.SOCIAL, FaunaDecision.FOLLOW]:
		assert_str(FaunaDecision.sleep_choice(FaunaDecision.GRAZE, own)).is_equal(own)
	var seen := FaunaPerception.new()
	seen.player_distance = 5.0
	seen.player_speed = 4.0  # trotting
	assert_bool(FaunaDecision.is_woken(seen, DEER.profile)).is_false()
	seen.player_speed = 7.5  # running
	assert_bool(FaunaDecision.is_woken(seen, DEER.profile)).is_true()
	seen.player_distance = 30.0
	assert_bool(FaunaDecision.is_woken(seen, DEER.profile)).is_false()


func test_a_herd_huddles_up_and_lies_down_at_night() -> void:
	_floor()
	GameState.game_minutes = NOON
	var herd := _herd()
	await _frames(20)
	for agent in herd.members:
		assert_bool(agent.is_asleep()).is_false()
	GameState.game_minutes = NIGHT
	await _until_asleep(herd)
	assert_bool(_all_lying(herd)).is_true()
	await _frames(70)  # lying down takes a moment
	for agent in herd.members:
		assert_float(agent.model_root.position.y).is_equal_approx(
			-DEER.sleep_sink * agent.size_scale(), 0.01
		)
	var adults := herd.members.slice(0, 3)
	for a: FaunaAgent in adults:
		for b: FaunaAgent in adults:
			assert_float(a.horizontal_distance_to(b.global_position)).is_less(5.0)
			if a != b:
				assert_float(a.horizontal_distance_to(b.global_position)).is_greater(0.6)
	var calf := herd.members[3]
	assert_float(calf.horizontal_distance_to(calf.mother.global_position)).is_less(2.5)
	# Morning: everybody is up again.
	GameState.game_minutes = NOON
	await _frames(80)
	for agent in herd.members:
		assert_bool(agent.is_asleep()).is_false()
		assert_float(agent.model_root.position.y).is_equal_approx(0.0, 0.01)


func test_the_huddle_stays_put_when_the_origin_shifts() -> void:
	GameState.chunk_size = 64.0
	var herd := FaunaHerd.new()
	var a: FaunaAgent = auto_free(load(AGENT_SCENE).instantiate())
	var b: FaunaAgent = auto_free(FaunaAgent.new())
	a.fauna = DEER
	add_child(a)
	a.position = Vector3(10, 0, 0)
	herd.add(a)
	herd.add(b)
	herd.go_to_bed(a)
	herd.go_to_bed(b)
	var before := herd.bed_spot(b, 1.6)
	assert_vector(herd.bed_spot(a, 1.6)).is_equal(Vector3(10, 0, 0))
	GameState.origin_chunk = Vector2i(1, 0)
	assert_vector(herd.bed_spot(b, 1.6)).is_equal_approx(
		before - Vector3(64, 0, 0), Vector3.ONE * 1e-3
	)


func test_a_quiet_fox_can_come_close_and_a_running_one_wakes_the_herd() -> void:
	_floor()
	GameState.game_minutes = NIGHT
	var player := _player(Vector3(-40, 0, 0))
	var herd := _herd()
	await _until_asleep(herd)
	assert_bool(_all_lying(herd)).is_true()
	# It trots up (4 m/s) right next to the first deer: nobody stirs.
	var step := 4.0 / Engine.physics_ticks_per_second
	var bed := herd.members[0].global_position
	for i in 900:
		if player.position.distance_to(bed) < 0.6:
			break
		player.position = player.position.move_toward(bed, step)
		await get_tree().physics_frame
	assert_float(player.position.distance_to(bed)).is_less(0.6)
	await _frames(30)
	assert_bool(_all_lying(herd)).is_true()
	# It runs off (7.5 m/s): they all get up, and stay up for a while.
	step = 7.5 / Engine.physics_ticks_per_second
	for i in 40:
		player.position.x -= step
		await get_tree().physics_frame
	for agent in herd.members:
		assert_bool(agent.sleepy()).is_false()
		assert_bool(agent.is_asleep()).is_false()
	GameState.game_minutes += DEER.profile.awake_minutes + 1.0
	for agent in herd.members:
		assert_bool(agent.sleepy()).is_true()  # calm again: back to bed
