class_name FaunaDirector
extends Node3D
## Brings the world to life around the player: each full-detail (LOD 0) chunk rolls its herd
## with [FaunaPlan] when it loads, agents appear on the ground (dry, not too steep, never right
## next to the player), and leave when their chunk stops being full detail or they fall beyond
## [member FaunaSettings.despawn_distance]. At most [member FaunaSettings.max_agents] live at once,
## and a herd spawns whole or not at all (as one [FaunaHerd], so it stays together). Young
## (Phase 22) spawn by their mother and are left out when she could not appear. At their
## drinking hours ([member FaunaSpecies.drink_hours]: dusk), a herd looks once a day for water
## near it ([method find_shore]) and, when there is some, goes to drink. Animals react as much as
## their species trusts the fox ([member friends], Phase 23, [FriendshipEffects]).
##
## AI LOD by distance to the player: full rate within [member FaunaSettings.full_radius], a
## slower brain, movement every [member FaunaSettings.mid_stride] ticks and no ground alignment up
## to [member FaunaSettings.mid_radius], frozen (no
## physics, no animation) beyond.
## [br][br]
## Budget: herds are queued and started ≤ [member FaunaSettings.spawns_per_frame] per frame
## (≈ 1 ms each: a model instance and an animation tree over a shared clip library, after
## [method warm_up]); LOD and despawn checks run at 4 Hz over ≤ 10 agents, and at most one
## look for water per check (≤ rings × directions + radius / step rays). The AI itself costs
## ≈ 0.65 ms/frame for 10 animals at full rate (measured, WSL).

## LOD tiers.
enum Tier { FULL, MID, FROZEN }

## LOD and despawn checks per second.
const CHECK_HZ: float = 4.0

## Population and LOD.
@export var settings: FaunaSettings
## Terrain settings (chunk size, biome table).
@export var terrain: TerrainSettings
## Source of loaded chunks (optional; tests call [method sync] directly).
@export var streamer: WorldStreamer
## Scene instanced for each animal.
@export var agent_scene: PackedScene
## The player (distances, spawn clearance); defaults to the [code]player[/code] group.
@export var player: Node3D
## How much each species trusts the fox (optional: strangers without it).
@export var friends: FriendshipTracker

var _agents: Array[FaunaAgent] = []
var _agent_chunk: Dictionary[FaunaAgent, Vector2i] = {}
var _rolled: Dictionary[Vector2i, bool] = {}
var _queue: Array = []
var _members: Array = []  # [spawn, coord, herd, slot] of the herd being spawned, one per frame
var _resolver: BiomeResolver
var _since_check: float = 0.0
var _reactions: Dictionary[FaunaSpecies, FaunaProfile] = {}  # adapted to its trust
var _away_chunk: Vector2i = Vector2i.ZERO  # where the companion comes from…
var _away_slot: int = -1  # …and its place in that herd (−1: nobody is away)
var _ray := PhysicsRayQueryParameters3D.new()


func _ready() -> void:
	_ray.collision_mask = 1
	if streamer != null:
		streamer.chunks_changed.connect(sync_from_streamer)
	EventBus.friendship_tier_reached.connect(_on_tier_reached)
	add_to_group(WorldStreamer.DEBUG_LINES_GROUP)
	warm_up()


## Instances every species of the biome tables once, out of sight, so their one-off costs
## (first model instance, shared clip library) are paid while loading rather than when the
## first herd appears (~5 ms each).
func warm_up() -> void:
	if terrain == null or terrain.biomes == null or agent_scene == null:
		return
	var seen := {}
	for biome in terrain.biomes.biomes:
		for entry in biome.fauna:
			if entry.species == null or seen.has(entry.species):
				continue
			seen[entry.species] = true
			var agent := agent_scene.instantiate() as FaunaAgent
			agent.fauna = entry.species
			agent.process_mode = Node.PROCESS_MODE_DISABLED
			agent.visible = false
			agent.position = Vector3(0.0, -10000.0, 0.0)
			add_child(agent)
			agent.free()


