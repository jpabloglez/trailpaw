class_name FindPlan
extends RefCounted
## Pure, deterministic placement of finds (Phase 21): the world is cut into square cells of
## [member FindSettings.cell_size]; a cell, seeded per (world seed, cell), holds a find with
## [member FindSettings.chance] at one random spot on dry ground. Its kind is drawn by weight
## among the kinds of the spot's dominant biome; kinds of the water's edge
## ([member FindKind.near_water]) only where the ground is within
## [member FindSettings.shore_band] above the water. When it shows is the director's business.
## [br][br]
## Not cached: a cell costs a few random numbers, one biome lookup and one height sample.

## Salt for find seeds.
const SALT: int = 0x3F1D5


## The find of [param cell], or null.
static func find(
	cell: Vector2i, settings: FindSettings, sampler: HeightSampler, world_seed: int, water: float
) -> Find:
	var resolver := sampler.resolver()
	if resolver == null or settings.kinds.is_empty():
		return null
	var rng := RandomNumberGenerator.new()
	rng.seed = HeightSampler.layer_seed(
		world_seed, SALT ^ (cell.x * 73856093) ^ (cell.y * 19349663)
	)
	if rng.randf() >= settings.chance:
		return null
	var spot := (Vector2(cell) + Vector2(rng.randf(), rng.randf())) * settings.cell_size
	var ground := sampler.height_at(spot.x, spot.y)
	var above := ground - water
	if above < settings.shore_band.x:
		return null
	var shore := above <= settings.shore_band.y
	var total := 0.0
	var fitting: Array[FindKind] = []
	for kind in settings.kinds_for(resolver.dominant_at(spot.x, spot.y).id):
		if shore or not kind.near_water:
			fitting.append(kind)
			total += kind.weight
	if fitting.is_empty():
		return null
	var pick := rng.randf() * total
	var chosen := fitting[-1]
	for kind in fitting:
		pick -= kind.weight
		if pick < 0.0:
			chosen = kind
			break
	var made := Find.new()
	made.cell = cell
	made.at = Vector3(spot.x, ground, spot.y)
	made.kind = chosen
	made.yaw = rng.randf() * TAU
	made.seed = rng.randi()
	return made


## The finds of the cells within [param radius] of absolute ([param x], [param z]), lying
## within it.
static func near(
	x: float,
	z: float,
	radius: float,
	settings: FindSettings,
	sampler: HeightSampler,
	world_seed: int,
	water: float
) -> Array[Find]:
	var out: Array[Find] = []
	var lo := Vector2i(
		floori((x - radius) / settings.cell_size), floori((z - radius) / settings.cell_size)
	)
	var hi := Vector2i(
		floori((x + radius) / settings.cell_size), floori((z + radius) / settings.cell_size)
	)
	for cx in range(lo.x, hi.x + 1):
		for cz in range(lo.y, hi.y + 1):
			var made := find(Vector2i(cx, cz), settings, sampler, world_seed, water)
			if made != null and Vector2(made.at.x - x, made.at.z - z).length() <= radius:
				out.append(made)
	return out
