class_name FaunaSleepState
extends FaunaState
## Sleeping (Phase 22): it walks to its place in the herd's huddle ([method
## FaunaHerd.bed_spot]), or stays where it is without a herd, and lies down until it is no
## longer sleepy ([method FaunaAgent.sleepy]: morning, or something woke the herd). If it
## cannot reach its place it lies down where it is.

## Its place counts as reached within this distance (m).
@export_range(0.1, 5.0, 0.1, "suffix:m") var arrive_distance: float = 0.7
## Seconds of walking before it gives up and lies down.
@export_range(1.0, 120.0, 1.0, "suffix:s") var give_up: float = 25.0
## Room each animal gets in the huddle, in body lengths, and at least this much (m).
@export_range(0.5, 5.0, 0.1) var gap_lengths: float = 1.3
@export_range(0.5, 5.0, 0.1, "suffix:m") var min_gap: float = 1.6

var _walked: float = 0.0
var _lying: bool = false


func enter(_previous: StringName) -> void:
	_walked = 0.0
	_lying = false
	if agent().herd != null:
		agent().herd.go_to_bed(agent())


func exit(_next: StringName) -> void:
	if agent().herd != null:
		agent().herd.leave_bed(agent())
	if _lying:
		agent().lie(false)
	_lying = false


func is_done() -> bool:
	return not agent().sleepy()


## Whether it has lain down.
func is_lying() -> bool:
	return _lying


func physics_update(delta: float) -> void:
	if _lying:
		stand()
	else:
		_go_to_bed(delta)
	ground_tick(delta)


func _go_to_bed(delta: float) -> void:
	_walked += delta
	var herd := agent().herd
	if herd != null and _walked < give_up:
		var gap := maxf(min_gap, movement.species.body_length * gap_lengths)
		var spot := herd.bed_spot(agent(), gap)
		if agent().horizontal_distance_to(spot) > arrive_distance:
			steer_towards(spot, 0.35)
			if movement.move_input != Vector2.ZERO:
				return
	stand()
	if movement.horizontal_speed() > 0.1:
		return  # comes to a halt first
	_lying = true
	agent().lie(true)
	if agent().animation != null and agent().animation.tree() != null:
		agent().animation.rest()