func _process(delta: float) -> void:
	for i in settings.spawns_per_frame:
		if _members.is_empty():
			if _queue.is_empty():
				break
			_start_herd(_queue.pop_front())
		if not _members.is_empty():
			var member: Array = _members.pop_front()
			var herd := member[2] as FaunaHerd
			var agent: FaunaAgent = null
			if not is_away(member[1], member[3]):
				agent = _spawn(member[0], member[1], herd)
			if agent != null:
				agent.origin_chunk = member[1]
				agent.origin_slot = member[3]
				herd.add(agent, member[3])
	_since_check += delta
	if _since_check >= 1.0 / CHECK_HZ:
		_since_check = 0.0
		update_agents()


## Syncs with the [member streamer]'s full-detail chunks.
func sync_from_streamer() -> void:
	var lod0: Array[Vector2i] = []
	for coord in streamer.loaded_coords():
		if streamer.get_chunk(coord).lod == 0:
			lod0.append(coord)
	sync(lod0)


## Rolls newly available full-detail chunks and removes animals whose chunk is gone.
func sync(lod0_coords: Array[Vector2i]) -> void:
	var available := {}
	for coord in lod0_coords:
		available[coord] = true
	for agent: FaunaAgent in _agents.duplicate():
		if not available.has(_agent_chunk[agent]):
			_despawn(agent)
	for coord: Vector2i in _rolled.keys():
		if not available.has(coord):
			_rolled.erase(coord)  # rolls again (identically) when it comes back
	_queue = _queue.filter(func(herd: Array) -> bool: return available.has(herd[1]))
	_members = _members.filter(func(member: Array) -> bool: return available.has(member[1]))
	for coord in lod0_coords:
		if _rolled.has(coord):
			continue
		_rolled[coord] = true
		var spawns := FaunaPlan.roll(
			coord, terrain.chunk_size, _biome_at(coord), GameState.world_seed, settings.herd_spread
		)
		if spawns.is_empty():
			continue
		var species: FaunaSpecies = spawns[0][0]
		if not species.is_out(GameState.time_of_day() / 60.0):
			_rolled.erase(coord)  # its herd is not out yet: roll this chunk again later
			continue
		_queue.append([spawns, coord])


## Applies the AI LOD and removes animals that wandered too far from the player.
func update_agents() -> void:
	var focus := _player()
	if focus == null:
		return
	for agent: FaunaAgent in _agents.duplicate():
		var distance := agent.horizontal_distance_to(focus.global_position)
		if distance > settings.despawn_distance:
			_despawn(agent)
			continue
		set_tier(agent, tier_for(distance))
	plan_drinks()


## Sends a herd whose drinking hours have come, and that has not looked today, to water near
## it, if any (one herd per call). Returns the herd sent, or null.
func plan_drinks() -> FaunaHerd:
	var hour := GameState.time_of_day() / 60.0
	var day := floori(GameState.game_minutes / GameState.DAY_MINUTES)
	for agent in _agents:
		var herd := agent.herd
		if (
			herd == null
			or herd.drink_day == day
			or herd.is_drinking()
			or not agent.fauna.drinks_at(hour)
		):
			continue
		herd.drink_day = day  # one look a day, water or not
		var centre := herd.centroid()
		var shore := find_shore(centre) if centre != Vector3.INF else []
		if shore.is_empty():
			continue
		herd.start_drinking(shore[0], shore[1], settings.shore_spacing, settings.drink_give_up)
		return herd
	return null


## The shore of the nearest water round [param from] (local) within
## [member FaunaSettings.drink_search_radius]: [code][shore: Vector3, toward: Vector3][/code],
## the last dry ground on the way there and the way into the water; empty when none is near.
func find_shore(from: Vector3) -> Array:
	if is_inf(GameState.water_level) or not is_inside_tree():
		return []
	var water := Vector3.INF
	for ring in range(1, settings.drink_rings + 1):
		var distance := settings.drink_search_radius * ring / settings.drink_rings
		for d in settings.drink_directions:
			var angle := TAU * d / settings.drink_directions
			var point := from + Vector3(cos(angle), 0.0, sin(angle)) * distance
			if _is_water(point):
				water = point
				break
		if water != Vector3.INF:
			break
	if water == Vector3.INF:
		return []
	var toward := Vector3(water.x - from.x, 0.0, water.z - from.z)
	var length := toward.length()
	toward /= length
	var shore := Vector3.INF
	var walked := 0.0
	while walked < length:
		var point := from + toward * walked
		if _is_water(point):
			break
		var ground := ground_at(point)
		if ground != Vector3.INF:
			shore = ground
		walked += settings.shore_step
	if shore == Vector3.INF:
		return []
	return [shore, toward]


