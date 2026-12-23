## Tests for herds drinking at dusk (Phase 22): the species' hours; a trip's spots along the
## shore, its end and the way back, origin shifts included; the choice to drink; the director
## finding the shore once a day, only at those hours and only with water near; and a herd
## walking to the water, drinking and heading back.
extends GdUnitTestSuite

const SETTINGS: FaunaSettings = preload("res://data/fauna/director.tres")
const TERRAIN: String = "res://data/world/terrain_settings.tres"
const AGENT_SCENE: String = "res://scenes/fauna/fauna_agent.tscn"
const DEER: FaunaSpecies = preload("res://data/fauna/deer.tres")
const FENNEC: FaunaSpecies = preload("res://data/fauna/fennec.tres")

var _saved_water: float
var _saved_minutes: float
var _saved_origin: Vector2i
var _saved_chunk: float


func before_test() -> void:
	_saved_water = GameState.water_level
	_saved_minutes = GameState.game_minutes
	_saved_origin = GameState.origin_chunk
	_saved_chunk = GameState.chunk_size
	GameState.water_level = -0.5
	GameState.origin_chunk = Vector2i.ZERO


func after_test() -> void:
	GameState.water_level = _saved_water
	GameState.game_minutes = _saved_minutes
	GameState.origin_chunk = _saved_origin
	GameState.chunk_size = _saved_chunk


# Dry ground (top at 0) up to x = 20, a pond bed (top at −2) beyond: the shore is at x ≈ 20.
func _land_and_pond() -> void:
	_slab(Vector3(-40, -0.5, 0), Vector3(120, 1, 200))
	_slab(Vector3(60, -2.5, 0), Vector3(80, 1, 200))


func _slab(center: Vector3, size: Vector3) -> void:
	var body: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = center
	body.add_child(shape)
	add_child(body)


func _director() -> FaunaDirector:
	var player: Node3D = auto_free(Node3D.new())
	player.position = Vector3(-90, 0, 90)
	add_child(player)
	var director: FaunaDirector = auto_free(FaunaDirector.new())
	director.settings = SETTINGS
	director.terrain = load(TERRAIN)
	director.agent_scene = load(AGENT_SCENE)
	director.player = player
	add_child(director)
	return director


func _herd(director: FaunaDirector, at: Vector2, count: int = 2) -> FaunaHerd:
	var herd := FaunaHerd.new()
	for i in count:
		var spawn := [DEER, at + Vector2(i * 1.5, 0), 40 + i, -1]
		var agent: FaunaAgent = director.call(&"_spawn", spawn, Vector2i.ZERO, herd)
		herd.add(agent, i)
		director.agents().append(agent)
	return herd


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func test_herds_drink_at_dusk_and_the_fennec_never() -> void:
	assert_bool(DEER.drinks_at(18.0)).is_true()
	assert_bool(DEER.drinks_at(12.0)).is_false()
	assert_bool(DEER.drinks_at(2.0)).is_false()
	assert_bool(FENNEC.drinks_at(18.0)).is_false()
	var wraps := FaunaSpecies.new()
	wraps.drink_hours = Vector2(23, 1)
	assert_bool(wraps.drinks_at(0.5)).is_true()
	assert_bool(wraps.drinks_at(22.0)).is_false()
	var sunset: float = (load("res://data/world/day_night.tres") as DayNightSettings).sunset_hour
	for path in DirAccess.get_files_at("res://data/fauna"):
		var species := load("res://data/fauna/" + path) as FaunaSpecies
		if species != null and species.drink_hours != Vector2.ZERO:
			assert_bool(species.drinks_at(sunset)).is_true()  # around sunset


