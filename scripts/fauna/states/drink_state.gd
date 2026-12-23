class_name FaunaDrinkState
extends FaunaState
## Going to drink on its herd's trip to the water (Phase 22): it walks to its own spot by the
## shore ([method FaunaHerd.drink_spot]), turns to the water and drinks for a while
## ([member FaunaSettings.drink_seconds], set by the director), then tells its herd. If the
## way is blocked it drinks where it stands; if the trip ends first it stops.

## Its spot counts as reached within this distance (m).
@export_range(0.2, 5.0, 0.1, "suffix:m") var arrive_distance: float = 1.0
## Seconds of drinking, uniform in [x, y].
@export var drink_seconds: Vector2 = Vector2(8.0, 14.0)

var _left: float = 0.0
var _drinking: bool = false
var _finished: bool = false


func enter(_previous: StringName) -> void:
	_left = agent().rng.randf_range(drink_seconds.x, drink_seconds.y)
	_drinking = false
	_finished = false


func is_done() -> bool:
	var herd := agent().herd
	return _finished or herd == null or not herd.wants_drink(agent())


## Whether it has reached the water and is drinking.
func is_drinking() -> bool:
	return _drinking


func physics_update(delta: float) -> void:
	var herd := agent().herd
	if herd == null or not herd.wants_drink(agent()):
		stand()
		ground_tick(delta)
		return
	if not _drinking:
		var spot := herd.drink_spot(agent())
		if agent().horizontal_distance_to(spot) <= arrive_distance:
			_drinking = true
		else:
			steer_towards(spot, 0.4)
			if movement.move_input == Vector2.ZERO:
				_drinking = true  # nowhere closer to go: drink here
		if _drinking:
			_face(herd.water_direction())
	if _drinking:
		stand()
		_left -= delta
		var animation := agent().animation
		if (
			animation != null
			and animation.tree() != null
			and animation.current_state() == &"locomotion"
			and movement.horizontal_speed() < 0.2
		):
			animation.play_action(&"drink")
		if _left <= 0.0:
			_finished = true
			herd.drank(agent())
	ground_tick(delta)


# Turns the body to look along [param direction] (horizontal; the model faces −Z).
func _face(direction: Vector3) -> void:
	if direction.length_squared() > 1e-4:
		agent().rotation.y = atan2(-direction.x, -direction.z)
