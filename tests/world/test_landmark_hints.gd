## Tests for landmark hints (Phase 21): the circles kept in the journal (new, narrowed, never
## widened, gone once found, shifted off the true spot, saved), the compass point, and the
## three sources — a silhouette in sight, a hamlet's talk and a sniff — with their card.
extends GdUnitTestSuite

const TERRAIN: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const JOURNAL: JournalSettings = preload("res://data/journal/journal.tres")
const HINTS: LandmarkHintSettings = preload("res://data/world/landmark_hints.tres")
const SEED: int = 12345

var _saved_seed: int
var _hinted: Array = []


func before_test() -> void:
	LandmarkPlan.clear_cache()
	_saved_seed = GameState.world_seed
	GameState.world_seed = SEED
	_hinted.clear()
	EventBus.landmark_hinted.connect(_on_hinted)


func after_test() -> void:
	EventBus.landmark_hinted.disconnect(_on_hinted)
	GameState.world_seed = _saved_seed
	LandmarkPlan.clear_cache()


func _on_hinted(kind: StringName, source: StringName, direction: String) -> void:
	_hinted.append([kind, source, direction])


# The first landmark of kind [param id] round the spawn.
func _first(id: StringName) -> Landmark:
	var sampler := HeightSampler.new(TERRAIN, SEED)
	for cx in range(-7, 7):
		for cz in range(-7, 7):
			var found := LandmarkPlan.landmark(
				Vector2i(cx, cz),
				TERRAIN.landmarks,
				sampler,
				SEED,
				TERRAIN.sea_level,
				TERRAIN.hamlets
			)
			if found != null and found.kind.id == id:
				return found
	return null


# A hinter with its director, journal and player at [param at] (absolute).
func _hinter(at: Vector3) -> Array:
	var player: Node3D = auto_free(Node3D.new())
	add_child(player)
	player.global_position = GameState.local_position(at)
	var director: LandmarkDirector = auto_free(LandmarkDirector.new())
	director.terrain = TERRAIN
	director.player = player
	add_child(director)
	director.set_process(false)
	var tracker: EncounterTracker = auto_free(EncounterTracker.new())
	tracker.settings = JOURNAL
	tracker.player = player
	add_child(tracker)
	tracker.set_process(false)
	var hinter: LandmarkHinter = auto_free(LandmarkHinter.new())
	hinter.settings = HINTS
	hinter.director = director
	hinter.encounters = tracker
	hinter.player = player
	add_child(hinter)
	hinter.set_process(false)
	return [hinter, director, tracker, player]


func test_hints_are_new_then_only_narrow_and_go_once_found() -> void:
	var journal := AnimalJournal.new()
	var hints := journal.hints
	var at := Vector3(1200, 5, -300)
	assert_int(hints.hint("1,0", &"great_pine", at, 300.0, 60.0)).is_equal(LandmarkHints.Hint.NEW)
	assert_int(hints.hint("1,0", &"great_pine", at, 400.0, 70.0)).is_equal(LandmarkHints.Hint.NONE)
	assert_int(hints.hint("1,0", &"great_pine", at, 120.0, 80.0)).is_equal(
		LandmarkHints.Hint.NARROWED
	)
	assert_float(hints.radius_of("1,0")).is_equal(120.0)
	assert_float(hints.radius_of("9,9")).is_equal(INF)
	var open := hints.open(journal)
	assert_int(open.size()).is_equal(1)
	var circle: Vector2 = open[0].centre
	assert_float(circle.distance_to(Vector2(at.x, at.z))).is_equal_approx(60.0, 1e-3)  # inside
	assert_vector(LandmarkHints.circle_centre("1,0", Vector2(at.x, at.z), 120.0)).is_equal(circle)
	journal.find_landmark("1,0", &"great_pine", 90.0, at)
	assert_array(hints.open(journal)).is_empty()


func test_hints_are_saved_with_the_journal_and_older_journals_load_none() -> void:
	var journal := AnimalJournal.new()
	journal.hints.hint("2,-3", &"stone_arch", Vector3(3000, 9, -4000), 250.0, 100.0)
	var copy := AnimalJournal.new()
	copy.from_dict(JSON.parse_string(JSON.stringify(journal.to_dict())))
	assert_bool(copy.hints.has("2,-3")).is_true()
	assert_float(copy.hints.radius_of("2,-3")).is_equal(250.0)
	assert_str(String(copy.hints.open(copy)[0].kind)).is_equal("stone_arch")
	copy.from_dict({"version": 4, "landmarks": {}})
	assert_bool(copy.hints.has("2,-3")).is_false()
	copy.hints.from_dict({"0,0": {"radius": -5.0}, "1,1": "nonsense"})  # bad records skipped
	assert_array(copy.hints.open(copy)).is_empty()


func test_the_compass_point_follows_the_map() -> void:
	var o := Vector3.ZERO
	assert_str(LandmarkHinter.direction(o, Vector3(0, 0, -100))).is_equal("north")
	assert_str(LandmarkHinter.direction(o, Vector3(100, 0, 0))).is_equal("east")
	assert_str(LandmarkHinter.direction(o, Vector3(70, 0, 70))).is_equal("south-east")
	assert_str(LandmarkHinter.direction(o, Vector3(-70, 0, -70))).is_equal("north-west")


