## Tests for the travel log (Phase 21): distances by mode, jumps and idle sway left out, the
## farthest point from home, milestones once each (one card for several at once, repeats after
## the list), saving, the tracker on the player animal, the Travel tab and the milestone card.
extends GdUnitTestSuite

const TRAVEL: TravelSettings = preload("res://data/journal/travel.tres")
const JOURNAL: JournalSettings = preload("res://data/journal/journal.tres")
const CARD: DiscoveryCardSettings = preload("res://data/ui/discovery_card.tres")
const TERRAIN: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const ANIMAL_SCENE: String = "res://scenes/player/animal.tscn"
const WALK := TravelLog.Mode.WALK
const RUN := TravelLog.Mode.RUN
const SWIM := TravelLog.Mode.SWIM

var _milestones: Array = []


func before_test() -> void:
	_milestones.clear()


func _trip() -> TravelLog:
	var trip := TravelLog.new(TRAVEL, Vector2.ZERO)
	trip.milestone_reached.connect(
		func(kind: StringName, km: float) -> void: _milestones.append([kind, km])
	)
	return trip


# Walks from (x0, 0) to (x1, 0) in [param step] metre samples.
func _walk(trip: TravelLog, x0: float, x1: float, mode: TravelLog.Mode, step: float = 2.0) -> void:
	var direction := signf(x1 - x0)
	var x := x0
	trip.step(Vector3(x, 0, 0), mode)
	while absf(x1 - x) > 1e-3:
		x += direction * minf(step, absf(x1 - x))
		trip.step(Vector3(x, 0, 0), mode)


func test_the_data_is_valid() -> void:
	assert_array(Array(TRAVEL.validate())).is_empty()
	var bad: TravelSettings = TRAVEL.duplicate()
	bad.travelled_km = PackedFloat32Array([2, 1])
	bad.min_step = 50.0
	assert_int(bad.validate().size()).is_equal(2)


func test_distance_adds_up_by_mode_and_only_horizontally() -> void:
	var trip := _trip()
	_walk(trip, 0.0, 100.0, WALK)
	_walk(trip, 100.0, 160.0, RUN)
	_walk(trip, 160.0, 170.0, SWIM)
	trip.step(Vector3(170, 25, 0), WALK)  # straight up: a fall or a climb adds nothing
	assert_float(trip.metres(WALK)).is_equal_approx(100.0, 1e-3)
	assert_float(trip.metres(RUN)).is_equal_approx(60.0, 1e-3)
	assert_float(trip.metres(SWIM)).is_equal_approx(10.0, 1e-3)
	assert_float(trip.total_metres()).is_equal_approx(170.0, 1e-3)
	assert_float(trip.farthest_metres()).is_equal_approx(170.0, 1e-3)


func test_jumps_are_not_travel_and_a_new_leg_starts_there() -> void:
	var trip := _trip()
	_walk(trip, 0.0, 20.0, WALK)
	trip.step(Vector3(5000, 0, 0), WALK)  # loading a game far away
	assert_float(trip.total_metres()).is_equal_approx(20.0, 1e-3)
	assert_float(trip.farthest_metres()).is_equal_approx(20.0, 1e-3)
	trip.step(Vector3(5010, 0, 0), WALK)
	assert_float(trip.total_metres()).is_equal_approx(30.0, 1e-3)
	trip.break_leg()
	trip.step(Vector3(5020, 0, 0), WALK)  # the first sample of a leg only sets the start
	assert_float(trip.total_metres()).is_equal_approx(30.0, 1e-3)


func test_idle_sway_does_not_add_up_but_creeping_does() -> void:
	var trip := _trip()
	trip.step(Vector3.ZERO, WALK)
	for i in 200:  # swaying back and forth by 3 cm
		trip.step(Vector3(0.03 * (i % 2), 0, 0), WALK)
	assert_float(trip.total_metres()).is_equal(0.0)
	for i in 100:  # creeping 3 cm per sample: counted once it adds up past the minimum
		trip.step(Vector3(0.03 * i, 0, 0), WALK)
	assert_float(trip.total_metres()).is_equal_approx(2.97, TRAVEL.min_step + 0.03)  # 2.97 m crept


