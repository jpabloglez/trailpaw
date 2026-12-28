class_name GrassBender
extends Node
## Tells the foliage shader where the fox and the animals nearest to it are, so grass leans out
## of their way (Phase 24). The companion comes first, then the nearest animals, as many as
## [member QualityPreset.bending_animals] allows; the fox always bends the grass.
## [br][br]
## Each one is a global shader uniform ([constant PARAMS]): xyz its position in the scene, w how
## far around it plants bend (0 = nobody). Positions are local to the floating origin, like the
## plants', and are sent again right after an origin shift.
## [br][br]
## Budget: one pass over the agents (≤ 10) 4 times a second; per frame 4 uniforms and no
## allocations. In the shader, 4 distances per vertex of the types that bend
## ([member VegetationType.bend]).

## Global shader uniforms, declared in [code]project.godot[/code]; the first is the fox.
const PARAMS: Array[StringName] = [&"bender_0", &"bender_1", &"bender_2", &"bender_3"]
## Places for animals other than the fox.
const ANIMAL_SLOTS: int = 3
## Choices of the nearest animals per second.
const CHECK_HZ: float = 4.0

## Reach and fading.
@export var settings: GrassBendSettings
## The fox.
@export var player: Node3D
## The animals around (optional).
@export var director: FaunaDirector
## Who travels with the fox (optional).
@export var keeper: CompanionKeeper

var _values: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
var _animals: Array[Node3D] = [null, null, null]
var _chosen: Array[Node3D] = [null, null, null]
var _strength: Array[float] = [0.0, 0.0, 0.0]
var _since: float = INF


func _ready() -> void:
	EventBus.origin_shifted.connect(_on_origin_shifted)


func _process(delta: float) -> void:
	_since += delta
	if _since >= 1.0 / CHECK_HZ:
		_since = 0.0
		choose()
	update(delta)


func _exit_tree() -> void:
	for i in PARAMS.size():
		_send(i, Vector4.ZERO)


## Picks who bends the grass besides the fox: the companion, then the nearest within
## [member GrassBendSettings.animal_range].
func choose() -> void:
	_chosen.fill(null)
	var limit := mini(Settings.quality.bending_animals, ANIMAL_SLOTS)
	if player == null:
		return
	for i in limit:
		_chosen[i] = _next_animal()


## Follows everyone and fades those who come and go over [param delta] seconds.
func update(delta: float) -> void:
	_send(0, _packed(player, 1.0) if player != null else Vector4.ZERO)
	var step := delta / settings.fade_seconds
	for i in ANIMAL_SLOTS:
		if not is_instance_valid(_animals[i]):
			_animals[i] = null
			_strength[i] = 0.0
		var stays := _animals[i] != null and _chosen.has(_animals[i])
		_strength[i] = move_toward(_strength[i], 1.0 if stays else 0.0, step)
		if not stays and _strength[i] <= 0.0:
			_animals[i] = _newcomer()
		var animal := _animals[i]
		_send(i + 1, _packed(animal, _strength[i]) if animal != null else Vector4.ZERO)


## What was last sent for [constant PARAMS] number [param index] (for tests and tools).
func value(index: int) -> Vector4:
	return _values[index]


## The animal in place [param slot], or null.
func animal_at(slot: int) -> Node3D:
	return _animals[slot] if is_instance_valid(_animals[slot]) else null


## The best animal not chosen yet, or null.
func _next_animal() -> Node3D:
	var companion := keeper.companion() if keeper != null else null
	if companion != null and not _chosen.has(companion) and _distance(companion) < _reach():
		return companion
	if director == null:
		return null
	var best: Node3D = null
	var nearest := _reach()
	for agent in director.agents():
		if not is_instance_valid(agent) or _chosen.has(agent):
			continue
		var distance := _distance(agent)
		if distance < nearest:
			nearest = distance
			best = agent
	return best


## A chosen animal without a place, or null.
func _newcomer() -> Node3D:
	for i in ANIMAL_SLOTS:
		if is_instance_valid(_chosen[i]) and not _animals.has(_chosen[i]):
			return _chosen[i]
	return null


func _reach() -> float:
	return settings.animal_range


func _distance(node: Node3D) -> float:
	return node.global_position.distance_to(player.global_position)


## Where [param node] is drawn this frame, and its reach.
func _packed(node: Node3D, strength: float) -> Vector4:
	var at := node.get_global_transform_interpolated().origin
	return Vector4(at.x, at.y, at.z, settings.radius * strength)


func _send(index: int, packed: Vector4) -> void:
	if _values[index] == packed:
		return
	_values[index] = packed
	RenderingServer.global_shader_parameter_set(PARAMS[index], packed)


func _on_origin_shifted(offset: Vector3) -> void:
	for i in PARAMS.size():
		var moved := _values[i]
		if moved.w > 0.0:
			_send(i, Vector4(moved.x - offset.x, moved.y, moved.z - offset.z, moved.w))
