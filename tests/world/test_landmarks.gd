## Tests for the landmarks (Phase 21, ADR-013): where they are (deterministic, one per cell at
## most, in their biomes, on dry and level ground or in the shallows for a rookery, clear of
## hamlets and of tall plants), what the director builds for each shape (and frees when far),
## the shade of a great tree and the warmth of a hot spring, and how a find reaches the
## journal, its card, the Travel tab and the map.
extends GdUnitTestSuite

const TERRAIN: TerrainSettings = preload("res://data/world/terrain_settings.tres")
const JOURNAL: JournalSettings = preload("res://data/journal/journal.tres")
const SEEDS: Array[int] = [12345, 777, 2024]
## Cells looked at round the spawn: ±REACH cells of 1.4 km, every band of the cycle.
const REACH: int = 7

var _saved_seed: int
var _saved_minutes: float
var _reached: Array[String] = []
var _found: Array[StringName] = []


func before_test() -> void:
	LandmarkPlan.clear_cache()
	_saved_seed = GameState.world_seed
	_saved_minutes = GameState.game_minutes
	GameState.world_seed = SEEDS[0]
	_reached.clear()
	_found.clear()
	EventBus.landmark_reached.connect(_on_reached)
	EventBus.landmark_discovered.connect(_on_found)


func after_test() -> void:
	EventBus.landmark_reached.disconnect(_on_reached)
	EventBus.landmark_discovered.disconnect(_on_found)
	GameState.world_seed = _saved_seed
	GameState.game_minutes = _saved_minutes
	LandmarkPlan.clear_cache()


func _on_reached(key: String, _kind: StringName, _at: Vector3) -> void:
	_reached.append(key)


func _on_found(kind: StringName) -> void:
	_found.append(kind)


# Every landmark of the cells round the spawn for [param seed_value].
func _all(seed_value: int) -> Array[Landmark]:
	var sampler := HeightSampler.new(TERRAIN, seed_value)
	var out: Array[Landmark] = []
	for cx in range(-REACH, REACH):
		for cz in range(-REACH, REACH):
			var found := LandmarkPlan.landmark(
				Vector2i(cx, cz),
				TERRAIN.landmarks,
				sampler,
				seed_value,
				TERRAIN.sea_level,
				TERRAIN.hamlets
			)
			if found != null:
				out.append(found)
	return out


# The first landmark of kind [param id] round the spawn.
func _first(id: StringName) -> Landmark:
	for found in _all(SEEDS[0]):
		if found.kind.id == id:
			return found
	return null


func _director(at: Vector3) -> Array:
	var player: Node3D = auto_free(Node3D.new())
	add_child(player)
	player.global_position = GameState.local_position(at)
	var director: LandmarkDirector = auto_free(LandmarkDirector.new())
	director.terrain = TERRAIN
	director.player = player
	add_child(director)
	director.set_process(false)
	return [director, player]


func test_the_settings_are_valid_and_every_land_biome_has_a_kind() -> void:
	assert_array(Array(TERRAIN.landmarks.validate())).is_empty()
	for biome in TERRAIN.biomes.biomes:
		var kinds := TERRAIN.landmarks.kinds_for(biome.id)
		if biome.id == &"lakes":
			assert_array(kinds).is_empty()  # the island treasures are the lakes' landmarks
		else:
			(
				assert_array(kinds)
				. override_failure_message("no landmark in %s" % biome.id)
				. is_not_empty()
			)
	assert_object(TERRAIN.landmarks.find_kind(&"hot_spring")).is_not_null()
	assert_object(TERRAIN.landmarks.find_kind(&"nowhere")).is_null()


func test_landmarks_are_deterministic_and_every_kind_appears() -> void:
	var first := _all(SEEDS[0])
	LandmarkPlan.clear_cache()
	var again := _all(SEEDS[0])
	assert_int(again.size()).is_equal(first.size())
	for i in first.size():
		assert_vector(again[i].centre).is_equal(first[i].centre)
		assert_str(String(again[i].kind.id)).is_equal(String(first[i].kind.id))
	for seed_value in SEEDS:
		var kinds := {}
		for found in _all(seed_value):
			kinds[found.kind.id] = true
		assert_int(kinds.size()).is_equal(TERRAIN.landmarks.kinds.size())
	var other := _all(SEEDS[1])
	assert_bool(other.size() != first.size() or other[0].centre != first[0].centre).is_true()