## LOD tier for an animal [param distance] metres from the player.
func tier_for(distance: float) -> Tier:
	if distance <= settings.full_radius:
		return Tier.FULL
	if distance <= settings.mid_radius:
		return Tier.MID
	return Tier.FROZEN


## Puts [param agent] in [param tier].
func set_tier(agent: FaunaAgent, tier: Tier) -> void:
	var voice := agent.get_node_or_null("%Voice") as AnimalVoice
	if voice != null:
		voice.enabled = tier == Tier.FULL  # only nearby animals call
	if tier == Tier.FROZEN:
		agent.process_mode = Node.PROCESS_MODE_DISABLED
		return
	agent.process_mode = Node.PROCESS_MODE_INHERIT
	var aligner := agent.get_node_or_null("%GroundAligner") as GroundAligner
	if aligner != null:
		aligner.level = tier != Tier.FULL  # no ground probes beyond the full-detail radius
	agent.tick_stride = 1 if tier == Tier.FULL else settings.mid_stride
	if agent.brain != null:
		agent.brain.tick_hz = settings.full_hz if tier == Tier.FULL else settings.mid_hz


## Animals alive now.
func agents() -> Array[FaunaAgent]:
	return _agents


## Herds and herd members still waiting to spawn (tests and tools).
func pending() -> int:
	return _queue.size() + _members.size()


## Lets go of [param agent]: it no longer leaves with its chunk nor counts for the cap (a
## companion, Phase 23). It stays in the world as it is.
func release(agent: FaunaAgent) -> void:
	_agents.erase(agent)
	_agent_chunk.erase(agent)


## Takes [param agent] (back) as an animal of the chunk it stands in.
func adopt(agent: FaunaAgent) -> void:
	if _agents.has(agent):
		return
	var at := GameState.absolute_position(agent.global_position) / terrain.chunk_size
	_agents.append(agent)
	_agent_chunk[agent] = Vector2i(floori(at.x), floori(at.z))


## The animal of place [param slot] in the herd of chunk [param coord] is travelling: the herd
## spawns without it, so there is no double (−1: nobody is away).
func set_away(coord: Vector2i, slot: int) -> void:
	_away_chunk = coord
	_away_slot = slot


## Whether the animal of place [param slot] in the herd of chunk [param coord] is travelling.
func is_away(coord: Vector2i, slot: int) -> bool:
	return _away_slot >= 0 and slot == _away_slot and coord == _away_chunk


## The species of the biomes' tables with [param id], or null.
func find_species(id: StringName) -> FaunaSpecies:
	if terrain != null and terrain.biomes != null:
		for biome in terrain.biomes.biomes:
			for entry in biome.fauna:
				if entry.species != null and entry.species.id == id:
					return entry.species
	return null


## A grown animal of [param species] standing at [param ground] (local), in the world but not
## among those the director looks after ([method adopt]).
func make_agent(species: FaunaSpecies, decision_seed: int, ground: Vector3) -> FaunaAgent:
	return _make(species, decision_seed, ground, null)


## Dry, gentle ground under [param local] (INF when unsuitable or not loaded).
func ground_at(local: Vector3) -> Vector3:
	_ray.from = Vector3(local.x, 300.0, local.z)
	_ray.to = Vector3(local.x, -300.0, local.z)
	var hit := get_world_3d().direct_space_state.intersect_ray(_ray)
	if hit.is_empty():
		return Vector3.INF
	var at: Vector3 = hit.position
	if at.y < GameState.water_level + 0.3:
		return Vector3.INF
	if (hit.normal as Vector3).y < cos(deg_to_rad(settings.max_spawn_slope)):
		return Vector3.INF
	return at


## Lines for the F3 overlay.
func get_debug_lines() -> PackedStringArray:
	var tiers := [0, 0, 0]
	var focus := _player()
	if focus != null:
		for agent in _agents:
			tiers[tier_for(agent.horizontal_distance_to(focus.global_position))] += 1
	return PackedStringArray(
		[
			(
				"fauna %d/%d (full %d, mid %d, frozen %d) queued %d"
				% [
					_agents.size(),
					settings.max_agents,
					tiers[0],
					tiers[1],
					tiers[2],
					_queue.size(),
				]
			)
		]
	)