func test_a_hint_tells_the_card_once_and_skips_found_landmarks() -> void:
	var pine := _first(&"great_pine")
	var made := _hinter(pine.centre + Vector3(0, 0, 500))  # south of it
	var hinter: LandmarkHinter = made[0]
	var tracker: EncounterTracker = made[2]
	assert_int(hinter.hint(pine, 10.0, &"sniff")).is_equal(LandmarkHints.Hint.NEW)
	assert_float(tracker.journal.hints.radius_of(pine.key())).is_equal(HINTS.min_radius)
	assert_array(_hinted).is_equal([[&"great_pine", &"sniff", "north"]])
	assert_int(hinter.hint(pine, 5.0, &"sight")).is_equal(LandmarkHints.Hint.NONE)  # at least min
	var stones := _first(&"standing_stones")
	tracker.journal.find_landmark(stones.key(), stones.kind.id, 10.0, stones.centre)
	assert_int(hinter.hint(stones, 200.0, &"hamlet")).is_equal(LandmarkHints.Hint.NONE)
	assert_int(_hinted.size()).is_equal(1)


func test_a_silhouette_in_sight_is_hinted_and_narrows_on_the_way() -> void:
	var pine := _first(&"great_pine")
	var made := _hinter(pine.centre + Vector3(400, 0, 0))
	var hinter: LandmarkHinter = made[0]
	var director: LandmarkDirector = made[1]
	var tracker: EncounterTracker = made[2]
	var player: Node3D = made[3]
	var eye: Camera3D = auto_free(Camera3D.new())
	add_child(eye)
	eye.far = 4000.0
	eye.make_current()
	eye.global_position = player.global_position + Vector3.UP * 3.0
	eye.look_at(GameState.local_position(pine.centre + Vector3.UP * 20.0))
	await get_tree().process_frame  # the camera's view follows its transform next frame
	director.refresh()
	hinter.look()
	assert_float(tracker.journal.hints.radius_of(pine.key())).is_equal_approx(100.0, 1.0)
	assert_array(_hinted).is_equal([[&"great_pine", &"sight", "west"]])
	player.global_position = GameState.local_position(pine.centre + Vector3(300, 0, 0))
	eye.global_position = player.global_position + Vector3.UP * 3.0
	eye.look_at(GameState.local_position(pine.centre + Vector3.UP * 20.0))
	await get_tree().process_frame  # the camera's view follows its transform next frame
	director.refresh()
	hinter.look()
	assert_float(tracker.journal.hints.radius_of(pine.key())).is_equal_approx(75.0, 1.0)
	assert_int(_hinted.size()).is_equal(1)  # narrowing is silent


func test_a_silhouette_out_of_sight_is_not_hinted() -> void:
	var pine := _first(&"great_pine")
	var made := _hinter(pine.centre + Vector3(400, 0, 0))
	var hinter: LandmarkHinter = made[0]
	var director: LandmarkDirector = made[1]
	var tracker: EncounterTracker = made[2]
	var player: Node3D = made[3]
	var eye: Camera3D = auto_free(Camera3D.new())
	add_child(eye)
	eye.make_current()
	eye.global_position = player.global_position + Vector3.UP * 3.0
	eye.look_at(player.global_position + Vector3(100, 3, 0))  # looking the other way
	await get_tree().process_frame
	director.refresh()
	hinter.look()
	assert_bool(tracker.journal.hints.has(pine.key())).is_false()


func test_a_hamlet_tells_of_the_nearest_unknown_landmarks() -> void:
	var pine := _first(&"great_pine")
	var made := _hinter(pine.centre)
	var hinter: LandmarkHinter = made[0]
	var tracker: EncounterTracker = made[2]
	tracker.journal.find_landmark(pine.key(), pine.kind.id, 0.0, pine.centre)  # known already
	assert_int(hinter.tell_from(pine.centre)).is_equal(HINTS.hamlet_tells)
	var open := tracker.journal.hints.open(tracker.journal)
	assert_int(open.size()).is_equal(HINTS.hamlet_tells)
	for hint in open:
		assert_float(hint.radius).is_equal(HINTS.hamlet_radius)
	for entry: Array in _hinted:
		assert_str(String(entry[1])).is_equal("hamlet")
	assert_int(hinter.tell_from(pine.centre)).is_equal(HINTS.hamlet_tells)  # the next ones
	assert_int(tracker.journal.hints.open(tracker.journal).size()).is_equal(HINTS.hamlet_tells * 2)


func test_a_sniff_picks_up_the_nearest_unknown_landmark() -> void:
	var stones := _first(&"standing_stones")
	var made := _hinter(stones.centre + Vector3(300, 0, 0))
	var hinter: LandmarkHinter = made[0]
	var tracker: EncounterTracker = made[2]
	hinter._on_sniffed(0)
	assert_bool(tracker.journal.hints.has(stones.key())).is_true()
	assert_float(tracker.journal.hints.radius_of(stones.key())).is_equal(HINTS.sniff_radius)
	assert_array(_hinted).is_equal([[&"standing_stones", &"sniff", "west"]])


func test_a_hint_gets_its_card() -> void:
	var card: DiscoveryCard = auto_free(DiscoveryCard.new())
	card.settings = preload("res://data/ui/discovery_card.tres")
	card.journal = JOURNAL
	card.terrain = TERRAIN
	add_child(card)
	EventBus.landmark_hinted.emit(&"stone_arch", &"hamlet", "south-west")
	card.enqueue_hint(&"stone_arch", &"rumour", "east")  # unknown source: ignored
	await get_tree().process_frame
	assert_str(card.shown_name()).is_equal("A stone arch")
	assert_str((card.find_child("New", true, false) as Label).text).is_equal("Heard in a hamlet")
	assert_str((card.find_child("Hint", true, false) as Label).text).is_equal(
		"To the south-west · circled on your map"
	)
	assert_int(card.waiting()).is_equal(0)
