class_name TravelSettings
extends Resource
## Tunables of the travel log ([TravelLog], [TravelTracker], Phase 21). Values live in
## [code]data/journal/travel.tres[/code].

## Seconds between two samples of the player's position.
@export_range(0.05, 2.0, 0.05, "suffix:s") var interval: float = 0.25
## A sample farther than this from the last one is a jump (loading, respawn), not travel (m).
@export_range(1.0, 500.0, 1.0, "suffix:m") var max_step: float = 30.0
## Moves shorter than this wait for more (idle sway does not add up) (m).
@export_range(0.0, 2.0, 0.01, "suffix:m") var min_step: float = 0.1
## Distances travelled that get a card, in increasing order (km).
@export var travelled_km: PackedFloat32Array = PackedFloat32Array([1, 2, 5, 10, 20, 50])
## After the last of [member travelled_km], one more card every this many km.
@export_range(1.0, 500.0, 1.0, "suffix:km") var travelled_repeat_km: float = 50.0
## Distances from home (farthest reached) that get a card, in increasing order (km).
@export var farthest_km: PackedFloat32Array = PackedFloat32Array([1, 2, 4, 8, 16])
## After the last of [member farthest_km], one more card every this many km.
@export_range(1.0, 500.0, 1.0, "suffix:km") var farthest_repeat_km: float = 8.0


## Problems with the values (empty when valid).
func validate() -> PackedStringArray:
	var problems := PackedStringArray()
	if min_step >= max_step:
		problems.append("min_step must be below max_step")
	for marks: PackedFloat32Array in [travelled_km, farthest_km]:
		if marks.is_empty():
			problems.append("milestone lists must not be empty")
			continue
		for i in marks.size():
			if marks[i] <= 0.0 or (i > 0 and marks[i] <= marks[i - 1]):
				problems.append("milestones must be positive and increasing")
				break
	return problems