# Starts spawning the herd [param entry] ([spawns, chunk]) — its members then appear one per
# frame — or skips it when it would not fit under the cap whole (it rolls again, identically,
# when its chunk comes back).
func _start_herd(entry: Array) -> void:
	var spawns: Array = entry[0]
	if _agents.size() + spawns.size() > settings.max_agents:
		return
	var herd := FaunaHerd.new()
	herd.leash = settings.herd_leash
	herd.alarm_radius = settings.alarm_radius
	herd.alarm_seconds = settings.alarm_seconds
	for slot in spawns.size():
		_members.append([spawns[slot], entry[1], herd, slot])


func _spawn(spawn: Array, coord: Vector2i, herd: FaunaHerd = null) -> FaunaAgent:
	var species: FaunaSpecies = spawn[0]
	var mother: FaunaAgent = null
	if spawn.size() > 3 and int(spawn[3]) >= 0:
		mother = herd.member_at(int(spawn[3])) if herd != null else null
		if mother == null and herd != null and is_away(coord, int(spawn[3])):
			mother = herd.any_adult()  # hers is travelling with the fox
		if mother == null:
			return null  # no young without its mother
	var absolute_xz: Vector2 = spawn[1]
	var local := GameState.local_position(Vector3(absolute_xz.x, 0.0, absolute_xz.y))
	var focus := _player()
	if focus != null:
		var d := Vector2(local.x - focus.global_position.x, local.z - focus.global_position.z)
		if d.length() < settings.min_spawn_distance:
			return null
	var ground := ground_at(local)
	if ground == Vector3.INF:
		return null
	var agent := _make(species, spawn[2], ground, mother)
	_agents.append(agent)
	_agent_chunk[agent] = coord
	return agent


func _make(
	species: FaunaSpecies, decision_seed: int, ground: Vector3, mother: FaunaAgent
) -> FaunaAgent:
	var agent := agent_scene.instantiate() as FaunaAgent
	agent.fauna = species
	agent.reactions = _reactions_of(species)
	agent.decision_seed = decision_seed
	(agent.get_node("StateMachine/Drink") as FaunaDrinkState).drink_seconds = settings.drink_seconds
	if mother != null:
		agent.young = true
		agent.mother = mother
	agent.position = ground + Vector3.UP * 0.1
	agent.rotation.y = float(decision_seed % 628) / 100.0
	add_child(agent)
	return agent


# How [param species] reacts to the fox now (one shared copy per species).
func _reactions_of(species: FaunaSpecies) -> FaunaProfile:
	if friends == null:
		return species.profile
	if not _reactions.has(species):
		var friendship := friends.friendship
		_reactions[species] = FriendshipEffects.adapted(
			species.profile, friendship.tier(species.id), friendship.settings
		)
	return _reactions[species]


# A species trusts the fox more: its animals already out change at once.
func _on_tier_reached(species_id: StringName, _tier: int) -> void:
	for species: FaunaSpecies in _reactions.keys():
		if species.id == species_id:
			_reactions.erase(species)
	for agent in _agents:
		if agent.fauna.id == species_id:
			agent.reactions = _reactions_of(agent.fauna)


func _despawn(agent: FaunaAgent) -> void:
	_agents.erase(agent)
	_agent_chunk.erase(agent)
	agent.queue_free()


# Whether there is water at least [member FaunaSettings.drink_min_depth] deep at [param local].
func _is_water(local: Vector3) -> bool:
	_ray.from = Vector3(local.x, GameState.water_level + 40.0, local.z)
	_ray.to = Vector3(local.x, GameState.water_level - 40.0, local.z)
	var hit := get_world_3d().direct_space_state.intersect_ray(_ray)
	return (
		not hit.is_empty()
		and GameState.water_level - (hit.position as Vector3).y >= settings.drink_min_depth
	)


func _biome_at(coord: Vector2i) -> BiomeDefinition:
	if terrain == null or terrain.biomes == null:
		return null
	if _resolver == null:
		_resolver = BiomeResolver.new(terrain.biomes, GameState.world_seed)
	var centre := (Vector2(coord) + Vector2(0.5, 0.5)) * terrain.chunk_size
	return _resolver.dominant_at(centre.x, centre.y)


func _player() -> Node3D:
	if player == null and is_inside_tree():
		player = get_tree().get_first_node_in_group(Animal.PLAYER_GROUP) as Node3D
	return player