func test_they_stand_in_their_biome_on_fitting_ground_clear_of_hamlets() -> void:
	var settings := TERRAIN.landmarks
	for seed_value in SEEDS:
		var sampler := HeightSampler.new(TERRAIN, seed_value)
		var resolver := sampler.resolver()
		var water := TERRAIN.sea_level
		for found in _all(seed_value):
			var kind := found.kind
			var at := Vector2(found.centre.x, found.centre.z)
			var area := Rect2(
				Vector2(found.cell) * settings.cell_size, Vector2.ONE * settings.cell_size
			)
			assert_bool(area.has_point(at)).is_true()
			assert_bool(kind.biomes.has(resolver.dominant_at(at.x, at.y).id)).is_true()
			var lowest := (
				water - settings.shallow_depth if kind.shallows else water + settings.above_water
			)
			assert_float(found.centre.y).is_greater_equal(lowest)
			for i in LandmarkPlan.EDGE_SAMPLES:
				var p := (
					at + Vector2.from_angle(i * TAU / LandmarkPlan.EDGE_SAMPLES) * kind.footprint
				)
				var h := sampler.height_at(p.x, p.y)
				assert_float(h).is_greater_equal(lowest)
				assert_float(absf(h - found.centre.y)).is_less_equal(settings.max_rise)
			var hamlets := HamletPlan.near(
				at.x,
				at.y,
				kind.footprint + settings.hamlet_gap,
				TERRAIN.hamlets,
				sampler,
				seed_value,
				water
			)
			assert_array(hamlets).is_empty()


func test_tall_plants_are_cleared_within_a_footprint() -> void:
	var sampler := HeightSampler.new(TERRAIN, SEEDS[0])
	var tall := {}
	for biome in TERRAIN.biomes.biomes:
		for entry in biome.vegetation:
			tall[entry.type.id] = entry.type.collision_radius > 0.0
	var cleared := VegetationScatterer.new(TERRAIN.biomes)
	cleared.landmarks = TERRAIN.landmarks
	cleared.hamlets = TERRAIN.hamlets
	var plain := VegetationScatterer.new(TERRAIN.biomes)
	plain.hamlets = TERRAIN.hamlets
	var near_cleared := 0
	var near_plain := 0
	var forest := 0
	for found in _all(SEEDS[0]):
		if found.kind.id != &"great_pine" or forest == 4:  # in the forest: trees all round
			continue
		forest += 1
		near_cleared += _tall_near(found, sampler, cleared, tall)
		near_plain += _tall_near(found, sampler, plain, tall)
	assert_int(forest).is_equal(4)
	assert_int(near_cleared).is_equal(0)
	assert_int(near_plain).is_greater(0)  # pines would stand there otherwise


# Tall plants within the footprint of [param found] (the chunks round it).
func _tall_near(
	found: Landmark, sampler: HeightSampler, scatterer: VegetationScatterer, tall: Dictionary
) -> int:
	var size := TERRAIN.chunk_size
	var coord := Vector2i(floori(found.centre.x / size), floori(found.centre.z / size))
	var at := Vector2(found.centre.x, found.centre.z)
	var count := 0
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var c := coord + Vector2i(dx, dz)
			var data := ChunkGenerator.generate_with(c, 0, TERRAIN, sampler, scatterer, SEEDS[0])
			for id: StringName in data.vegetation:
				if not tall.get(id, false):
					continue
				var buffer: PackedFloat32Array = data.vegetation[id]
				for n in data.vegetation_count(id):
					var o := n * VegetationScatterer.FLOATS_PER_INSTANCE
					var p := Vector2(c.x * size + buffer[o + 3], c.y * size + buffer[o + 11])
					count += int(p.distance_to(at) < found.kind.footprint)
	return count


