## Tests for the den (Phase 21): sites deterministic, on gentle dry ground, a few near the
## start; one home at a time, kept through a save; the director swapping a den's interaction
## when it becomes home, resting there faster and saving once a rest, showing the finds
## collected; the home compass pointing the right way after the origin shifts; and the card.
extends GdUnitTestSuite

const TERRAIN: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const SETTINGS: DenSettings = preload("res://data/world/dens.tres")
const FINDS: FindSettings = preload("res://data/world/finds.tres")
const JOURNAL: JournalSettings = preload("res://data/journal/journal.tres")
const REST: RestSettings = preload("res://data/interaction/rest.tres")
const SEED: int = 12345
const START := Vector3(32, 0, 32)

var _saved_seed: int
var _saved_origin: Vector2i
var _saved_chunk: float
var _saved_compass: StringName
var _chosen: Array = []
var _rested: Array = []


func before_test() -> void:
	_saved_seed = GameState.world_seed
	_saved_origin = GameState.origin_chunk
	_saved_chunk = GameState.chunk_size
	_saved_compass = Settings.home_compass
	GameState.world_seed = SEED
	_chosen.clear()
	_rested.clear()
	EventBus.den_chosen.connect(_on_chosen)
	EventBus.den_rested.connect(_on_rested)


func after_test() -> void:
	EventBus.den_chosen.disconnect(_on_chosen)
	EventBus.den_rested.disconnect(_on_rested)
	GameState.world_seed = _saved_seed
	GameState.origin_chunk = _saved_origin
	GameState.chunk_size = _saved_chunk
	Settings.home_compass = _saved_compass


func _on_chosen(key: String, moved: bool) -> void:
	_chosen.append([key, moved])


func _on_rested(key: String) -> void:
	_rested.append(key)


# Every den site in the cells round the start.
func _sites(sampler: HeightSampler) -> Array[DenSite]:
	var out: Array[DenSite] = []
	for cx in range(-6, 6):
		for cz in range(-6, 6):
			var made := DenPlan.site(Vector2i(cx, cz), SETTINGS, sampler, SEED, TERRAIN)
			if made != null:
				out.append(made)
	return out


func _director(at: Vector3) -> Array:
	var player: Node3D = auto_free(Node3D.new())
	add_child(player)
	player.global_position = GameState.local_position(at)
	var tracker: EncounterTracker = auto_free(EncounterTracker.new())
	tracker.settings = JOURNAL
	tracker.player = player
	add_child(tracker)
	tracker.set_process(false)
	var director: DenDirector = auto_free(DenDirector.new())
	director.settings = SETTINGS
	director.terrain = TERRAIN
	director.encounters = tracker
	director.finds = FINDS
	director.player = player
	add_child(director)
	director.set_process(false)
	return [director, tracker, player]


# A director with the fox at the den site nearest the start, built.
func _at_a_den() -> Array:
	var sampler := HeightSampler.new(TERRAIN, SEED)
	var nearest: DenSite = null
	for site in _sites(sampler):
		if nearest == null or _flat(site.at, START) < _flat(nearest.at, START):
			nearest = site
	var made := _director(nearest.at)
	(made[0] as DenDirector).refresh()
	made.append(nearest)
	return made


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _area(director: DenDirector, key: String) -> Interactable:
	return director.node_of(key).get_node("Shell/Den") as Interactable


func test_settings_are_valid() -> void:
	assert_array(Array(SETTINGS.validate())).is_empty()


func test_sites_are_deterministic_on_gentle_dry_ground_and_some_near_the_start() -> void:
	var sampler := HeightSampler.new(TERRAIN, SEED)
	var first := _sites(sampler)
	var again := _sites(HeightSampler.new(TERRAIN, SEED))
	assert_int(first.size()).is_equal(again.size())
	var near_start := 0
	for i in first.size():
		var site := first[i]
		assert_str(site.key()).is_equal(again[i].key())
		assert_vector(site.at).is_equal(again[i].at)
		var area := Rect2(Vector2(site.cell) * SETTINGS.cell_size, Vector2.ONE * SETTINGS.cell_size)
		assert_bool(area.has_point(Vector2(site.at.x, site.at.z))).is_true()
		assert_float(site.at.y).is_equal_approx(sampler.height_at(site.at.x, site.at.z), 1e-3)
		assert_float(site.at.y - TERRAIN.sea_level).is_greater_equal(SETTINGS.above_water)
		var r := SETTINGS.slope_reach
		(
			assert_float(absf(sampler.height_at(site.at.x + r, site.at.z) - site.at.y) / r)
			. is_less_equal(SETTINGS.max_slope)
		)
		assert_float(_flat(site.at, START)).is_greater(SETTINGS.clearance)
		if _flat(site.at, START) < 800.0:
			near_start += 1
	assert_int(near_start).is_greater_equal(2)
	assert_int(first.size()).is_less(12 * 12)  # not every cell far away


