class_name LandmarkPlan
extends RefCounted
## Pure, deterministic placement of landmarks (Phase 21, ADR-013). The world is cut into square
## cells of [member LandmarkSettings.cell_size]; each cell, seeded per (world seed, cell), tries
## a few random spots. A spot fits when the kinds of its dominant biome are not empty, the
## ground there and along its footprint's edge is dry (shallow water for a rookery) and rises
## or falls at most [member LandmarkSettings.max_rise], and it stands clear of hamlets. The
## first fitting spot gets one of those kinds.
## [br][br]
## Terrain heights are not changed. Tall plants are cleared within a landmark's footprint
## ([method circles_in]).
## [br][br]
## Thread-safe: computed once per (seed, cell) under a mutex and cached for the session, so chunk
## workers and the main thread see the same landmarks. Budget: a cell costs ≤ tries × (1 biome
## lookup + 9 height samples) plus a hamlet lookup per spot that fits, once.

## Points sampled round a footprint's edge.
const EDGE_SAMPLES: int = 8
## Salt for landmark seeds.
const SALT: int = 0x1A9D3

static var _cache: Dictionary = {}  # Vector3i(seed, cell.x, cell.y) → Landmark or null
static var _mutex := Mutex.new()


## The landmark of [param cell], or null (cached). [param hamlets] may be null (no hamlets).
static func landmark(
	cell: Vector2i,
	settings: LandmarkSettings,
	sampler: HeightSampler,
	world_seed: int,
	water: float,
	hamlets: HamletSettings = null
) -> Landmark:
	var key := Vector3i(world_seed, cell.x, cell.y)
	_mutex.lock()
	var found: bool = _cache.has(key)
	var cached: Landmark = _cache.get(key)
	_mutex.unlock()
	if found:
		return cached
	var made := _make(cell, settings, sampler, world_seed, water, hamlets)
	_mutex.lock()
	_cache[key] = made
	_mutex.unlock()
	return made


## Whether [param cell] has been worked out already ([method landmark] would not compute).
static func is_cached(cell: Vector2i, world_seed: int) -> bool:
	_mutex.lock()
	var found: bool = _cache.has(Vector3i(world_seed, cell.x, cell.y))
	_mutex.unlock()
	return found


## Landmarks within [param radius] of absolute ([param x], [param z]).
static func near(
	x: float,
	z: float,
	radius: float,
	settings: LandmarkSettings,
	sampler: HeightSampler,
	world_seed: int,
	water: float,
	hamlets: HamletSettings = null
) -> Array[Landmark]:
	var out: Array[Landmark] = []
	var lo := Vector2i(
		floori((x - radius) / settings.cell_size), floori((z - radius) / settings.cell_size)
	)
	var hi := Vector2i(
		floori((x + radius) / settings.cell_size), floori((z + radius) / settings.cell_size)
	)
	for cx in range(lo.x, hi.x + 1):
		for cz in range(lo.y, hi.y + 1):
			var found := landmark(Vector2i(cx, cz), settings, sampler, world_seed, water, hamlets)
			if found != null and Vector2(found.centre.x - x, found.centre.z - z).length() <= radius:
				out.append(found)
	return out


## Clearings touching the absolute rectangle [param rect], as the [VegetationScatterer] reads
## them: (x, z, radius, 0) — no tall plant inside. Usually empty.
static func circles_in(
	rect: Rect2,
	settings: LandmarkSettings,
	sampler: HeightSampler,
	world_seed: int,
	water: float,
	hamlets: HamletSettings = null
) -> PackedVector4Array:
	var out := PackedVector4Array()
	var centre := rect.get_center()
	var widest := 0.0
	for kind in settings.kinds:
		widest = maxf(widest, kind.footprint)
	var radius := rect.size.length() * 0.5 + widest
	for found in near(centre.x, centre.y, radius, settings, sampler, world_seed, water, hamlets):
		out.append(Vector4(found.centre.x, found.centre.z, found.kind.footprint, 0.0))
	return out


## Forgets every cached landmark (tests).
static func clear_cache() -> void:
	_mutex.lock()
	_cache.clear()
	_mutex.unlock()


static func _make(
	cell: Vector2i,
	settings: LandmarkSettings,
	sampler: HeightSampler,
	world_seed: int,
	water: float,
	hamlets: HamletSettings
) -> Landmark:
	var resolver := sampler.resolver()
	if resolver == null or settings.kinds.is_empty():
		return null
	var rng := RandomNumberGenerator.new()
	rng.seed = HeightSampler.layer_seed(
		world_seed, SALT ^ (cell.x * 73856093) ^ (cell.y * 19349663)
	)
	if rng.randf() >= settings.chance:
		return null
	var area := Rect2(Vector2(cell) * settings.cell_size, Vector2.ONE * settings.cell_size)
	for attempt in settings.tries:
		var spot := area.position + Vector2(rng.randf(), rng.randf()) * settings.cell_size
		var fitting := settings.kinds_for(resolver.dominant_at(spot.x, spot.y).id)
		if fitting.is_empty():
			continue
		var kind := fitting[rng.randi() % fitting.size()]
		var ground := sampler.height_at(spot.x, spot.y)
		if not _fits(spot, ground, kind, settings, sampler, water):
			continue
		if (
			hamlets != null
			and _near_hamlet(spot, kind, settings, sampler, world_seed, water, hamlets)
		):
			continue
		var made := Landmark.new()
		made.cell = cell
		made.centre = Vector3(spot.x, ground, spot.y)
		made.kind = kind
		made.yaw = rng.randf() * TAU
		made.seed = rng.randi()
		return made
	return null


# Whether the ground round [param spot] is dry (or shallow, for a rookery) and level enough
# for the footprint of [param kind].
static func _fits(
	spot: Vector2,
	ground: float,
	kind: LandmarkKind,
	settings: LandmarkSettings,
	sampler: HeightSampler,
	water: float
) -> bool:
	var lowest := water - settings.shallow_depth if kind.shallows else water + settings.above_water
	if ground < lowest:
		return false
	for i in EDGE_SAMPLES:
		var p := spot + Vector2.from_angle(i * TAU / EDGE_SAMPLES) * kind.footprint
		var h := sampler.height_at(p.x, p.y)
		if h < lowest or absf(h - ground) > settings.max_rise:
			return false
	return true


static func _near_hamlet(
	spot: Vector2,
	kind: LandmarkKind,
	settings: LandmarkSettings,
	sampler: HeightSampler,
	world_seed: int,
	water: float,
	hamlets: HamletSettings
) -> bool:
	var gap := kind.footprint + settings.hamlet_gap
	return not HamletPlan.near(spot.x, spot.y, gap, hamlets, sampler, world_seed, water).is_empty()
