class_name FaunaCompanionState
extends FaunaState
## Travelling with the fox (Phase 23): it goes at its side ([member FaunaProfile.follow_distance]
## away: right behind, it would be under the camera), matching the fox's pace up to
## [member CompanionSettings.top_speed], steps out of its way,
## waits on the shore while the fox swims and lies down while it rests. It lasts until goodbye
## ([CompanionKeeper], which also brings it back when it is left behind).

## State names of the player's animal.
const PLAYER_REST: StringName = &"Rest"
const PLAYER_SWIM: StringName = &"Swim"
## Pace when stepping aside.
const ASIDE_PACE: float = 0.4
## It aims this far ahead of its place, in seconds of the fox's pace (s).
const LEAD_SECONDS: float = 0.6
## While the fox moves it aims at least this far forwards, so that if it has got ahead it slows
## down instead of turning back (m).
const LEAST_LEAD: float = 1.0
## Its place counts as reached within this distance (m).
const ARRIVED: float = 0.5
## It changes sides once this far over to the other one (m).
const SIDE_SWITCH: float = 1.0
## By a fox that stopped it stays where it is, unless farther back than this (m).
const TOO_FAR_BACK: float = 1.0
## Standing, it turns until what it looks at is this close to straight ahead (degrees; its head
## does the rest)…
const POINT_ANGLE: float = 35.0
## …this fast (degrees per second).
const POINT_TURN: float = 90.0

## How it keeps up.
@export var settings: CompanionSettings

## What it looks towards (absolute; set by [CompanionLife]); [constant Vector3.INF] for nothing.
var point: Vector3 = Vector3.INF

var _moving: bool = false
var _waiting: bool = false
var _lying: bool = false
var _side: float = 0.0  # 1 at the fox's right, -1 at its left


func enter(_previous: StringName) -> void:
	_moving = false
	_waiting = false
	_lying = false
	_side = 0.0


func exit(_next: StringName) -> void:
	_set_speed(0.0)
	_get_up()


## Whether it waits on the shore for the fox to come out of the water.
func is_waiting() -> bool:
	return _waiting


## Whether it has lain down by the resting fox.
func is_lying() -> bool:
	return _lying


func physics_update(delta: float) -> void:
	var seen := agent().brain.perception
	var keep := agent().brain.profile.follow_distance
	var close := seen.player_distance <= keep + settings.slack
	_waiting = seen.player_state == PLAYER_SWIM and not _can_go_on(seen.to_player)
	if seen.player_state == PLAYER_REST and (close or _lying):
		_lie_down()
	else:
		_get_up()
		if _waiting or not is_finite(seen.player_distance):
			stand()
		elif seen.player_distance < settings.personal_space and seen.player_speed > 0.5:
			_set_speed(0.0)
			steer_along(-seen.to_player, ASIDE_PACE)
		else:
			_follow(seen, keep)
	ground_tick(delta)


## Its place at the side of a fox at [param fox] facing [param forward]: the side
## [param from] is on, [param keep] metres away.
func place_beside(from: Vector3, fox: Vector3, forward: Vector3, keep: float) -> Vector3:
	var right := Vector3(-forward.z, 0.0, forward.x)
	var over := right.dot(from - fox)
	if _side == 0.0 or over * _side < -SIDE_SWITCH:
		_side = 1.0 if over >= 0.0 else -1.0
	return fox + right * _side * keep


## Speed wanted [param behind] metres behind its place (negative: ahead of it) with the fox
## moving at [param player_speed] (m/s).
func wanted_speed(behind: float, player_speed: float) -> float:
	var speed := player_speed + behind * settings.catch_up_gain
	return clampf(speed, movement.species.walk_speed, settings.top_speed)


## Where to head from [param here] for [param place], [param lead] metres ahead of it along
## the fox's [param forward] (a direction, not normalized); never backwards.
func way_to(here: Vector3, place: Vector3, forward: Vector3, lead: float) -> Vector3:
	var way := place + forward * lead - here
	way.y = 0.0
	return way + forward * maxf(0.0, LEAST_LEAD - way.dot(forward))


func _follow(seen: FaunaPerception, keep: float) -> void:
	var here := agent().global_position
	var place := place_beside(here, seen.player_position, seen.player_forward, keep)
	var to_place := Vector3(place.x - here.x, 0.0, place.z - here.z)
	var travelling := seen.player_speed > movement.species.walk_speed * 0.5
	if travelling or seen.player_distance > keep + settings.slack:
		_moving = true  # (a fox turning on the spot does not make it run round)
	elif to_place.length() <= ARRIVED or _is_fine_here(here - seen.player_position, seen):
		_moving = false
	if not _moving:
		_set_speed(0.0)
		stand()
		_face_point()
		return
	var behind := to_place.length()
	if travelling and to_place.dot(seen.player_forward) < 0.0:
		behind = -behind
	var pace := _set_speed(wanted_speed(behind, seen.player_speed))
	if not travelling:
		steer_towards(place, pace)
		return
	var way := way_to(here, place, seen.player_forward, seen.player_speed * LEAD_SECONDS)
	steer_along(way.normalized(), pace)


# Standing, turns towards what it looks at.
func _face_point() -> void:
	if point == Vector3.INF or movement.horizontal_speed() > 0.1:
		return
	var body := agent()
	var to := GameState.local_position(point) - body.global_position
	if Vector2(to.x, to.z).length() < 0.5:
		return
	var wanted := atan2(-to.x, -to.z)
	var off := angle_difference(body.rotation.y, wanted)
	var excess := absf(off) - deg_to_rad(POINT_ANGLE)
	if excess > 0.0:
		var step := deg_to_rad(POINT_TURN) * get_physics_process_delta_time()
		body.rotation.y += signf(off) * minf(excess, step)


# Whether it can stay [param offset] from a fox that stopped: not behind it, under the camera.
func _is_fine_here(offset: Vector3, seen: FaunaPerception) -> bool:
	return offset.dot(seen.player_forward) >= -TOO_FAR_BACK


# Sets the gait for [param speed] (m/s) and returns the pace (0…1) to steer with. Species
# slower than the fox run faster than usual.
func _set_speed(speed: float) -> float:
	var species := movement.species
	movement.sprint = speed > species.trot_speed
	if not movement.sprint:
		movement.speed_multiplier = 1.0
		return speed / species.trot_speed
	movement.speed_multiplier = maxf(1.0, speed / species.run_speed)
	return minf(1.0, speed / species.run_speed)


# Whether the way towards [param direction] is open (asked only while the fox swims).
func _can_go_on(direction: Vector3) -> bool:
	return direction != Vector3.ZERO and agent().is_clear(direction)


func _lie_down() -> void:
	_set_speed(0.0)
	stand()
	if _lying or movement.horizontal_speed() > 0.1:
		return  # comes to a halt first
	_lying = true
	agent().lie(true)
	if agent().animation != null and agent().animation.tree() != null:
		agent().animation.rest()


func _get_up() -> void:
	if not _lying:
		return
	_lying = false
	agent().lie(false)
	if agent().animation != null and agent().animation.tree() != null:
		agent().animation.stand_up()
