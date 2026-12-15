class_name FindDirector
extends Node3D
## Finds (Phase 21): builds the finds of [FindPlan] lying near the fox that show now (dawn,
## night or wet-ground kinds only then, [method FindSettings.shows]) and were not picked up
## yet, and frees the others. Each is a few small meshes with a soft glint over it, and an
## [Interactable] (a PICK_UP interaction, the sniff animation): picking it up records it in
## the journal ([member AnimalJournal.finds]), frees it for good and emits
## [code]EventBus.find_collected[/code] (a card the first time of a kind).
## [br][br]
## A find is one node in the floating-origin group. Budget: a look every
## [member FindSettings.interval] — about 16 cells, each a biome lookup and a height sample —
## and per frame one alpha write on the shared glint material.

## Where finds lie and when they show.
@export var settings: FindSettings
## The world (heights, sea level, biomes).
@export var terrain: TerrainSettings
## The journal keeping what was picked up.
@export var encounters: EncounterTracker
## Wet ground for after-rain finds (optional: without it they never show).
@export var weather: Weather
## The player; defaults to the [code]player[/code] group.
@export var player: Node3D

var _built: Dictionary[String, Node3D] = {}  # find key → its root
var _finds: Dictionary[String, Find] = {}
var _since: float = 0.0
var _clock: float = 0.0
var _sampler: HeightSampler
var _sampler_seed: int = -1
var _looks: Dictionary[StringName, Array] = {}  # kind id → [main, accent] materials
var _actions: Dictionary[StringName, InteractionDefinition] = {}
var _glint: StandardMaterial3D


func _process(delta: float) -> void:
	_clock += delta
	if _glint != null:
		var pulse := 0.5 + 0.5 * sin(_clock * TAU * settings.glint_rate)
		_glint.albedo_color.a = settings.glint_alpha * pulse
	_since += delta
	if _since >= settings.interval:
		_since = 0.0
		refresh()


## Builds the finds that came within reach and show now; frees the rest.
func refresh() -> void:
	var focus := _player()
	if focus == null or settings == null or terrain == null or encounters == null:
		return
	var at := GameState.absolute_position(focus.global_position)
	var minutes := GameState.time_of_day()
	var wetness := weather.wetness if weather != null else 0.0
	var collected := encounters.journal.finds
	for key: String in _built.keys():
		var found := _finds[key]
		var d := Vector2(found.at.x - at.x, found.at.z - at.z).length()
		if (
			d > settings.free_radius
			or collected.is_picked(key)
			or not settings.shows(found.kind, minutes, wetness)
		):
			_drop(key)
	for found in FindPlan.near(
		at.x,
		at.z,
		settings.build_radius,
		settings,
		_sampler_for(),
		GameState.world_seed,
		terrain.sea_level
	):
		var key := found.key()
		if (
			not _built.has(key)
			and not collected.is_picked(key)
			and settings.shows(found.kind, minutes, wetness)
		):
			_build(found)


## Keys of the finds built now.
func built_keys() -> Array[String]:
	return _built.keys()


## The node of the find [param key], or null.
func node_of(key: String) -> Node3D:
	return _built.get(key)


## The find [param key] built now, or null.
func find_of(key: String) -> Find:
	return _finds.get(key)


## Picks up the find [param key] (what its interaction does when it completes). Returns
## whether it was the first of its kind.
func pick(key: String) -> bool:
	var found: Find = _finds.get(key)
	if found == null:
		return false
	var first := encounters.journal.finds.collect(key, found.kind.id, GameState.game_minutes)
	_drop(key)
	EventBus.find_collected.emit(found.kind.id, first)
	return first


func _drop(key: String) -> void:
	_built[key].queue_free()
	_built.erase(key)
	_finds.erase(key)


func _build(found: Find) -> void:
	var root := Node3D.new()
	root.name = "Find_%d_%d" % [found.cell.x, found.cell.y]
	root.add_to_group(FloatingOrigin.SHIFTABLE_GROUP)
	add_child(root)
	root.global_position = GameState.local_position(found.at)
	var look := Node3D.new()
	look.name = "Look"
	look.rotation.y = found.yaw
	look.scale = Vector3.ONE * settings.look_scale
	root.add_child(look)
	var rng := RandomNumberGenerator.new()
	rng.seed = found.seed
	FindShapes.build(look, found.kind, _looks_of(found.kind), rng)
	root.add_child(_glint_quad(found.kind))
	var area := Interactable.new()
	area.name = "Pick"
	area.definition = _action_of(found.kind)
	var reach := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = settings.reach + found.kind.size * settings.look_scale * 0.5
	reach.shape = sphere
	area.add_child(reach)
	area.position = Vector3.UP * 0.1
	area.consumed.connect(pick.bind(found.key()))
	root.add_child(area)
	_built[found.key()] = root
	_finds[found.key()] = found


# A soft glint floating just over the find, its alpha pulsing (one material for all).
func _glint_quad(kind: FindKind) -> MeshInstance3D:
	if _glint == null:
		_glint = StandardMaterial3D.new()
		_glint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_glint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_glint.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		_glint.albedo_texture = FindShapes.glint_texture()
		_glint.albedo_color = Color(1.0, 0.97, 0.85, settings.glint_alpha)
		_glint.no_depth_test = false
	var quad := QuadMesh.new()
	var shown_size := kind.size * settings.look_scale
	quad.size = Vector2.ONE * maxf(0.5, shown_size * 1.2)
	var shown := MeshInstance3D.new()
	shown.name = "Glint"
	shown.mesh = quad
	shown.material_override = _glint
	shown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shown.position = Vector3.UP * (shown_size * 0.4 + 0.15)
	return shown


func _looks_of(kind: FindKind) -> Array:
	if not _looks.has(kind.id):
		_looks[kind.id] = [FindShapes.material(kind.color), FindShapes.material(kind.accent)]
	return _looks[kind.id]


func _action_of(kind: FindKind) -> InteractionDefinition:
	if not _actions.has(kind.id):
		var action := InteractionDefinition.new()
		action.id = kind.id
		action.type = InteractionDefinition.Type.PICK_UP
		action.prompt = "Pick up the %s" % kind.display_name.to_lower()
		action.mode = InteractionDefinition.Mode.ONCE
		action.animation = &"sniff"
		action.duration = settings.pick_seconds
		action.regrowth_minutes = 1.0  # unavailable once picked (it is freed anyway)
		_actions[kind.id] = action
	return _actions[kind.id]


func _sampler_for() -> HeightSampler:
	if _sampler == null or _sampler_seed != GameState.world_seed:
		_sampler = HeightSampler.new(terrain, GameState.world_seed)
		_sampler_seed = GameState.world_seed
	return _sampler


func _player() -> Node3D:
	if player != null and is_instance_valid(player):
		return player
	return get_tree().get_first_node_in_group(Animal.PLAYER_GROUP) as Node3D