func test_each_milestone_comes_once() -> void:
	var trip := _trip()
	_walk(trip, 0.0, 600.0, WALK, 10.0)
	_walk(trip, 600.0, 0.0, WALK, 10.0)  # back home: 1.2 km travelled, 600 m from home at most
	assert_array(_milestones).is_equal([[TravelLog.TRAVELLED, 1.0]])
	_walk(trip, 0.0, 1100.0, RUN, 10.0)  # 2.3 km travelled, and 1.1 km from home
	assert_array(_milestones).is_equal(
		[[TravelLog.TRAVELLED, 1.0], [TravelLog.TRAVELLED, 2.0], [TravelLog.FARTHEST, 1.0]]
	)
	assert_float(trip.next_milestone(TravelLog.TRAVELLED)).is_equal(5.0)
	assert_float(trip.next_milestone(TravelLog.FARTHEST)).is_equal(2.0)


func test_several_milestones_at_once_get_one_card() -> void:
	var trip := _trip()
	trip.from_dict({"metres": {"walk": 6000.0}, "farthest": 0.0})  # an old save: no marks yet
	_walk(trip, 0.0, 4.0, WALK)
	assert_array(_milestones).is_equal([[TravelLog.TRAVELLED, 5.0]])
	assert_float(trip.next_milestone(TravelLog.TRAVELLED)).is_equal(10.0)


func test_milestones_repeat_after_the_list() -> void:
	var trip := _trip()
	assert_float(TravelLog._mark(TRAVEL.travelled_km, 50.0, 6)).is_equal(100.0)
	assert_float(TravelLog._mark(TRAVEL.travelled_km, 50.0, 7)).is_equal(150.0)
	assert_float(TravelLog._mark(TRAVEL.farthest_km, 8.0, 5)).is_equal(24.0)
	trip.from_dict({"metres": {"walk": 99990.0}, "milestones": {"travelled": 6, "farthest": 0}})
	_walk(trip, 0.0, 20.0, WALK)
	assert_array(_milestones).is_equal([[TravelLog.TRAVELLED, 100.0]])


func test_saving_keeps_everything_and_bad_data_starts_at_zero() -> void:
	var trip := _trip()
	_walk(trip, 0.0, 1500.0, WALK, 10.0)
	_walk(trip, 1500.0, 1600.0, SWIM, 5.0)
	var copy := TravelLog.new(TRAVEL)
	copy.from_dict(JSON.parse_string(JSON.stringify(trip.to_dict())))
	assert_float(copy.metres(WALK)).is_equal_approx(1500.0, 1e-3)
	assert_float(copy.metres(SWIM)).is_equal_approx(100.0, 1e-3)
	assert_float(copy.farthest_metres()).is_equal_approx(1600.0, 1e-3)
	assert_float(copy.next_milestone(TravelLog.TRAVELLED)).is_equal(2.0)
	assert_float(copy.next_milestone(TravelLog.FARTHEST)).is_equal(2.0)
	copy.from_dict({"metres": {"walk": -5.0}, "farthest": "far", "milestones": {"travelled": -2}})
	assert_float(copy.total_metres()).is_equal(0.0)
	assert_float(copy.next_milestone(TravelLog.TRAVELLED)).is_equal(1.0)


func test_the_tracker_follows_the_animal_and_tells_the_event_bus() -> void:
	var animal: Animal = auto_free(load(ANIMAL_SCENE).instantiate())
	add_child(animal)
	animal.get_node("%PlayerInput").set_physics_process(false)
	var tracker: TravelTracker = auto_free(TravelTracker.new())
	tracker.settings = TRAVEL
	tracker.animal = animal
	add_child(tracker)
	tracker.set_process(false)
	var heard: Array = []
	var listen := func(kind: StringName, km: float) -> void: heard.append([kind, km])
	EventBus.travel_milestone.connect(listen)
	var start := WorldController.NEW_GAME_POSITION
	for i in 520:  # 1040 m east of the start, walking
		animal.global_position = start + Vector3(2.0 * i, 0.0, 0.0) - _origin_offset()
		tracker.sample()
	EventBus.travel_milestone.disconnect(listen)
	assert_float(tracker.trip.metres(WALK)).is_equal_approx(1038.0, 0.5)
	assert_float(tracker.trip.farthest_metres()).is_equal_approx(1038.0, 0.5)
	assert_array(heard).is_equal([[TravelLog.TRAVELLED, 1.0], [TravelLog.FARTHEST, 1.0]])


