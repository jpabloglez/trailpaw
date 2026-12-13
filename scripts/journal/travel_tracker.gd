class_name TravelTracker
extends Node
## Keeps the travel log (Phase 21): every [member TravelSettings.interval] seconds it gives the
## [member animal]'s absolute position and how it is moving (swimming, running or walking) to
## [member trip], and relays milestones to [code]EventBus.travel_milestone[/code].
## [br][br]
## Budget: one position read and a few float operations per interval; nothing per frame.

## Tunables.
@export var settings: TravelSettings
## The player animal.
@export var animal: Animal

## The trip so far.
var trip: TravelLog

var _since: float = 0.0


func _init() -> void:
	trip = TravelLog.new(TravelSettings.new())


func _ready() -> void:
	trip.settings = settings
	var start := WorldController.NEW_GAME_POSITION
	trip.home = Vector2(start.x, start.z)
	trip.milestone_reached.connect(_on_milestone)


func _process(delta: float) -> void:
	_since += delta
	if _since >= settings.interval:
		_since = 0.0
		sample()


## Records the animal's position now.
func sample() -> void:
	if animal == null:
		return
	trip.step(GameState.absolute_position(animal.global_position), mode())


## How the animal is moving now.
func mode() -> TravelLog.Mode:
	if animal.state_machine != null and animal.state_machine.current_state_name() == &"Swim":
		return TravelLog.Mode.SWIM
	if animal.movement.wants_sprint() and animal.movement.sprint_allowed:
		return TravelLog.Mode.RUN
	return TravelLog.Mode.WALK


func _on_milestone(kind: StringName, km: float) -> void:
	EventBus.travel_milestone.emit(kind, km)