func test_the_director_builds_each_shape_near_and_frees_it_far() -> void:
	var expected := {
		&"standing_stones": ["Stone0", "Stone6", "Altar"],
		&"great_pine": ["GreatTree"],
		&"fallen_giant": ["Trunk", "Mushrooms0"],
		&"heron_rookery": ["Trunk0", "Nest3"],
		&"granite_tor": ["Boulder0", "Boulder2"],
		&"hot_spring": ["Pool", "Rock0"],
		&"stone_arch": ["PillarL", "PillarR", "Lintel"],
		&"great_acacia": ["GreatTree"],
	}
	for id: StringName in expected:
		var found := _first(id)
		assert_object(found).override_failure_message("no %s" % id).is_not_null()
		var made := _director(found.centre + Vector3(80, 0, 0))
		var director: LandmarkDirector = made[0]
		var player: Node3D = made[1]
		director.refresh()
		var root := director.landmark_root(found.cell)
		assert_object(root).override_failure_message("%s not built" % id).is_not_null()
		assert_bool(root.is_in_group(FloatingOrigin.SHIFTABLE_GROUP)).is_true()
		assert_vector(root.global_position).is_equal_approx(
			GameState.local_position(found.centre), Vector3.ONE * 1e-3
		)
		for child: String in expected[id]:
			(
				assert_object(root.get_node_or_null(child))
				. override_failure_message("%s has no %s" % [id, child])
				. is_not_null()
			)
		var bodies := root.find_children("*", "StaticBody3D", false, false)
		if id != &"hot_spring":  # the pool is walked into
			assert_array(bodies).is_not_empty()
		for body: StaticBody3D in bodies:
			assert_int(body.collision_layer).is_equal(1)
		player.global_position = GameState.local_position(
			found.centre + Vector3(TERRAIN.landmarks.free_radius + 10.0, 0, 0)
		)
		director.refresh()
		assert_object(director.landmark_root(found.cell)).is_null()
		assert_array(director.built_cells()).not_contains([found.cell])


func test_a_great_tree_shades_and_a_hot_spring_is_restful() -> void:
	var pine := _first(&"great_pine")
	var director: LandmarkDirector = _director(pine.centre)[0]
	director.refresh()
	(
		assert_bool(director.is_shaded(GameState.local_position(pine.centre + Vector3(4, 0, 0))))
		. is_true()
	)
	var away := pine.centre + Vector3(pine.kind.shade_radius + 2.0, 0, 0)
	assert_bool(director.is_shaded(GameState.local_position(away))).is_false()
	assert_bool(director.is_cosy(GameState.local_position(pine.centre))).is_false()
	assert_bool(director.is_in_group(WorldStreamer.SHADE_GROUP)).is_true()
	assert_bool(director.is_in_group(Rester.COSY_GROUP)).is_true()
	var spring := _first(&"hot_spring")
	var other: LandmarkDirector = _director(spring.centre)[0]
	other.refresh()
	assert_bool(other.is_cosy(GameState.local_position(spring.centre + Vector3(2, 0, 2)))).is_true()
	var cold := spring.centre + Vector3(spring.kind.cosy_radius + 2.0, 0, 0)
	assert_bool(other.is_cosy(GameState.local_position(cold))).is_false()


func test_reaching_a_landmark_tells_the_journal_once() -> void:
	var found := _first(&"standing_stones")
	var made := _director(found.centre + Vector3(found.kind.discover_radius + 20.0, 0, 0))
	var director: LandmarkDirector = made[0]
	var player: Node3D = made[1]
	var tracker: EncounterTracker = auto_free(EncounterTracker.new())
	tracker.settings = JOURNAL
	tracker.player = player
	add_child(tracker)
	tracker.set_process(false)
	director.refresh()
	assert_array(_reached).is_empty()  # built, but not reached yet
	player.global_position = GameState.local_position(found.centre + Vector3(5, 0, 0))
	director.refresh()
	director.refresh()
	assert_array(_reached).is_equal([found.key(), found.key()] as Array[String])
	assert_array(_found).is_equal([&"standing_stones"] as Array[StringName])  # once
	assert_int(tracker.journal.landmark_count()).is_equal(1)
	var record: Dictionary = tracker.journal.landmarks_found()[0]
	assert_str(String(record.kind)).is_equal("standing_stones")
	assert_vector(record.at).is_equal(found.centre)