func test_a_trip_lines_the_herd_up_along_the_shore_and_ends_when_all_have_drunk() -> void:
	GameState.chunk_size = 64.0
	GameState.game_minutes = 18 * 60.0
	var herd := FaunaHerd.new()
	var a: FaunaAgent = auto_free(FaunaAgent.new())
	var b: FaunaAgent = auto_free(FaunaAgent.new())
	var c: FaunaAgent = auto_free(FaunaAgent.new())
	for agent in [a, b, c]:
		herd.add(agent)
	assert_bool(herd.wants_drink(a)).is_false()
	herd.start_drinking(Vector3(20, 0, 5), Vector3(2, 0, 0), 1.8, 45.0)
	assert_bool(herd.is_drinking()).is_true()
	var spots := [herd.drink_spot(a), herd.drink_spot(b), herd.drink_spot(c)]
	for spot: Vector3 in spots:
		assert_float(spot.x).is_equal_approx(19.5, 1e-4)  # half a metre back from the water
	assert_float((spots[1] as Vector3).distance_to(spots[0])).is_equal_approx(1.8, 1e-4)
	assert_float((spots[2] as Vector3).distance_to(spots[1])).is_equal_approx(1.8, 1e-4)
	assert_float((spots[1] as Vector3).z).is_equal_approx(5.0, 1e-4)  # centred on the shore
	assert_vector(herd.water_direction()).is_equal(Vector3(1, 0, 0))
	# The origin moves: the spots stay put in the world.
	GameState.origin_chunk = Vector2i(1, 0)
	assert_float(herd.drink_spot(b).x).is_equal_approx(19.5 - 64.0, 1e-4)
	GameState.origin_chunk = Vector2i.ZERO
	herd.drank(a)
	herd.drank(b)
	assert_bool(herd.wants_drink(a)).is_false()
	assert_bool(herd.wants_drink(c)).is_true()
	herd.drank(c)
	assert_bool(herd.is_drinking()).is_false()
	# A trip that runs out of time ends too.
	herd.start_drinking(Vector3(20, 0, 5), Vector3(1, 0, 0), 1.8, 45.0)
	GameState.game_minutes += 46.0
	assert_bool(herd.is_drinking()).is_false()
	assert_bool(herd.wants_drink(a)).is_false()


func test_only_calm_choices_give_way_to_a_drink() -> void:
	for calm in FaunaDecision.CALM_CHOICES:
		assert_str(FaunaDecision.thirst_choice(calm, true)).is_equal("Drink")
		assert_str(FaunaDecision.thirst_choice(calm, false)).is_equal(calm)
	for own in [FaunaDecision.FLEE, FaunaDecision.SOCIAL, FaunaDecision.APPROACH]:
		assert_str(FaunaDecision.thirst_choice(own, true)).is_equal(own)


func test_the_director_finds_the_shore_once_a_day_at_dusk_only() -> void:
	_land_and_pond()
	var director := _director()
	var shore := director.find_shore(Vector3(0, 0, 0))
	assert_int(shore.size()).is_equal(2)
	assert_float((shore[0] as Vector3).x).is_between(17.0, 20.0)
	assert_float((shore[1] as Vector3).x).is_greater(0.9)
	assert_array(director.find_shore(Vector3(-90, 0, 0))).is_empty()  # 110 m away: too far
	var herd := _herd(director, Vector2(0, 0))
	await _frames(2)
	GameState.game_minutes = 12 * 60.0
	assert_object(director.plan_drinks()).is_null()  # noon
	GameState.game_minutes = 18 * 60.0
	assert_object(director.plan_drinks()).is_same(herd)
	assert_bool(herd.is_drinking()).is_true()
	for agent in herd.members:
		assert_float(herd.drink_spot(agent).x).is_between(16.0, 20.0)
	herd.drank(herd.members[0])
	herd.drank(herd.members[1])
	assert_object(director.plan_drinks()).is_null()  # once a day
	GameState.game_minutes += 24 * 60.0
	assert_object(director.plan_drinks()).is_same(herd)  # the next dusk


func test_no_trip_without_water_near() -> void:
	_slab(Vector3(0, -0.5, 0), Vector3(300, 1, 300))  # dry everywhere
	var director := _director()
	var herd := _herd(director, Vector2(0, 0))
	await _frames(2)
	GameState.game_minutes = 18 * 60.0
	assert_object(director.plan_drinks()).is_null()
	assert_bool(herd.is_drinking()).is_false()


func test_a_herd_walks_to_the_water_drinks_and_heads_back() -> void:
	_land_and_pond()
	var director := _director()
	director.set_process(false)
	var herd := _herd(director, Vector2(10, 0))
	for agent in herd.members:
		(agent.get_node("StateMachine/Drink") as FaunaDrinkState).drink_seconds = Vector2(0.6, 0.6)
	await _frames(3)
	GameState.game_minutes = 18 * 60.0
	assert_object(director.plan_drinks()).is_same(herd)
	var drank_at := {}
	for i in 900:
		await get_tree().physics_frame
		for agent in herd.members:
			var state := agent.state_machine.get_state(FaunaDecision.DRINK) as FaunaDrinkState
			if agent.state_machine.current_state == state and state.is_drinking():
				drank_at[agent] = agent.global_position
		if not herd.is_drinking():
			break
	assert_bool(herd.is_drinking()).is_false()
	assert_int(drank_at.size()).is_equal(2)
	for at: Vector3 in drank_at.values():
		assert_float(at.x).is_between(15.0, 20.5)  # at the water's edge, never in it
	# Heading back: the herd wanders round where it was before the trip.
	var back := herd.members[0].wander_centre()
	assert_float(back.x).is_less(14.0)
