## Tests for finds (Phase 21): placement deterministic, on dry ground and of the spot's biome
## (shore kinds at the water's edge); dawn, night and wet-ground kinds only then; the
## collection (first of a kind, picked spots, save); the director building, picking up and
## never rebuilding a picked find; and the first find's card.
extends GdUnitTestSuite

const TERRAIN: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const SETTINGS: FindSettings = preload("res://data/world/finds.tres")
const JOURNAL: JournalSettings = preload("res://data/journal/journal.tres")
const SEED: int = 12345

var _saved_seed: int
var _saved_minutes: float
var _collected: Array = []


func before_test() -> void:
	_saved_seed = GameState.world_seed
	_saved_minutes = GameState.game_minutes
	GameState.world_seed = SEED
	_collected.clear()
	EventBus.find_collected.connect(_on_collected)


func after_test() -> void:
	EventBus.find_collected.disconnect(_on_collected)
	GameState.world_seed = _saved_seed
	GameState.game_minutes = _saved_minutes


func _on_collected(kind: StringName, first: bool) -> void:
	_collected.append([kind, first])


func test_settings_and_kinds_are_valid_and_every_biome_has_finds() -> void:
	assert_array(Array(SETTINGS.validate())).is_empty()
	for biome in TERRAIN.biomes.biomes:
		(
			assert_array(SETTINGS.kinds_for(biome.id))
			. override_failure_message(String(biome.id))
			. is_not_empty()
		)
	assert_object(SETTINGS.find_kind(&"pine_cone")).is_not_null()
	assert_object(SETTINGS.find_kind(&"nothing")).is_null()


func test_finds_are_deterministic_dry_and_of_their_biome() -> void:
	var sampler := HeightSampler.new(TERRAIN, SEED)
	var resolver := sampler.resolver()
	var made := 0
	for cx in range(-60, 60, 4):
		for cz in range(-60, 60, 4):
			var cell := Vector2i(cx, cz)
			var found := FindPlan.find(cell, SETTINGS, sampler, SEED, TERRAIN.sea_level)
			var again := FindPlan.find(cell, SETTINGS, sampler, SEED, TERRAIN.sea_level)
			if found == null:
				assert_object(again).is_null()
				continue
			made += 1
			assert_vector(again.at).is_equal(found.at)
			assert_object(again.kind).is_same(found.kind)
			var area := Rect2(Vector2(cell) * SETTINGS.cell_size, Vector2.ONE * SETTINGS.cell_size)
			assert_bool(area.has_point(Vector2(found.at.x, found.at.z))).is_true()
			var above := found.at.y - TERRAIN.sea_level
			assert_float(above).is_greater_equal(SETTINGS.shore_band.x)
			var biome := resolver.dominant_at(found.at.x, found.at.z).id
			assert_bool(found.kind.biomes.has(biome)).is_true()
			if found.kind.near_water:
				assert_float(above).is_less_equal(SETTINGS.shore_band.y)
	assert_int(made).is_greater(100)


func test_rare_kinds_show_only_at_their_time() -> void:
	var owl := SETTINGS.find_kind(&"owl_feather")  # night
	var heron := SETTINGS.find_kind(&"heron_feather")  # dawn
	var clover := SETTINGS.find_kind(&"four_leaf_clover")  # after rain
	var cone := SETTINGS.find_kind(&"pine_cone")
	assert_bool(SETTINGS.shows(owl, 23 * 60.0, 0.0)).is_true()
	assert_bool(SETTINGS.shows(owl, 2 * 60.0, 0.0)).is_true()  # past midnight
	assert_bool(SETTINGS.shows(owl, 12 * 60.0, 0.0)).is_false()
	assert_bool(SETTINGS.shows(heron, 6 * 60.0, 0.0)).is_true()
	assert_bool(SETTINGS.shows(heron, 9 * 60.0, 0.0)).is_false()
	assert_bool(SETTINGS.shows(heron, 6 * 60.0 + 1440.0 * 3, 0.0)).is_true()  # any day
	assert_bool(SETTINGS.shows(clover, 12 * 60.0, SETTINGS.wet_ground)).is_true()
	assert_bool(SETTINGS.shows(clover, 12 * 60.0, 0.1)).is_false()
	assert_bool(SETTINGS.shows(cone, 3 * 60.0, 0.0)).is_true()
	assert_bool(owl.is_rare()).is_true()
	assert_bool(cone.is_rare()).is_false()


