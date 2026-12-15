class_name LookoutDirector
extends Node3D
## Lookouts (Phase 21): builds a cairn on each hilltop of [LookoutPlan] near the fox and frees
## those left behind. Resting by a cairn not climbed before for
## [member LookoutSettings.rest_seconds] uses it, once: the map's fog clears in a wide circle
## ([member ExplorationTracker.explored]), every landmark not found within reach is circled on
## the map ([method LandmarkHinter.look_out]) and [code]EventBus.lookout_used[/code] brings its
## card. Close to a cairn not climbed yet, [code]EventBus.lookout_nearby[/code] fires once a
## second (the hint to rest there).
## [br][br]
## A cairn is one node in the floating-origin group: a few stacked stones and a collider.
## Budget: lookups once a second (at most one new cell worked out each, ≈ 2 ms); per frame, a
## distance test per cairn built (a handful) while resting.

## Stones in a cairn.
const STONES: int = 7

## Where lookouts are and what they do.
@export var settings: LookoutSettings
## The world (heights, sea level, hamlets and landmarks to keep clear of).
@export var terrain: TerrainSettings
## The map's memory, where the fog clears and climbed lookouts are kept.
@export var exploration: ExplorationTracker
## Circles the landmarks seen from the top (optional).
@export var hinter: LandmarkHinter
## The player's state machine: resting is being in [constant Rester.REST_STATE].
@export var state_machine: StateMachine
## The player; defaults to the [code]player[/code] group.
@export var player: Node3D

var _built: Dictionary[Vector2i, Node3D] = {}  # cell → its cairn
var _lookouts: Dictionary[Vector2i, Lookout] = {}
var _since: float = 1.0
var _rested: float = 0.0
var _sampler: HeightSampler
var _sampler_seed: int = -1
var _stone: StandardMaterial3D


func _process(delta: float) -> void:
	_since += delta
	if _since >= 1.0:
		_since = 0.0
		refresh()
	var resting := state_machine != null and state_machine.current_state_name() == Rester.REST_STATE
	watch(delta, resting)


## Builds cairns that came within reach and frees those left behind.
func refresh() -> void:
	var focus := _player()
	if focus == null or settings == null or terrain == null:
		return
	var at := GameState.absolute_position(focus.global_position)
	for cell: Vector2i in _built.keys():
		if _flat_distance(_lookouts[cell].centre, at) > settings.free_radius:
			_built[cell].queue_free()
			_built.erase(cell)
			_lookouts.erase(cell)
	for found in _nearby(at):
		if not _built.has(found.cell):
			_build(found)
	var close := unused_near(at)
	if close != null:
		EventBus.lookout_nearby.emit(close.key())


## Counts the fox's rest by a cairn not climbed yet; after
## [member LookoutSettings.rest_seconds] it is used. Returns the lookout used now, or null.
func watch(delta: float, resting: bool) -> Lookout:
	var focus := _player()
	if not resting or focus == null:
		_rested = 0.0
		return null
	var close := unused_near(GameState.absolute_position(focus.global_position))
	if close == null:
		_rested = 0.0
		return null
	_rested += delta
	if _rested < settings.rest_seconds:
		return null
	_rested = 0.0
	use(close)
	return close


## The cairn built within [member LookoutSettings.use_radius] of [param at] (absolute) and not
## climbed yet, or null.
func unused_near(at: Vector3) -> Lookout:
	if exploration == null or exploration.explored == null:
		return null
	for cell: Vector2i in _lookouts:
		var found := _lookouts[cell]
		if (
			_flat_distance(found.centre, at) <= settings.use_radius
			and not exploration.explored.has_lookout(found.key())
		):
			return found
	return null


## Uses [param found]: clears the map's fog round it, circles the landmarks in reach and tells.
## Returns how many landmarks were newly circled, or -1 when it was climbed before.
func use(found: Lookout) -> int:
	var explored := exploration.explored
	if not explored.mark_lookout(found.key(), found.centre):
		return -1
	explored.reveal(found.centre, settings.reveal_radius)
	var hinted := 0
	if hinter != null:
		hinted = hinter.look_out(
			found.centre, settings.sight_reach, settings.hint_fraction, settings.hint_max_radius
		)
	EventBus.lookout_used.emit(found.key(), hinted)
	return hinted


