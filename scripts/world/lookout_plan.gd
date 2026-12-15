class_name LookoutPlan
extends RefCounted
## Pure, deterministic placement of lookouts (Phase 21): the world is cut into square cells of
## [member LookoutSettings.cell_size]; in each, the highest of a grid of samples climbs uphill
## (steps halving when none rises) to the top of its hill. The top is a lookout when it is a
## true local maximum inside the cell, stands [member LookoutSettings.min_prominence] above the
## ground round it, above the sea, and clear of hamlets and landmarks. Flat land has none.
## [br][br]
## Cached per (seed, cell) under a mutex. Budget: a cell costs grid² + ≤ 8 × climb iterations
## + 16 height samples, and a hamlet and a landmark lookup (both cached), once.

## Salt for lookout seeds.
const SALT: int = 0x7C3A1
## Directions tried while climbing and checking the top.
const DIRECTIONS: int = 8
## The climb stops when its step is this short (m); the top is checked this far round.
const FINEST_STEP: float = 2.0

static var _cache: Dictionary = {}  # Vector3i(seed, cell.x, cell.y) → Lookout or null
static var _mutex := Mutex.new()


## The lookout of [param cell], or null (cached). [param terrain] gives the sea level, the
## hamlets and the landmarks to keep clear of.
static func lookout(
	cell: Vector2i,
	settings: LookoutSettings,
	sampler: HeightSampler,
	world_seed: int,
	terrain: TerrainSettings
) -> Lookout:
	var key := Vector3i(world_seed, cell.x, cell.y)
	_mutex.lock()
	var found: bool = _cache.has(key)
	var cached: Lookout = _cache.get(key)
	_mutex.unlock()
	if found:
		return cached
	var made := _make(cell, settings, sampler, world_seed, terrain)
	_mutex.lock()
	_cache[key] = made
	_mutex.unlock()
	return made


## Whether [param cell] has been worked out already.
static func is_cached(cell: Vector2i, world_seed: int) -> bool:
	_mutex.lock()
	var found: bool = _cache.has(Vector3i(world_seed, cell.x, cell.y))
	_mutex.unlock()
	return found


## Lookouts within [param radius] of absolute ([param x], [param z]).
static func near(
	x: float,
	z: float,
	radius: float,
	settings: LookoutSettings,
	sampler: HeightSampler,
	world_seed: int,
	terrain: TerrainSettings
) -> Array[Lookout]:
	var out: Array[Lookout] = []
	var lo := Vector2i(
		floori((x - radius) / settings.cell_size), floori((z - radius) / settings.cell_size)
	)
	var hi := Vector2i(
		floori((x + radius) / settings.cell_size), floori((z + radius) / settings.cell_size)
	)
	for cx in range(lo.x, hi.x + 1):
		for cz in range(lo.y, hi.y + 1):
			var found := lookout(Vector2i(cx, cz), settings, sampler, world_seed, terrain)
			if found != null and Vector2(found.centre.x - x, found.centre.z - z).length() <= radius:
				out.append(found)
	return out


## Forgets every cached lookout (tests).
static func clear_cache() -> void:
	_mutex.lock()
	_cache.clear()
	_mutex.unlock()


static func _make(
	cell: Vector2i,
	settings: LookoutSettings,
	sampler: HeightSampler,
	world_seed: int,
	terrain: TerrainSettings
) -> Lookout:
	var area := Rect2(Vector2(cell) * settings.cell_size, Vector2.ONE * settings.cell_size)
	var top := _highest_sample(area, settings, sampler)
	var height := sampler.height_at(top.x, top.y)
	var step := settings.climb_step
	var moves := 0
	while step >= FINEST_STEP and moves < settings.climb_steps:
		var best := top
		var best_height := height
		for i in DIRECTIONS:
			var p := top + Vector2.from_angle(i * TAU / DIRECTIONS) * step
			if not area.has_point(p):
				continue
			var h := sampler.height_at(p.x, p.y)
			if h > best_height:
				best = p
				best_height = h
		if best == top:
			step *= 0.5
		else:
			top = best
			height = best_height
			moves += 1
	if not _is_peak(top, height, sampler):
		return null
	if height < terrain.sea_level + settings.above_water:
		return null
	var prominence := height - _ring_mean(top, settings.prominence_radius, sampler)
	if prominence < settings.min_prominence:
		return null
	if _crowded(top, settings, sampler, world_seed, terrain):
		return null
	var made := Lookout.new()
	made.cell = cell
	made.centre = Vector3(top.x, height, top.y)
	made.prominence = prominence
	made.seed = HeightSampler.layer_seed(
		world_seed, SALT ^ (cell.x * 73856093) ^ (cell.y * 19349663)
	)
	return made


# The highest of a grid of samples inside [param area] (cell centres of the grid).
static func _highest_sample(
	area: Rect2, settings: LookoutSettings, sampler: HeightSampler
) -> Vector2:
	var best := area.get_center()
	var best_height := -INF
	var cell := area.size.x / settings.grid
	for gx in settings.grid:
		for gz in settings.grid:
			var p := area.position + Vector2(gx + 0.5, gz + 0.5) * cell
			var h := sampler.height_at(p.x, p.y)
			if h > best_height:
				best = p
				best_height = h
	return best


# Whether nothing round [param top] (at the finest step) is higher.
static func _is_peak(top: Vector2, height: float, sampler: HeightSampler) -> bool:
	for i in DIRECTIONS:
		var p := top + Vector2.from_angle(i * TAU / DIRECTIONS) * FINEST_STEP
		if sampler.height_at(p.x, p.y) > height:
			return false
	return true


static func _ring_mean(at: Vector2, radius: float, sampler: HeightSampler) -> float:
	var total := 0.0
	for i in DIRECTIONS:
		var p := at + Vector2.from_angle(i * TAU / DIRECTIONS) * radius
		total += sampler.height_at(p.x, p.y)
	return total / DIRECTIONS


static func _crowded(
	top: Vector2,
	settings: LookoutSettings,
	sampler: HeightSampler,
	world_seed: int,
	terrain: TerrainSettings
) -> bool:
	var water := terrain.sea_level
	if terrain.hamlets != null:
		var hamlets := HamletPlan.near(
			top.x, top.y, settings.clearance, terrain.hamlets, sampler, world_seed, water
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
		top.x,
		top.y,
		widest + settings.clearance,
		landmarks,
		sampler,
		world_seed,
		water,
		terrain.hamlets
	):
		var gap := found.kind.footprint + settings.clearance
		if Vector2(found.centre.x - top.x, found.centre.z - top.y).length() <= gap:
			return true
	return false