func test_the_collection_counts_kinds_and_remembers_picked_spots() -> void:
	var journal := AnimalJournal.new()
	var finds := journal.finds
	assert_bool(finds.collect("1,2", &"pine_cone", 100.0)).is_true()
	assert_bool(finds.collect("1,2", &"pine_cone", 110.0)).is_false()  # same spot
	assert_bool(finds.collect("3,2", &"pine_cone", 120.0)).is_false()  # not the first
	assert_int(finds.count(&"pine_cone")).is_equal(2)
	assert_int(finds.count(&"owl_feather")).is_equal(0)
	assert_int(finds.kind_count()).is_equal(1)
	var copy := AnimalJournal.new()
	copy.from_dict(JSON.parse_string(JSON.stringify(journal.to_dict())))
	assert_int(copy.finds.count(&"pine_cone")).is_equal(2)
	assert_bool(copy.finds.is_picked("3,2")).is_true()
	copy.from_dict({"version": 5, "seen": {}})  # an older journal
	assert_int(copy.finds.kind_count()).is_equal(0)
	copy.finds.from_dict({"kinds": {"a": "nonsense", "b": {"count": 0}}, "picked": "x"})
	assert_int(copy.finds.kind_count()).is_equal(0)


# A director with the fox at [param at] (absolute) and its journal.
func _director(at: Vector3, settings: FindSettings = SETTINGS) -> Array:
	var player: Node3D = auto_free(Node3D.new())
	add_child(player)
	player.global_position = GameState.local_position(at)
	var tracker: EncounterTracker = auto_free(EncounterTracker.new())
	tracker.settings = JOURNAL
	tracker.player = player
	add_child(tracker)
	tracker.set_process(false)
	var director: FindDirector = auto_free(FindDirector.new())
	director.settings = settings
	director.terrain = TERRAIN
	director.encounters = tracker
	director.player = player
	add_child(director)
	director.set_process(false)
	return [director, tracker, player]


func test_finds_near_the_fox_are_built_picked_up_once_and_freed() -> void:
	GameState.game_minutes = 12 * 60.0  # noon: no dawn or night kinds
	var made := _director(Vector3(32, 0, 32))
	var director: FindDirector = made[0]
	var tracker: EncounterTracker = made[1]
	director.refresh()
	var keys := director.built_keys()
	assert_int(keys.size()).is_greater(0)
	for key in keys:
		var kind := director.find_of(key).kind
		assert_int(kind.when).is_not_equal(FindKind.When.DAWN)
		assert_int(kind.when).is_not_equal(FindKind.When.NIGHT)
	var key: String = keys[0]
	var found := director.find_of(key)
	var node := director.node_of(key)
	assert_object(node.find_child("Glint", false, false)).is_not_null()
	assert_int(node.get_node("Look").get_child_count()).is_greater(0)
	var area: Interactable = node.get_node("Pick")
	assert_int(area.definition.type).is_equal(InteractionDefinition.Type.PICK_UP)
	assert_bool(area.definition.is_valid()).is_true()
	assert_str(area.definition.prompt).is_equal(
		"Pick up the %s" % found.kind.display_name.to_lower()
	)
	area.consume_target(0)  # the interaction completes
	assert_bool(tracker.journal.finds.is_picked(key)).is_true()
	assert_int(tracker.journal.finds.count(found.kind.id)).is_equal(1)
	assert_array(_collected).is_equal([[found.kind.id, true]])
	assert_array(director.built_keys()).not_contains([key])
	director.refresh()
	assert_array(director.built_keys()).not_contains([key])  # gone for good


func test_a_dawn_find_shows_at_dawn_only() -> void:
	var dawn_kind: FindKind = SETTINGS.find_kind(&"heron_feather").duplicate()
	dawn_kind.near_water = false
	var everywhere: Array[StringName] = []
	for biome in TERRAIN.biomes.biomes:
		everywhere.append(biome.id)
	dawn_kind.biomes = everywhere  # a new array: the kind's own stays as it is
	var settings: FindSettings = SETTINGS.duplicate()
	settings.kinds = [dawn_kind]
	settings.chance = 1.0
	GameState.game_minutes = 12 * 60.0
	var made := _director(Vector3(32, 0, 32), settings)
	var director: FindDirector = made[0]
	director.refresh()
	assert_array(director.built_keys()).is_empty()
	GameState.game_minutes = 6 * 60.0
	director.refresh()
	assert_int(director.built_keys().size()).is_greater(0)
	GameState.game_minutes = 9 * 60.0
	director.refresh()
	assert_array(director.built_keys()).is_empty()


func test_only_the_first_find_of_a_kind_gets_a_card() -> void:
	var card: DiscoveryCard = auto_free(DiscoveryCard.new())
	card.settings = preload("res://data/ui/discovery_card.tres")
	card.journal = JOURNAL
	card.terrain = TERRAIN
	card.finds = SETTINGS
	add_child(card)
	EventBus.find_collected.emit(&"pine_cone", true)
	EventBus.find_collected.emit(&"pine_cone", false)
	EventBus.find_collected.emit(&"made_up", true)
	await get_tree().process_frame
	assert_str(card.shown_name()).is_equal("Pine cone")
	assert_str((card.find_child("New", true, false) as Label).text).is_equal("New find!")
	assert_str((card.find_child("Hint", true, false) as Label).text).is_equal("Added to your finds")
	assert_int(card.waiting()).is_equal(0)