## Cells of the cairns built now.
func built_cells() -> Array[Vector2i]:
	return _built.keys()


## The cairn of [param cell], or null.
func cairn_of(cell: Vector2i) -> Node3D:
	return _built.get(cell)


## Seconds rested by the current cairn so far.
func rested() -> float:
	return _rested


# Lookouts within the build radius; works out at most one new cell this call.
func _nearby(at: Vector3) -> Array[Lookout]:
	var out: Array[Lookout] = []
	var sampler := _sampler_for()
	var r := settings.build_radius
	var lo := Vector2i(
		floori((at.x - r) / settings.cell_size), floori((at.z - r) / settings.cell_size)
	)
	var hi := Vector2i(
		floori((at.x + r) / settings.cell_size), floori((at.z + r) / settings.cell_size)
	)
	var budget := 1
	for cx in range(lo.x, hi.x + 1):
		for cz in range(lo.y, hi.y + 1):
			var cell := Vector2i(cx, cz)
			if not LookoutPlan.is_cached(cell, GameState.world_seed):
				if budget == 0:
					continue
				budget -= 1
			var found := LookoutPlan.lookout(cell, settings, sampler, GameState.world_seed, terrain)
			if found != null and _flat_distance(found.centre, at) <= r:
				out.append(found)
	return out


# A cairn: stones stacked smaller and smaller, each a little off the one below, and a collider.
func _build(found: Lookout) -> void:
	if _stone == null:
		_stone = StandardMaterial3D.new()
		_stone.albedo_color = Color(0.5, 0.48, 0.45)
		_stone.roughness = 0.95
	var root := Node3D.new()
	root.name = "Cairn_%d_%d" % [found.cell.x, found.cell.y]
	root.add_to_group(FloatingOrigin.SHIFTABLE_GROUP)
	add_child(root)
	root.global_position = GameState.local_position(found.centre)
	var rng := RandomNumberGenerator.new()
	rng.seed = found.seed
	var size := settings.cairn_height / 1.8
	var y := -0.12 * size  # sunk a little into the slope
	for i in STONES:
		var t := float(i) / (STONES - 1)
		var radius := lerpf(0.8, 0.22, t) * size * rng.randf_range(0.9, 1.1)
		var thick := radius * rng.randf_range(0.6, 0.85)
		var mesh := SphereMesh.new()  # few facets: a rough, flat stone
		mesh.radius = radius
		mesh.height = thick
		mesh.radial_segments = 6
		mesh.rings = 2
		var stone := MeshInstance3D.new()
		stone.name = "Stone%d" % i
		stone.mesh = mesh
		stone.material_override = _stone
		var drift := Vector2.from_angle(rng.randf() * TAU) * radius * 0.2
		stone.position = Vector3(drift.x, y + thick * 0.5, drift.y)
		stone.rotation = Vector3(
			rng.randf_range(-0.15, 0.15), rng.randf() * TAU, rng.randf_range(-0.15, 0.15)
		)
		stone.scale = Vector3(rng.randf_range(0.8, 1.2), 1.0, rng.randf_range(0.8, 1.2))
		root.add_child(stone)
		y += thick * 0.85
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1
	body.collision_mask = 0
	var collider := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.7 * size
	shape.height = settings.cairn_height
	collider.shape = shape
	body.add_child(collider)
	body.position = Vector3(0.0, settings.cairn_height * 0.5, 0.0)
	root.add_child(body)
	_built[found.cell] = root
	_lookouts[found.cell] = found


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _sampler_for() -> HeightSampler:
	if _sampler == null or _sampler_seed != GameState.world_seed:
		_sampler = HeightSampler.new(terrain, GameState.world_seed)
		_sampler_seed = GameState.world_seed
	return _sampler


func _player() -> Node3D:
	if player != null and is_instance_valid(player):
		return player
	return get_tree().get_first_node_in_group(Animal.PLAYER_GROUP) as Node3D
