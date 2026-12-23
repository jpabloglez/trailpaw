class_name FaunaTagAlongState
extends FaunaState
## A young one keeping to its mother (Phase 22): it walks, or trots when she is far, to a spot
## at her side and waits there while she is close. A bout lasts a few seconds, then the
## [FaunaBrain] decides again (grazing or resting when she does).

## A bout lasts this long (s), uniform in [min, max].
@export var bout_range: Vector2 = Vector2(3.0, 6.0)
## Its spot is this far from its mother (m)…
@export_range(0.3, 5.0, 0.1, "suffix:m") var keep_distance: float = 1.4
## …and it stops within this distance of the spot (m).
@export_range(0.1, 3.0, 0.1, "suffix:m") var arrive_distance: float = 0.6
## Beyond this distance from its mother it trots (m).
@export_range(1.0, 30.0, 0.5, "suffix:m") var trot_distance: float = 4.0

var _left: float = 0.0
var _side: Vector3 = Vector3.RIGHT


func enter(_previous: StringName) -> void:
	_left = agent().rng.randf_range(bout_range.x, bout_range.y)
	var angle := agent().rng.randf() * TAU
	_side = Vector3(cos(angle), 0.0, sin(angle))


func is_done() -> bool:
	return _left <= 0.0 or agent().mother_here() == null  # she is gone: it lives on alone


## Where it is heading: a spot at its mother's side (its own position without a mother).
func spot() -> Vector3:
	var mother := agent().mother_here()
	if mother == null:
		return agent().global_position
	return mother.global_position + _side * keep_distance


func physics_update(delta: float) -> void:
	_left -= delta
	var mother := agent().mother_here()
	if mother == null or agent().horizontal_distance_to(spot()) <= arrive_distance:
		stand()
	else:
		var far := agent().horizontal_distance_to(mother.global_position) > trot_distance
		steer_towards(spot(), 1.0 if far else 0.4)
	ground_tick(delta)
