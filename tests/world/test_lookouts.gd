## Tests for lookouts (Phase 21): hilltops that are true, prominent maxima, deterministic and
## clear of landmarks; climbed ones kept by the map's memory; a rest by a cairn clearing the
## fog, circling landmarks in reach quietly and telling once; and the lookout's card.
extends GdUnitTestSuite

const TERRAIN: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const SETTINGS: LookoutSettings = preload("res://data/world/lookouts.tres")
const EXPLORATION: ExplorationSettings = preload("res://data/world/exploration.tres")
const JOURNAL: JournalSettings = preload("res://data/journal/journal.tres")
const HINTS: LandmarkHintSettings = preload("res://data/world/landmark_hints.tres")
const SEED: int = 12345

var _saved_seed: int
var _used: Array = []
var _hinted: Array = []


func before_test() -> void:
	LookoutPlan.clear_cache()
	LandmarkPlan.clear_cache()
	_saved_seed = GameState.world_seed
	GameState.world_seed = SEED
	_used.clear()
	_hinted.clear()
	EventBus.lookout_used.connect(_on_used)
	EventBus.landmark_hinted.connect(_on_hinted)


func after_test() -> void:
	EventBus.lookout_used.disconnect(_on_used)
	EventBus.landmark_hinted.disconnect(_on_hinted)
	GameState.world_seed = _saved_seed
	LookoutPlan.clear_cache()
	LandmarkPlan.clear_cache()


func _on_used(key: String, hinted: int) -> void:
	_used.append([key, hinted])


func _on_hinted(kind: StringName, source: StringName, direction: String) -> void:
	_hinted.append([kind, source, direction])


# Every lookout in the cells round the spawn.
func _lookouts(sampler: HeightSampler) -> Array[Lookout]:
	var out: Array[Lookout] = []
	for cx in range(-5, 5):
		for cz in range(-5, 5):
			var found := LookoutPlan.lookout(Vector2i(cx, cz), SETTINGS, sampler, SEED, TERRAIN)
			if found != null:
				out.append(found)
	return out


func test_settings_are_valid() -> void:
	assert_array(Array(SETTINGS.validate())).is_empty()


func test_lookouts_are_prominent_tops_inside_their_cell() -> void:
	var sampler := HeightSampler.new(TERRAIN, SEED)
	var found := _lookouts(sampler)
	assert_int(found.size()).is_greater(3)
	for top in found:
		var area := Rect2(Vector2(top.cell) * SETTINGS.cell_size, Vector2.ONE * SETTINGS.cell_size)
		assert_bool(area.has_point(Vector2(top.centre.x, top.centre.z))).is_true()
		assert_float(top.centre.y).is_equal_approx(
			sampler.height_at(top.centre.x, top.centre.z), 1e-3
		)
		assert_float(top.centre.y).is_greater(TERRAIN.sea_level + SETTINGS.above_water)
		assert_float(top.prominence).is_greater_equal(SETTINGS.min_prominence)
		for i in 8:  # nothing close by is higher
			var p := Vector2(top.centre.x, top.centre.z) + Vector2.from_angle(i * TAU / 8.0) * 3.0
			assert_float(sampler.height_at(p.x, p.y)).is_less_equal(top.centre.y)


func test_lookouts_are_deterministic_and_clear_of_landmarks() -> void:
	var sampler := HeightSampler.new(TERRAIN, SEED)
	var first := _lookouts(sampler)
	LookoutPlan.clear_cache()
	var again := _lookouts(HeightSampler.new(TERRAIN, SEED))
	assert_int(again.size()).is_equal(first.size())
	for i in first.size():
		assert_vector(again[i].centre).is_equal(first[i].centre)
		assert_int(again[i].seed).is_equal(first[i].seed)
		assert_str(again[i].key()).is_equal("%d,%d" % [first[i].cell.x, first[i].cell.y])
		var top := first[i].centre
		for landmark in LandmarkPlan.near(
			top.x,
			top.z,
			200.0,
			TERRAIN.landmarks,
			sampler,
			SEED,
			TERRAIN.sea_level,
			TERRAIN.hamlets
		):
			var gap := Vector2(landmark.centre.x - top.x, landmark.centre.z - top.z).length()
			assert_float(gap).is_greater(landmark.kind.footprint + SETTINGS.clearance)


func test_climbed_lookouts_are_kept_and_saved_with_the_map() -> void:
	var explored := ExploredMap.new(EXPLORATION)
	var top := Vector3(700, 80, -1400)
	assert_bool(explored.mark_lookout("1,-2", top)).is_true()
	assert_bool(explored.mark_lookout("1,-2", top)).is_false()
	assert_bool(explored.has_lookout("1,-2")).is_true()
	var copy := ExploredMap.new(EXPLORATION)
	copy.from_dict(JSON.parse_string(JSON.stringify(explored.to_dict())))
	assert_array(copy.lookout_marks()).is_equal([top])
	copy.from_dict({"cell_size": EXPLORATION.cell_size, "cells": []})  # an older save
	assert_bool(copy.has_lookout("1,-2")).is_false()


