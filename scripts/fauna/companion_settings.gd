class_name CompanionSettings
extends Resource
## How a companion keeps up with the fox ([FaunaCompanionState], [CompanionKeeper]) and what it
## does of its own accord ([CompanionLife]). Phase 23.
## Values live in [code]data/fauna/companion.tres[/code].

@export_group("Following")
## It sets off again once this much farther than its follow distance (m).
@export_range(0.1, 10.0, 0.1, "suffix:m") var slack: float = 1.2
## Extra speed per metre it is behind (1/s).
@export_range(0.0, 5.0, 0.05) var catch_up_gain: float = 0.8
## Its top speed, whatever its species (the fox runs at up to 7.9 m/s).
@export_range(1.0, 20.0, 0.1, "suffix:m/s") var top_speed: float = 10.0
## It steps out of the fox's way when closer than this (m).
@export_range(0.0, 5.0, 0.1, "suffix:m") var personal_space: float = 1.1

@export_group("Left behind")
## Farther than this it is left behind…
@export_range(5.0, 200.0, 1.0, "suffix:m") var lost_distance: float = 35.0
## …and so it is when farther than this (m)…
@export_range(3.0, 100.0, 0.5, "suffix:m") var stuck_distance: float = 9.0
## …for this long (a rock or a cliff in the way).
@export_range(1.0, 60.0, 0.5, "suffix:s") var stuck_seconds: float = 8.0
## It then turns up this far from the fox, out of sight.
@export_range(3.0, 50.0, 0.5, "suffix:m") var arrive_distance: float = 10.0
## …on ground at most this much higher or lower than the fox.
@export_range(0.5, 50.0, 0.5, "suffix:m") var arrive_height: float = 4.0
## Beyond this distance it stands frozen: the ground there may not be solid any more.
@export_range(10.0, 200.0, 1.0, "suffix:m") var freeze_distance: float = 55.0

@export_group("Life together")
## It plays once the fox has stood still this long…
@export_range(1.0, 600.0, 1.0, "suffix:s") var play_after: float = 20.0
## …and not again for this long.
@export_range(0.0, 3600.0, 1.0, "suffix:s") var play_every: float = 60.0
## It looks towards finds this close (m)…
@export_range(0.0, 200.0, 1.0, "suffix:m") var find_range: float = 20.0
## …and this close just after the fox sniffed.
@export_range(0.0, 200.0, 1.0, "suffix:m") var keen_find_range: float = 60.0
## It looks towards landmarks hinted at this close (m).
@export_range(0.0, 5000.0, 10.0, "suffix:m") var landmark_range: float = 1500.0
## How long it looks farther after a sniff.
@export_range(0.0, 60.0, 0.5, "suffix:s") var keen_seconds: float = 8.0


## Returns human-readable problems with the data; empty when valid.
func get_validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if arrive_distance >= lost_distance or stuck_distance >= lost_distance:
		errors.append("arrive_distance and stuck_distance must be < lost_distance")
	if lost_distance >= freeze_distance:
		errors.append("lost_distance must be < freeze_distance")
	if keen_find_range < find_range:
		errors.append("keen_find_range must not be smaller than find_range")
	return errors
