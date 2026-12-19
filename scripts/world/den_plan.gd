class_name DenPlan
extends RefCounted
## Pure, deterministic placement of den sites (Phase 21): the world is cut into square cells of
## [member DenSettings.cell_size]; a cell holds a site with [member DenSettings.chance] (always
## tried near the start, so a few candidates lie close to it), at the first of up to
## [member DenSettings.tries] random spots that stands above the sea on gentle ground, clear of
## hamlets, landmarks and the start. Under rocks in [member DenSettings.rock_biomes], under
## roots elsewhere.
## [br][br]
## Not cached: a cell costs ≤ tries × 5 height samples, one biome lookup and a hamlet and a
## landmark lookup (both cached by their plans).

## Salt for den seeds.
const SALT: int = 0x5D3E7


## The den site of [param cell], or null. [param terrain] gives the sea level, the hamlets and
## the landmarks to keep clear of.
static func site(
	cell: Vector2i,
	settings: DenSettings,
	sampler: HeightSampler,
	world_seed: int,
	terrain: TerrainSettings
) -> DenSite:
	var rng := RandomNumberGenerator.new()
	rng.seed = HeightSampler.layer_seed(
		world_seed, SALT ^ (cell.x * 73856093) ^ (cell.y * 19349663)
	)
	var middle := (Vector2(cell) + Vector2(0.5, 0.5)) * settings.cell_size
	var start := Vector2(WorldController.NEW_GAME_POSITION.x, WorldController.NEW_GAME_POSITION.z)
	var near_start := middle.distance_to(start) <= settings.start_radius
	if rng.randf() >= settings.chance and not near_start:
		return null
	var margin := settings.cell_size * 0.1
	for i in settings.tries:
		var spot := (
			Vector2(cell) * settings.cell_size
			+ Vector2(
				rng.randf_range(margin, settings.cell_size - margin),
				rng.randf_range(margin, settings.cell_size - margin)
			)
		)
		var ground := sampler.height_at(spot.x, spot.y)
		if ground - terrain.sea_level < settings.above_water:
			continue
		if _slope(spot, ground, settings, sampler) > settings.max_slope:
			continue
		if spot.distance_to(start) <= settings.clearance:
			continue
		if _crowded(spot, settings, sampler, world_seed, terrain):
			continue
		var made := DenSite.new()
		made.cell = cell
		made.at = Vector3(spot.x, ground, spot.y)
		var resolver := sampler.resolver()
		var biome := resolver.dominant_at(spot.x, spot.y) if resolver != null else null
		made.rocky = biome != null and settings.rock_biomes.has(biome.id)
		made.yaw = rng.randf() * TAU
		made.seed = rng.randi()
		return made
	return null


## The den sites of the cells within [param radius] of absolute ([param x], [param z]), lying
## within it.
static func near(
	x: float,
	z: float,
	radius: float,
	settings: DenSettings,
	sampler: HeightSampler,
	world_seed: int,
	terrain: TerrainSettings
) -> Array[DenSite]:
	var out: Array[DenSite] = []
	var lo := Vector2i(
		floori((x - radius) / settings.cell_size), floori((z - radius) / settings.cell_size)
	)
	var hi := Vector2i(
		floori((x + radius) / settings.cell_size), floori((z + radius) / settings.cell_size)
	)
	for cx in range(lo.x, hi.x + 1):
		for cz in range(lo.y, hi.y + 1):
			var made := site(Vector2i(cx, cz), settings, sampler, world_seed, terrain)
			if made != null and Vector2(made.at.x - x, made.at.z - z).length() <= radius:
				out.append(made)
	return out


# The steepest rise over run from [param spot] to four points round it.
static func _slope(
	spot: Vector2, ground: float, settings: DenSettings, sampler: HeightSampler
) -> float:
	var steepest := 0.0
	var r := settings.slope_reach
	for offset in [Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]:
		var there: Vector2 = spot + offset
		steepest = maxf(steepest, absf(sampler.height_at(there.x, there.y) - ground) / r)
	return steepest


static func _crowded(
	spot: Vector2,
	settings: DenSettings,
	sampler: HeightSampler,
	world_seed: int,
	terrain: TerrainSettings
) -> bool:
	var water := terrain.sea_level
	if terrain.hamlets != null:
		var hamlets := HamletPlan.near(
			spot.x, spot.y, settings.clearance, terrain.hamlets, sampler, world_seed, water
		)
		if not hamlets.is_empty():
			return true
	var landmarks := terrain.landmarks
	if landmarks == null:
		return false
	var widest := 0.0
	for kind in landmarks.kinds:
		widest = maxf(widest, kind.footprint)
	for found in LandmarkPlan.near(
		spot.x,
		spot.y,
		widest + settings.clearance,
		landmarks,
		sampler,
		world_seed,
		water,
		terrain.hamlets
	):
		var gap := found.kind.footprint + settings.clearance
		if Vector2(found.centre.x - spot.x, found.centre.z - spot.y).length() <= gap:
			return true
	return false