func test_one_home_at_a_time_and_kept_through_a_save() -> void:
	var home := DenHome.new()
	assert_bool(home.has_home()).is_false()
	assert_bool(home.choose("1,2", Vector3(10, 5, 20))).is_false()  # the first is no move
	assert_bool(home.is_home("1,2")).is_true()
	assert_bool(home.choose("1,2", Vector3(10, 5, 20))).is_false()
	assert_bool(home.choose("-3,4", Vector3(-900, 12, 1300))).is_true()
	assert_bool(home.is_home("1,2")).is_false()
	assert_bool(home.is_home("-3,4")).is_true()
	var save := SaveData.new()
	save.den = home.to_dict()
	var json: Variant = JSON.parse_string(JSON.stringify(save.to_dict()))
	var back := DenHome.new()
	back.from_dict(SaveData.from_dict(SaveMigrations.migrate(json)).den)
	assert_str(back.key).is_equal("-3,4")
	assert_vector(back.at).is_equal(Vector3(-900, 12, 1300))
	back.from_dict({"key": "1,1", "at": [1, "x", 3]})
	assert_bool(back.has_home()).is_false()
	back.from_dict({})
	assert_bool(back.has_home()).is_false()
	assert_dict(DenHome.new().to_dict()).is_empty()


func test_an_old_save_gets_no_home() -> void:
	var old := {"version": 5, "world_seed": 7, "travel": {}}
	var migrated := SaveMigrations.migrate(old)
	assert_int(int(migrated["version"])).is_equal(SaveData.VERSION)
	assert_dict(migrated["den"]).is_empty()
	var home := DenHome.new()
	home.from_dict(SaveData.from_dict(migrated).den)
	assert_bool(home.has_home()).is_false()


func test_a_den_becomes_home_and_the_old_one_is_offered_again() -> void:
	var made := _at_a_den()
	var director: DenDirector = made[0]
	var site: DenSite = made[3]
	var key := site.key()
	assert_array(director.built_keys()).contains([key])
	var area := _area(director, key)
	assert_int(area.definition.type).is_equal(InteractionDefinition.Type.SETTLE)
	assert_str(area.definition.prompt).is_equal("Make this your den")
	assert_bool(area.definition.is_valid()).is_true()
	area.consume_target(0)  # the settle interaction completes
	assert_bool(director.home.is_home(key)).is_true()
	assert_vector(director.home.at).is_equal(site.at)
	assert_array(_chosen).is_equal([[key, false]])
	area = _area(director, key)
	assert_int(area.definition.type).is_equal(InteractionDefinition.Type.REST)
	assert_str(String(area.definition.id)).is_equal(String(Rester.HOME_ID))
	assert_str(area.definition.prompt).is_equal("Rest in your den")
	assert_bool(area.definition.is_valid()).is_true()
	assert_object(director.node_of(key).find_child("Bedding", true, false)).is_not_null()
	# Another den: offered as a move; choosing it moves home and the first is offered again.
	var other := DenSite.new()
	other.cell = Vector2i(99, 99)
	other.at = site.at + Vector3(6, 0, 0)
	other.seed = 3
	director.call(&"_build", other)
	assert_str(_area(director, other.key()).definition.prompt).is_equal("Move your den here")
	assert_bool(director.choose(other.key())).is_true()
	assert_array(_chosen[-1]).is_equal([other.key(), true])
	assert_int(_area(director, key).definition.type).is_equal(InteractionDefinition.Type.SETTLE)
	assert_object(director.node_of(key).find_child("Bedding", true, false)).is_null()
	assert_bool(director.choose(other.key())).is_false()  # already home
	assert_int(_chosen.size()).is_equal(2)


func test_home_rests_fastest() -> void:
	assert_float(REST.home_multiplier).is_greater(REST.den_multiplier)
	var rester: Rester = auto_free(Rester.new())
	rester.settings = REST
	assert_float(rester.energy_rate(Rester.Place.HOME)).is_equal_approx(
		REST.energy_per_second * REST.home_multiplier, 1e-4
	)
	assert_float(rester.energy_rate(Rester.Place.HOME)).is_greater(
		rester.energy_rate(Rester.Place.DEN)
	)


func test_resting_at_home_saves_once_a_rest() -> void:
	var made := _at_a_den()
	var director: DenDirector = made[0]
	var player: Node3D = made[2]
	var site: DenSite = made[3]
	assert_bool(director.watch(5.0, true)).is_false()  # no home yet
	director.choose(site.key())
	assert_bool(director.watch(SETTINGS.save_after * 0.5, true)).is_false()
	assert_bool(director.watch(SETTINGS.save_after * 0.6, true)).is_true()
	assert_bool(director.watch(5.0, true)).is_false()  # once a rest
	assert_array(_rested).is_equal([site.key()])
	director.watch(0.1, false)  # gets up, lies down again
	director.watch(SETTINGS.save_after + 0.1, true)
	assert_int(_rested.size()).is_equal(2)
	director.watch(0.1, false)
	player.global_position = GameState.local_position(site.at + Vector3(40, 0, 0))
	director.watch(SETTINGS.save_after + 1.0, true)  # resting, but far from home
	assert_int(_rested.size()).is_equal(2)


