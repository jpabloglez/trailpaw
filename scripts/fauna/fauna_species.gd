class_name FaunaSpecies
extends Resource
## A wild species: its animal (model, gaits, animations), temperament and how it lives. Lives
## under [code]data/fauna/[/code]; biomes list which species appear where (Phase 8).

## How an animal relates to the player.
enum Temperament { SHY, CURIOUS, FRIENDLY, CALM }

## Stable identifier (events, saves).
@export var id: StringName = &""
## Name shown to the player.
@export var display_name: String = ""
## Model, gaits and animations.
@export var animal: AnimalSpecies
## How it relates to the player.
@export var temperament: Temperament = Temperament.CALM
## Reactions and time use (usually the temperament's profile in
## [code]data/fauna/temperaments/[/code]).
@export var profile: FaunaProfile
## Animals per group (uniform in [x, y]).
@export var herd_size: Vector2i = Vector2i(1, 1)
## How far from home it wanders (m).
@export_range(1.0, 200.0, 0.5, "suffix:m") var wander_radius: float = 12.0
## Hours of the day its herds appear (from, to; game hours, wrapping past midnight, e.g.
## 18 → 7; Phase 18: the fennec). Zero: always. Herds already out stay until they leave.
@export var hours: Vector2 = Vector2.ZERO
## Seconds a friendly animal follows after playing.
@export_range(0.0, 600.0, 1.0, "suffix:s") var follow_seconds: float = 75.0
## Hours its herds go to drink when water is near (from, to; Phase 22: dusk). Zero: never.
@export var drink_hours: Vector2 = Vector2.ZERO
## Hours it sleeps (from, to; Phase 22: the night, or the day for the fennec). Zero: never.
@export var sleep_hours: Vector2 = Vector2.ZERO
## How far an adult's model sinks when it lies down to sleep (m): there are no lying clips, so
## its legs go into the ground, as if folded under it.
@export_range(0.0, 3.0, 0.01, "suffix:m") var sleep_sink: float = 0.0

@export_group("Young")
## Chance a herd brings young along (Phase 22); 0 for none.
@export_range(0.0, 1.0, 0.01) var young_chance: float = 0.0
## Young in such a herd (uniform in [x, y]), each with a mother among the adults.
@export var young_count: Vector2i = Vector2i(1, 2)
## Size of the young next to an adult.
@export_range(0.2, 1.0, 0.01) var young_scale: float = 0.55

@export_group("Voice")
## Call (a recorded clip), or none.
@export var voice: AudioStream
## A synthesised call when there is no recording ([code]&"yip"[/code], see [SynthSounds]).
@export var voice_synth: StringName = &""
## Seconds between idle calls, uniform in [x, y] (0 = only calls when greeted).
@export var call_interval: Vector2 = Vector2.ZERO


## The call to play, or null for a quiet species.
func call_stream() -> AudioStream:
	if voice != null:
		return voice
	if voice_synth == &"yip":
		return SynthSounds.yip()
	return null


## Whether it can be greeted (all can, unless the temperament keeps it away: shy animals only
## while they are not fleeing, which the social interaction checks).
func can_be_greeted() -> bool:
	return true


## Whether it plays after a greeting.
func can_play() -> bool:
	return temperament == Temperament.FRIENDLY or temperament == Temperament.CURIOUS


## Whether it follows the player after playing.
func follows_after_play() -> bool:
	return temperament == Temperament.FRIENDLY


## Returns human-readable problems with the data; empty when valid.
func get_validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if id == &"":
		errors.append("id must not be empty")
	if display_name.strip_edges().is_empty():
		errors.append("display_name must not be empty")
	if animal == null:
		errors.append("animal must be set")
	elif not animal.is_valid():
		errors.append("animal: %s" % ", ".join(animal.get_validation_errors()))
	if profile == null:
		errors.append("profile must be set")
	elif not profile.is_valid():
		errors.append("profile: %s" % ", ".join(profile.get_validation_errors()))
	if herd_size.x < 1 or herd_size.x > herd_size.y:
		errors.append("herd_size must satisfy 1 <= min <= max")
	if young_chance > 0.0 and (young_count.x < 1 or young_count.x > young_count.y):
		errors.append("young_count must satisfy 1 <= min <= max")
	return errors


## Returns [code]true[/code] when [method get_validation_errors] finds no problems.
func is_valid() -> bool:
	return get_validation_errors().is_empty()


## Most animals in one of its herds, young included.
func largest_herd() -> int:
	return herd_size.y + (young_count.y if young_chance > 0.0 else 0)


## Whether its herds appear at [param hour] (0…24).
func is_out(hour: float) -> bool:
	return hours == Vector2.ZERO or _within(hours, hour)


## Whether its herds go to drink at [param hour] (0…24).
func drinks_at(hour: float) -> bool:
	return drink_hours != Vector2.ZERO and _within(drink_hours, hour)


## Whether it sleeps at [param hour] (0…24).
func sleeps_at(hour: float) -> bool:
	return sleep_hours != Vector2.ZERO and _within(sleep_hours, hour)


static func _within(window: Vector2, hour: float) -> bool:
	if window.x <= window.y:
		return hour >= window.x and hour < window.y
	return hour >= window.x or hour < window.y
