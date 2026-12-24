class_name CompanionKeeper
extends Node
## Looks after the animal that travels with the fox (Phase 23): one at a time, a grown animal
## of a species that is a friend, from [method invite] until [method say_goodbye]. It takes it
## over from the [FaunaDirector] (which removes animals with their chunk) and its herd.
## [br][br]
## The companion walks by itself ([FaunaCompanionState]); when it is left behind
## ([member CompanionSettings.lost_distance], or stuck for a while) and the fox is on land, it
## turns up near the fox where the camera does not look. Far away it stands frozen, because the
## ground there is no longer solid.
## [br][br]
## Budget: 4 checks a second; at most one ray per check, or [constant ARRIVE_ANGLES] rays when it
## has to catch up. The animal itself costs as any other at full rate (≈ 0.07 ms/frame, WSL).

## Group to find the keeper.
const GROUP: StringName = &"companion_keeper"
## Checks per second.
const CHECK_HZ: float = 4.0
## Where it may turn up, from straight behind the camera (degrees).
const ARRIVE_ANGLES: Array[float] = [0.0, 30.0, -30.0, 60.0, -60.0]
## Half the width taken as in view around an animal (m).
const VIEW_MARGIN: float = 1.5
## This far below the fox it has fallen through the world (m).
const FALLEN: float = 60.0

## How it keeps up.
@export var settings: CompanionSettings
## Where the animals come from and go back to.
@export var director: FaunaDirector
## How much each species trusts the fox.
@export var friends: FriendshipTracker
## The player; defaults to the [code]player[/code] group.
@export var player: Animal
## What the player sees; defaults to the viewport's camera.
@export var camera: Camera3D

var _companion: FaunaAgent
var _since: float = 0.0
var _behind: float = 0.0  # seconds beyond the stuck distance
var _frozen: bool = false


func _ready() -> void:
	add_to_group(GROUP)


func _physics_process(delta: float) -> void:
	_since += delta
	if _since >= 1.0 / CHECK_HZ:
		check(_since)
		_since = 0.0


## The animal travelling with the fox, or null.
func companion() -> FaunaAgent:
	return _companion if is_instance_valid(_companion) else null


## Whether [param agent] would come along: grown, wild, of a species that is a friend, with
## nobody else travelling, and not leaving its young alone.
func can_invite(agent: FaunaAgent) -> bool:
	if companion() != null or agent.young or agent.fauna == null:
		return false
	if friends.friendship.tier(agent.fauna.id) != Friendship.Tier.FRIEND:
		return false
	return _young_of(agent).is_empty() or _other_adult(agent) != null


## [param agent] starts to travel with the fox. Returns whether it does.
func invite(agent: FaunaAgent) -> bool:
	if not can_invite(agent):
		return false
	for young in _young_of(agent):
		young.mother = _other_adult(agent)
	if agent.herd != null:
		agent.herd.remove(agent)
		agent.herd = null
	director.release(agent)
	director.set_tier(agent, FaunaDirector.Tier.FULL)
	_companion = agent
	_behind = 0.0
	_frozen = false
	agent.companion = true
	agent.state_machine.transition_to(FaunaDecision.COMPANION)
	EventBus.companion_joined.emit(agent.fauna.id)
	return true


## The companion stays here and is a wild animal again.
func say_goodbye() -> void:
	var agent := companion()
	_companion = null
	if agent == null:
		return
	agent.companion = false
	agent.home = agent.global_position
	agent.stay_awake(agent.brain.profile.awake_minutes)
	agent.state_machine.transition_to(FaunaDecision.WANDER)
	director.adopt(agent)
	EventBus.companion_left.emit(agent.fauna.id)


## Sees to it that the companion is not lost; [param elapsed] seconds passed since the last
## check.
func check(elapsed: float) -> void:
	var agent := companion()
	var fox := _player()
	if agent == null or fox == null:
		return
	var distance := agent.horizontal_distance_to(fox.global_position)
	var fallen := agent.global_position.y < fox.global_position.y - FALLEN
	_behind = _behind + elapsed if distance > settings.stuck_distance else 0.0
	_freeze(agent, distance)
	if distance <= settings.lost_distance and _behind < settings.stuck_seconds and not fallen:
		return
	if fox.movement.swimming or not fox.movement.is_grounded():
		return  # it waits for the fox to come ashore
	if not fallen and _in_view(agent.global_position):
		return  # nobody vanishes in plain sight
	catch_up()


## Brings the companion near the fox, where the camera does not look. Returns whether there
## was a place for it.
func catch_up() -> bool:
	var agent := companion()
	var spot := arrival_spot()
	if agent == null or spot == Vector3.INF:
		return false
	var to_fox := _player().global_position - spot
	agent.global_position = spot + Vector3.UP * 0.1
	agent.rotation.y = atan2(-to_fox.x, -to_fox.z)
	agent.velocity = Vector3.ZERO
	agent.reset_physics_interpolation()
	_behind = 0.0
	_freeze(agent, 0.0)
	return true


## Dry, gentle ground near the fox and out of sight, or [constant Vector3.INF].
func arrival_spot() -> Vector3:
	var fox := _player()
	if fox == null:
		return Vector3.INF
	var eye := _camera()
	var back := eye.global_basis.z if eye != null else fox.global_basis.z
	back = Vector3(back.x, 0.0, back.z).normalized()
	for angle in ARRIVE_ANGLES:
		var direction := back.rotated(Vector3.UP, deg_to_rad(angle))
		var at := director.ground_at(fox.global_position + direction * settings.arrive_distance)
		if (
			at != Vector3.INF
			and absf(at.y - fox.global_position.y) <= settings.arrive_height
			and not _in_view(at)
		):
			return at
	return Vector3.INF


# Freezes [param agent] beyond the solid ground, and wakes it when there is ground again.
func _freeze(agent: FaunaAgent, distance: float) -> void:
	if distance > settings.freeze_distance:
		if not _frozen:
			_frozen = true
			director.set_tier(agent, FaunaDirector.Tier.FROZEN)
	elif _frozen and director.ground_at(agent.global_position) != Vector3.INF:
		_frozen = false
		director.set_tier(agent, FaunaDirector.Tier.FULL)


func _in_view(where: Vector3) -> bool:
	var eye := _camera()
	if eye == null:
		return false
	var side := eye.global_basis.x * VIEW_MARGIN
	for offset: Vector3 in [Vector3.ZERO, side, -side]:
		if EncounterTracker.on_screen(eye, where + Vector3.UP * 0.5 + offset):
			return true
	return false


# The young whose mother is [param agent].
func _young_of(agent: FaunaAgent) -> Array[FaunaAgent]:
	var out: Array[FaunaAgent] = []
	if agent.herd != null:
		for member in agent.herd.members:
			if is_instance_valid(member) and member.mother == agent:
				out.append(member)
	return out


# Another grown animal of [param agent]'s herd, or null.
func _other_adult(agent: FaunaAgent) -> FaunaAgent:
	if agent.herd != null:
		for member in agent.herd.members:
			if is_instance_valid(member) and member != agent and not member.young:
				return member
	return null


func _player() -> Animal:
	if player == null or not is_instance_valid(player):
		player = get_tree().get_first_node_in_group(Animal.PLAYER_GROUP) as Animal
	return player


func _camera() -> Camera3D:
	if camera != null and is_instance_valid(camera):
		return camera
	return get_viewport().get_camera_3d()