func test_the_finds_collected_lie_round_the_home() -> void:
	var made := _at_a_den()
	var director: DenDirector = made[0]
	var tracker: EncounterTracker = made[1]
	var site: DenSite = made[3]
	tracker.journal.finds.collect("1,1", &"pine_cone", 0.0)
	tracker.journal.finds.collect("2,1", &"pine_cone", 0.0)
	tracker.journal.finds.collect("3,1", &"river_pebble", 0.0)
	assert_int(director.displayed()).is_equal(0)  # no home yet
	director.choose(site.key())
	assert_int(director.displayed()).is_equal(2)  # one per kind
	tracker.journal.finds.collect("4,1", &"ammonite", 0.0)
	EventBus.find_collected.emit(&"ammonite", true)
	await get_tree().process_frame  # the old display is freed
	assert_int(director.displayed()).is_equal(3)
	var display := director.node_of(site.key()).get_node("Display")
	for look: Node3D in display.get_children():
		var d := Vector2(look.position.x, look.position.z).length()
		assert_float(d).is_equal_approx(SETTINGS.display_radius, 1e-3)


func test_the_compass_points_home_after_the_origin_shifts() -> void:
	(
		assert_float(DenCompass.bearing(Vector3.FORWARD, Vector3.ZERO, Vector3(0, 0, -50)))
		. is_equal_approx(0.0, 1e-5)
	)
	(
		assert_float(DenCompass.bearing(Vector3.FORWARD, Vector3.ZERO, Vector3(50, 0, 0)))
		. is_equal_approx(PI / 2, 1e-5)
	)
	(
		assert_float(DenCompass.bearing(Vector3.FORWARD, Vector3.ZERO, Vector3(-50, 0, 0)))
		. is_equal_approx(-PI / 2, 1e-5)
	)
	Settings.home_compass = &"on"
	GameState.chunk_size = 64.0
	GameState.origin_chunk = Vector2i.ZERO
	var made := _director(Vector3(1000, 0, 1000))
	var director: DenDirector = made[0]
	var player: Node3D = made[2]
	director.home.choose("0,0", Vector3(1000, 0, 1500))  # 500 m south (+z)
	var camera: Camera3D = auto_free(Camera3D.new())
	add_child(camera)
	var compass: DenCompass = auto_free(DenCompass.new())
	compass.settings = SETTINGS
	compass.dens = director
	compass.player = player
	compass.camera = camera
	add_child(compass)
	compass.set_process(false)
	camera.global_basis = Basis.IDENTITY  # looking north (−z): home is behind
	compass.update()
	assert_bool(compass.is_showing()).is_true()
	assert_float(absf(compass.angle())).is_equal_approx(PI, 1e-4)
	assert_float(compass.distance()).is_equal_approx(500.0, 1e-3)
	camera.global_basis = Basis(Vector3.UP, -PI / 2)  # looking east (+x): home on the right
	compass.update()
	assert_float(compass.angle()).is_equal_approx(PI / 2, 1e-4)
	# The origin moves 10 chunks east; the fox's local position moves back with it.
	var absolute := GameState.absolute_position(player.global_position)
	GameState.origin_chunk = Vector2i(10, 3)
	player.global_position = GameState.local_position(absolute)
	compass.update()
	assert_float(compass.angle()).is_equal_approx(PI / 2, 1e-4)
	assert_float(compass.distance()).is_equal_approx(500.0, 1e-3)
	player.global_position = GameState.local_position(Vector3(1000, 0, 1480))  # nearly home
	compass.update()
	assert_bool(compass.is_showing()).is_false()
	player.global_position = GameState.local_position(absolute)
	Settings.home_compass = &"off"
	compass.update()
	assert_bool(compass.is_showing()).is_false()


func test_a_new_home_gets_its_card() -> void:
	var card: DiscoveryCard = auto_free(DiscoveryCard.new())
	card.settings = preload("res://data/ui/discovery_card.tres")
	card.journal = JOURNAL
	card.terrain = TERRAIN
	card.finds = FINDS
	add_child(card)
	EventBus.den_chosen.emit("1,2", false)
	EventBus.den_chosen.emit("3,4", true)
	await get_tree().process_frame
	assert_str(card.shown_name()).is_equal("Your den")
	assert_str((card.find_child("New", true, false) as Label).text).is_equal("A home!")
	assert_int(card.waiting()).is_equal(1)