func test_the_director_works_out_one_new_cell_per_lookup() -> void:
	var found := _first(&"great_pine")
	LandmarkPlan.clear_cache()
	var director: LandmarkDirector = _director(found.centre)[0]
	var r := maxf(TERRAIN.landmarks.build_radius, TERRAIN.landmarks.widest_far_radius())
	var size := TERRAIN.landmarks.cell_size
	var cells := 0
	var lo := Vector2i(floori((found.centre.x - r) / size), floori((found.centre.z - r) / size))
	var hi := Vector2i(floori((found.centre.x + r) / size), floori((found.centre.z + r) / size))
	cells = (hi.x - lo.x + 1) * (hi.y - lo.y + 1)
	director.refresh()
	var cached := 0
	for cx in range(lo.x, hi.x + 1):
		for cz in range(lo.y, hi.y + 1):
			cached += int(LandmarkPlan.is_cached(Vector2i(cx, cz), SEEDS[0]))
	assert_int(cached).is_equal(1)
	for step in cells:
		director.refresh()
	assert_object(director.landmark_root(found.cell)).is_not_null()


func test_the_journal_saves_the_landmarks_and_loads_older_journals() -> void:
	var journal := AnimalJournal.new()
	(
		assert_bool(journal.find_landmark("3,-2", &"stone_arch", 900.0, Vector3(4500, 7, -2600)))
		. is_true()
	)
	(
		assert_bool(journal.find_landmark("3,-2", &"stone_arch", 1900.0, Vector3(4500, 7, -2600)))
		. is_false()
	)
	(
		assert_bool(journal.find_landmark("0,1", &"great_pine", 2400.0, Vector3(300, 12, 1500)))
		. is_true()
	)
	var copy := AnimalJournal.new()
	copy.from_dict(JSON.parse_string(JSON.stringify(journal.to_dict())))
	assert_int(copy.landmark_count()).is_equal(2)
	assert_bool(copy.has_landmark("0,1")).is_true()
	assert_bool(copy.has_landmark("9,9")).is_false()
	var first: Dictionary = copy.landmarks_found()[0]
	assert_str(String(first.kind)).is_equal("stone_arch")
	assert_vector(first.at).is_equal(Vector3(4500, 7, -2600))
	copy.from_dict({"version": 3, "seen": {}, "biomes": {}, "islands": {}})  # before landmarks
	assert_int(copy.landmark_count()).is_equal(0)


func test_a_find_gets_its_card_and_the_travel_tab_counts_it() -> void:
	var card: DiscoveryCard = auto_free(DiscoveryCard.new())
	card.settings = preload("res://data/ui/discovery_card.tres")
	card.journal = JOURNAL
	card.terrain = TERRAIN
	add_child(card)
	EventBus.landmark_discovered.emit(&"hot_spring")
	card.enqueue_landmark(&"nowhere")  # ignored
	await get_tree().process_frame
	assert_str(card.shown_name()).is_equal("A hot spring")
	assert_str((card.find_child("New", true, false) as Label).text).is_equal("Landmark!")
	assert_str((card.find_child("Hint", true, false) as Label).text).is_equal("Marked on your map")
	assert_object((card.find_child("Swatch", true, false) as ColorRect).color).is_equal(
		TERRAIN.landmarks.find_kind(&"hot_spring").color
	)
	assert_int(card.waiting()).is_equal(0)
	var journal := AnimalJournal.new()
	journal.find_landmark("1,2", &"hot_spring", 60.0, Vector3.ZERO)
	var page: TravelPage = auto_free(TravelPage.new())
	add_child(page)
	page.refresh(null, journal, JOURNAL, 9, 0.0)
	assert_str(page.row_text(&"landmarks")).is_equal("Landmarks found: 1")


