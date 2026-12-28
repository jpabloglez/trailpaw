class_name GrassBendSettings
extends Resource
## How grass gives way to the fox and the animals around it ([GrassBender]). Values live in
## [code]data/world/grass_bend.tres[/code].

## Plants within this distance of an animal lean away from it (m).
@export_range(0.0, 5.0, 0.05, "suffix:m") var radius: float = 0.0
## Animals farther than this from the fox bend nothing (m).
@export_range(0.0, 100.0, 0.5, "suffix:m") var animal_range: float = 0.0
## How long grass takes to give way to an animal newly chosen, or to rise when it no longer is (s).
@export_range(0.0, 5.0, 0.05, "suffix:s") var fade_seconds: float = 0.0


## Returns human-readable problems with the data; empty when valid.
func get_validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if radius <= 0.0:
		errors.append("radius must be > 0")
	if animal_range <= 0.0:
		errors.append("animal_range must be > 0")
	if fade_seconds <= 0.0:
		errors.append("fade_seconds must be > 0")
	return errors