# A director with the fox at [param at] (absolute), its map memory and a hinter.
func _director(at: Vector3) -> Array:
	var player: Node3D = auto_free(Node3D.new())
	add_child(player)
	player.global_position = GameState.local_position(at)
	var exploration: ExplorationTracker = auto_free(ExplorationTracker.new())
	exploration.settings = EXPLORATION
	add_child(exploration)
	exploration.set_process(false)
	var landmarks: LandmarkDirector = auto_free(LandmarkDirector.new())
	landmarks.terrain = TERRAIN
	landmarks.player = player
	add_child(landmarks)
	landmarks.set_process(false)
	var tracker: EncounterTracker = auto_free(EncounterTracker.new())
	tracker.settings = JOURNAL
	tracker.player = player
	add_child(tracker)
	tracker.set_process(false)
	var hinter: LandmarkHinter = auto_free(LandmarkHinter.new())
	hinter.settings = HINTS
	hinter.director = landmarks
	hinter.encounters = tracker
	hinter.player = player
	add_child(hinter)
	hinter.set_process(false)
	var director: LookoutDirector = auto_free(LookoutDirector.new())
	director.settings = SETTINGS
	director.terrain = TERRAIN
	director.exploration = exploration
	director.hinter = hinter
	director.player = player
	add_child(director)
	director.set_process(false)
	return [director, exploration, tracker, player]


# The first lookout round the spawn, its cell worked out and its cairn built.
func _built_director() -> Array:
	var top: Lookout = _lookouts(HeightSampler.new(TERRAIN, SEED))[0]
	var made := _director(top.centre + Vector3(5, 0, 0))
	var director: LookoutDirector = made[0]
	for i in 16:  # one new cell a lookup
		director.refresh()
	made.append(top)
	return made


func test_a_cairn_is_built_near_the_fox_and_freed_far_away() -> void:
	var made := _built_director()
	var director: LookoutDirector = made[0]
	var player: Node3D = made[3]
	var top: Lookout = made[4]
	assert_array(director.built_cells()).contains([top.cell])
	var cairn := director.cairn_of(top.cell)
	assert_vector(GameState.absolute_position(cairn.global_position)).is_equal_approx(
		top.centre, Vector3.ONE * 0.01
	)
	assert_int(cairn.find_children("Stone*", "MeshInstance3D", false, false).size()).is_equal(
		LookoutDirector.STONES
	)
	assert_object(cairn.find_child("Body", false, false)).is_not_null()
	player.global_position = GameState.local_position(
		top.centre + Vector3(SETTINGS.free_radius + 50.0, 0, 0)
	)
	director.refresh()
	assert_array(director.built_cells()).not_contains([top.cell])


func test_resting_by_a_cairn_looks_out_once() -> void:
	var made := _built_director()
	var director: LookoutDirector = made[0]
	var exploration: ExplorationTracker = made[1]
	var top: Lookout = made[4]
	var edge := top.centre + Vector3(SETTINGS.reveal_radius * 0.9, 0, 0)
	assert_bool(exploration.explored.is_explored(edge.x, edge.z)).is_false()
	assert_object(director.watch(SETTINGS.rest_seconds * 0.6, false)).is_null()  # standing
	assert_float(director.rested()).is_equal(0.0)
	assert_object(director.watch(SETTINGS.rest_seconds * 0.6, true)).is_null()
	assert_object(director.watch(SETTINGS.rest_seconds * 0.6, true)).is_same(top)
	assert_bool(exploration.explored.has_lookout(top.key())).is_true()
	assert_bool(exploration.explored.is_explored(edge.x, edge.z)).is_true()
	assert_int(_used.size()).is_equal(1)
	assert_str(_used[0][0]).is_equal(top.key())
	assert_array(_hinted).is_empty()  # quiet: the lookout's card counts them
	for i in 3:
		assert_object(director.watch(SETTINGS.rest_seconds, true)).is_null()  # once
	assert_int(_used.size()).is_equal(1)
	assert_int(director.use(top)).is_equal(-1)


func test_a_lookout_circles_the_landmarks_in_reach() -> void:
	var made := _built_director()
	var director: LookoutDirector = made[0]
	var tracker: EncounterTracker = made[2]
	var top: Lookout = made[4]
	var sampler := HeightSampler.new(TERRAIN, SEED)
	var in_reach := LandmarkPlan.near(
		top.centre.x,
		top.centre.z,
		SETTINGS.sight_reach,
		TERRAIN.landmarks,
		sampler,
		SEED,
		TERRAIN.sea_level,
		TERRAIN.hamlets
	)
	assert_int(in_reach.size()).is_greater(0)
	var known := in_reach[0]
	tracker.journal.find_landmark(known.key(), known.kind.id, 0.0, known.centre)
	var hinted := director.use(top)
	assert_int(hinted).is_equal(in_reach.size() - 1)
	assert_array(_used).is_equal([[top.key(), hinted]])
	assert_bool(tracker.journal.hints.has(known.key())).is_false()  # found already
	for landmark in in_reach.slice(1):
		var d := (
			Vector2(landmark.centre.x - top.centre.x, landmark.centre.z - top.centre.z).length()
		)
		var radius := maxf(
			minf(d * SETTINGS.hint_fraction, SETTINGS.hint_max_radius), HINTS.min_radius
		)
		assert_float(tracker.journal.hints.radius_of(landmark.key())).is_equal_approx(radius, 0.01)


func test_a_lookout_gets_its_card() -> void:
	var card: DiscoveryCard = auto_free(DiscoveryCard.new())
	card.settings = preload("res://data/ui/discovery_card.tres")
	card.journal = JOURNAL
	card.terrain = TERRAIN
	add_child(card)
	EventBus.lookout_used.emit("2,1", 3)
	card.enqueue_lookout("4,4", 0)
	await get_tree().process_frame
	assert_str(card.shown_name()).is_equal("A view from the top")
	assert_str((card.find_child("New", true, false) as Label).text).is_equal("Lookout!")
	assert_str((card.find_child("Hint", true, false) as Label).text).is_equal(
		"3 places circled on your map"
	)
	assert_int(card.waiting()).is_equal(1)