func test_the_tracker_tells_walking_running_and_swimming_apart() -> void:
	var animal: Animal = auto_free(load(ANIMAL_SCENE).instantiate())
	add_child(animal)
	animal.get_node("%PlayerInput").set_physics_process(false)
	var tracker: TravelTracker = auto_free(TravelTracker.new())
	tracker.settings = TRAVEL
	tracker.animal = animal
	add_child(tracker)
	assert_int(tracker.mode()).is_equal(WALK)
	animal.movement.move_input = Vector2(0.0, 1.0)
	animal.movement.sprint = true
	assert_int(tracker.mode()).is_equal(RUN)
	animal.movement.sprint_allowed = false  # too thirsty to run: it walks
	assert_int(tracker.mode()).is_equal(WALK)
	assert_bool(animal.state_machine.transition_to(&"Swim")).is_true()
	assert_int(tracker.mode()).is_equal(SWIM)


func test_the_travel_page_shows_the_trip() -> void:
	var page: TravelPage = auto_free(TravelPage.new())
	add_child(page)
	var trip := _trip()
	trip.from_dict({"metres": {"walk": 8100.0, "run": 3240.0, "swim": 850.0}, "farthest": 4320.0})
	var journal := AnimalJournal.new()
	journal.visit_biome(&"meadow", 10.0, Vector3.ZERO)
	journal.visit_biome(&"forest", 900.0, Vector3(900, 0, 0))
	journal.discover(&"heron", 950.0, &"forest")
	page.refresh(trip, journal, JOURNAL, 9, GameState.DAY_MINUTES * 5.0 + 60.0)
	assert_str(page.row_text(&"travelled")).is_equal("Travelled: 12.2 km")
	assert_str(page.row_text(&"modes")).is_equal("Walking 8.1 km · Running 3.2 km · Swimming 850 m")
	assert_str(page.row_text(&"farthest")).is_equal("Farthest from home: 4.3 km")
	assert_str(page.row_text(&"next")).is_equal(
		"Next milestones: 1.0 km travelled · 1.0 km from home"  # no marks in the data yet
	)
	assert_str(page.row_text(&"days")).is_equal("Day on the trail: 6")
	assert_str(page.row_text(&"biomes")).is_equal("Biomes visited: 2 / 9")
	assert_str(page.row_text(&"animals")).is_equal("Animals met: 1 / %d" % JOURNAL.entries.size())
	assert_str(page.row_text(&"islands")).is_equal("Island treasures found: 0")
	page.refresh(null, null, JOURNAL, 9, 0.0)  # nothing yet
	assert_str(page.row_text(&"travelled")).is_equal("Travelled: 0 m")
	assert_str(page.row_text(&"days")).is_equal("Day on the trail: 1")


func test_distances_read_naturally() -> void:
	assert_str(TravelPage.distance_text(0.0)).is_equal("0 m")
	assert_str(TravelPage.distance_text(849.6)).is_equal("850 m")
	assert_str(TravelPage.distance_text(1000.0)).is_equal("1.0 km")
	assert_str(TravelPage.distance_text(12345.0)).is_equal("12.3 km")


func test_a_milestone_gets_its_card() -> void:
	var fast: DiscoveryCardSettings = CARD.duplicate()
	fast.slide_in = 0.05
	fast.hold = 0.2
	fast.slide_out = 0.05
	var card: DiscoveryCard = auto_free(DiscoveryCard.new())
	card.settings = fast
	card.journal = JOURNAL
	card.terrain = TERRAIN
	add_child(card)
	EventBus.travel_milestone.emit(TravelLog.TRAVELLED, 5.0)
	EventBus.travel_milestone.emit(TravelLog.FARTHEST, 2.0)
	card.enqueue_milestone(&"nonsense", 3.0)  # unknown kinds are ignored
	assert_str(card.shown_name()).is_equal("5.0 km travelled")
	assert_str((card.find_child("New", true, false) as Label).text).is_equal("Milestone!")
	assert_str((card.find_child("Hint", true, false) as Label).text).is_equal(
		"Added to your travel log"
	)
	assert_int(card.waiting()).is_equal(1)
	var until := Time.get_ticks_msec() + 2000
	while card.shown_name() != "2.0 km from home" and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	assert_str(card.shown_name()).is_equal("2.0 km from home")
	assert_str((card.find_child("New", true, false) as Label).text).is_equal("Farther than ever!")


func _origin_offset() -> Vector3:
	return GameState.absolute_position(Vector3.ZERO)