func test_a_silhouette_shows_beyond_the_fog_and_fades_with_distance() -> void:
	var pine := _first(&"great_pine")
	var made := _director(pine.centre + Vector3(400, 0, 0))
	var director: LandmarkDirector = made[0]
	var player: Node3D = made[1]
	director.refresh()
	var far := director.silhouette_of(pine.cell)
	assert_object(far).is_not_null()
	assert_bool(far.is_in_group(FloatingOrigin.SHIFTABLE_GROUP)).is_true()
	assert_array(far.find_children("*", "StaticBody3D", true, false)).is_empty()  # only seen
	var meshes := far.find_children("*", "MeshInstance3D", true, false)
	if far is MeshInstance3D:
		meshes.append(far)
	assert_array(meshes).is_not_empty()
	var look := (meshes[0] as MeshInstance3D).material_override as StandardMaterial3D
	assert_object(look).is_not_null()
	assert_bool(look.disable_fog).is_true()
	assert_int(look.shading_mode).is_equal(BaseMaterial3D.SHADING_MODE_UNSHADED)
	assert_float(look.albedo_color.a).is_equal_approx(TERRAIN.landmarks.far_alpha, 1e-3)
	player.global_position = GameState.local_position(pine.centre + Vector3(60, 0, 0))
	director.refresh()
	assert_float(look.albedo_color.a).is_equal(0.0)  # close: the landmark itself shows
	player.global_position = GameState.local_position(pine.centre + Vector3(1500, 0, 0))
	director.refresh()
	assert_float(look.albedo_color.a).is_between(0.001, TERRAIN.landmarks.far_alpha * 0.5)
	player.global_position = GameState.local_position(
		pine.centre + Vector3(pine.kind.far_radius + 50.0, 0, 0)
	)
	director.refresh()
	assert_object(director.silhouette_of(pine.cell)).is_null()


func test_low_landmarks_have_no_silhouette_and_a_hot_spring_shows_its_steam() -> void:
	var giant := _first(&"fallen_giant")
	assert_float(giant.kind.far_radius).is_equal(0.0)
	var director: LandmarkDirector = _director(giant.centre + Vector3(400, 0, 0))[0]
	director.refresh()
	assert_object(director.silhouette_of(giant.cell)).is_null()
	var spring := _first(&"hot_spring")
	var other: LandmarkDirector = _director(spring.centre + Vector3(500, 0, 0))[0]
	other.refresh()
	var far := other.silhouette_of(spring.cell)
	assert_object(far).is_not_null()
	var column: GPUParticles3D = far.get_node("SteamColumn")
	var look := (column.draw_pass_1 as QuadMesh).material as StandardMaterial3D
	assert_bool(look.disable_fog).is_true()
	assert_float(look.albedo_color.v).is_greater(0.7)  # pale steam, not a dark shape
	assert_object(far.get_node_or_null("Pool")).is_null()


func test_every_kind_but_the_low_ones_is_seen_from_beyond_the_fog() -> void:
	var settings := TERRAIN.landmarks
	assert_float(settings.widest_far_radius()).is_greater(settings.build_radius)
	for kind in settings.kinds:
		if kind.id == &"fallen_giant":
			continue
		assert_float(kind.far_radius).override_failure_message(kind.id).is_greater(
			settings.far_fade.y * 3.0
		)


func test_a_far_silhouette_grows_with_the_distance_to_stay_readable() -> void:
	var settings := TERRAIN.landmarks
	assert_float(LandmarkDirector.far_scale(100.0, settings)).is_equal(1.0)
	assert_float(LandmarkDirector.far_scale(settings.far_ref_distance * 2.0, settings)).is_equal(
		2.0
	)
	assert_float(LandmarkDirector.far_scale(50000.0, settings)).is_equal(settings.far_max_scale)
	var pine := _first(&"great_pine")
	var made := _director(pine.centre + Vector3(1000, 0, 0))
	var director: LandmarkDirector = made[0]
	director.refresh()
	var far := director.silhouette_of(pine.cell)
	assert_float(far.scale.x).is_equal_approx(LandmarkDirector.far_scale(1000.0, settings), 1e-3)
