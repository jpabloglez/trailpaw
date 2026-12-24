class_name CompanionLife
extends Node
## What the companion ([CompanionKeeper]) does of its own accord while it travels with the fox
## (Phase 23):
## [br]- it [b]plays[/b] around a fox that has stood still for a while, until the fox moves;
## [br]- it [b]looks[/b] towards a find nearby or, when the fox stands, a landmark hinted at and
##   not found yet: with its head, and standing with its body too;
## [br]- it [b]answers[/b] when the fox sniffs: it sniffs too, calls (if its species has a voice)
##   and for a while looks towards things farther away.
## [br][br]
## Budget: 4 checks a second, each a pass over the finds built (a few) and the open hints, plus
## one [HeadLook] on the companion.

## Checks per second.
const CHECK_HZ: float = 4.0
## Name of the head-look node given to a companion.
const LOOK_NAME: String = "HeadLook"
## The state of a fox standing and doing nothing.
const PLAYER_IDLE: StringName = &"Idle"
## Below this speed the fox stands (m/s).
const STILL_SPEED: float = 0.2
## Its eyes are about this high (m), for things whose height is not known.
const EYE_HEIGHT: float = 0.8

## When it plays and how far it notices things.
@export var settings: CompanionSettings
## How far and how fast its head turns.
@export var look: HeadLookSettings
## Who travels with the fox.
@export var keeper: CompanionKeeper
## The finds lying around (optional).
@export var finds: FindDirector
## The journal with the landmarks hinted at (optional).
@export var encounters: EncounterTracker
## The fox's nose (optional: without it there is nothing to answer).
@export var sniffer: Sniffer
## The fox.
@export var player: Animal

var _since: float = 0.0
var _still: float = 0.0  # seconds the fox has stood still
var _rested: float = INF  # seconds since it last played
var _keen: float = 0.0  # seconds left of looking farther, after a sniff
var _agent: FaunaAgent


func _ready() -> void:
	if sniffer != null:
		sniffer.sniffed.connect(func(_count: int) -> void: answer())


func _physics_process(delta: float) -> void:
	_since += delta
	if _since >= 1.0 / CHECK_HZ:
		check(_since)
		_since = 0.0


## Looks around and decides whether to play; [param elapsed] seconds since the last check.
func check(elapsed: float) -> void:
	var agent := keeper.companion()
	if agent != _agent:
		_change_to(agent)
	if agent == null or player == null:
		return
	_still = _still + elapsed if _fox_stands() else 0.0
	_keen = maxf(0.0, _keen - elapsed)
	_rested += elapsed
	var state := agent.state_machine.current_state_name()
	if state == FaunaDecision.PLAY:
		_rested = 0.0
		if _still <= 0.0:
			agent.state_machine.transition_to(FaunaDecision.COMPANION)
	elif state == FaunaDecision.COMPANION and _wants_to_play(agent):
		_rested = 0.0
		agent.state_machine.transition_to(FaunaDecision.PLAY)
	_look_at(agent, point_of_interest())


## The fox sniffed: the companion sniffs too if it stands by it, calls, and looks farther for a
## while. Returns whether there is one to answer.
func answer() -> bool:
	var agent := keeper.companion()
	if agent == null or not _is_near(agent):
		return false
	_keen = settings.keen_seconds
	agent.call_out()
	if (
		agent.state_machine.current_state_name() == FaunaDecision.COMPANION
		and agent.movement.horizontal_speed() < STILL_SPEED
		and not _companion_state(agent).is_lying()
		and agent.animation.tree() != null
	):
		agent.animation.play_action(&"sniff")
	_look_at(agent, point_of_interest())
	return true


## What the companion looks towards now (absolute): the nearest find, else, with the fox
## standing or just after a sniff, the nearest landmark hinted at; [constant Vector3.INF] for
## nothing.
func point_of_interest() -> Vector3:
	var agent := keeper.companion()
	if agent == null:
		return Vector3.INF
	var at := GameState.absolute_position(agent.global_position)
	var keen := _keen > 0.0
	var found := _nearest_find(at, settings.keen_find_range if keen else settings.find_range)
	if found != Vector3.INF or not (keen or _still > 0.0) or encounters == null:
		return found
	var journal := encounters.journal
	var spot := journal.hints.nearest(journal, Vector2(at.x, at.z), settings.landmark_range)
	return Vector3(spot.x, at.y + EYE_HEIGHT, spot.y) if spot != Vector2.INF else Vector3.INF


func _nearest_find(at: Vector3, within: float) -> Vector3:
	var best := Vector3.INF
	if finds == null:
		return best
	var best_distance := within
	for key in finds.built_keys():
		var spot := finds.find_of(key).at
		var distance := Vector2(spot.x - at.x, spot.z - at.z).length()
		if distance <= best_distance:
			best_distance = distance
			best = spot
	return best


func _wants_to_play(agent: FaunaAgent) -> bool:
	return _still >= settings.play_after and _rested >= settings.play_every and _is_near(agent)


func _is_near(agent: FaunaAgent) -> bool:
	return agent.horizontal_distance_to(player.global_position) <= settings.stuck_distance


# Standing on the ground, doing nothing (not resting, eating or swimming).
func _fox_stands() -> bool:
	return (
		player.state_machine.current_state_name() == PLAYER_IDLE
		and player.movement.is_grounded()
		and player.movement.horizontal_speed() < STILL_SPEED
	)


func _look_at(agent: FaunaAgent, point: Vector3) -> void:
	_companion_state(agent).point = point
	(agent.get_node(LOOK_NAME) as HeadLook).gaze = point


func _companion_state(agent: FaunaAgent) -> FaunaCompanionState:
	return agent.state_machine.get_state(FaunaDecision.COMPANION) as FaunaCompanionState


# Another companion (or none): the last one looks ahead again, the new one gets a head-look.
func _change_to(agent: FaunaAgent) -> void:
	if is_instance_valid(_agent):
		_look_at(_agent, Vector3.INF)
	_agent = agent
	_still = 0.0
	_keen = 0.0
	_rested = INF
	if agent == null or agent.has_node(LOOK_NAME):
		return
	var head := HeadLook.new()
	head.name = LOOK_NAME
	head.settings = look
	head.body = agent
	head.movement = agent.movement
	head.model_root = agent.model_root
	head.only_gaze = true
	agent.add_child(head)
