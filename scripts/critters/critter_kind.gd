class_name CritterKind
extends Resource
## One kind of small animal of the critter layer ([CritterSystem]): where it lives, how many,
## how it moves and how it flees. Values live in [code]data/critters/<id>.tres[/code].

## Unique id.
@export var id: StringName = &""
## Mesh built in code ([method ProceduralMeshes.critter]).
@export var shape: StringName = &""
## A model with one skin and moving limbs instead ([CritterModel], [code]assets/critters[/code]).
@export var model: PackedScene
## The model's neck, that its head turns about to nibble (Y, Z in metres; like [code]neck[/code]
## in [code]tools/make_critters.py[/code]).
@export var model_neck: Vector2 = Vector2.ZERO
## Whether the model is a bird, moved by [code]shaders/winged.gdshader[/code].
@export var winged: bool = false
## How the model moves: values for the uniforms of [code]shaders/critter.gdshader[/code] (or
## [code]winged.gdshader[/code]).
@export var model_motion: Dictionary[StringName, Variant] = {}
## How it moves: [code]&"hopper"[/code] (on dry ground, in hops), [code]&"swimmer"[/code] (on
## the water surface, gliding; never leaves the water), [code]&"amphibian"[/code] (on the
## banks; dives into the water when scared and comes back up on a nearby bank) or
## [code]&"wader"[/code] (a heron: steps slowly through shallow water; scared, it flies off,
## [member flee_hop] being the flight, to shallow water farther away), [code]&"curler"[/code]
## (a hedgehog: hops like a hopper, but scared it curls into a ball where it is) or
## [code]&"leaper"[/code] (a fish: hidden in water at least [member min_depth] deep, it leaps
## out every [member idle_seconds], [member graze_hop] being the leap) or
## [code]&"whistler"[/code] (a marmot: grazes around its burrow, sitting up now and then;
## scared, it whistles and runs into the burrow, [member flee_hop] being its dash, hides there
## for [member dive_seconds] and peeks out once the fox has gone; never above the snow line;
## a lizard is a quiet whistler that does not sit up, see [member alarm_call] and
## [member sits_up]) or [code]&"otter"[/code] (Phase 19: glides on the water, dives and comes
## up elsewhere, floats on its back, climbs out on a bank to roll about; curious, it watches the
## fox from [member keep_distance] instead of fleeing; startled, it dives) or
## [code]&"beaver"[/code] (Phase 19: lives at its group's lodge, swims to the shore within
## [member home_radius], gnaws, carries a stick back and goes into the lodge; startled, it
## slaps its tail on the water and dives) or [code]&"fisher"[/code] (Phase 22, a kingfisher:
## watches from a perch in the shallows ([member wade_depth] deep), plunges into water at least
## [member min_depth] deep within [member graze_hop] x metres, stays under for
## [member dive_seconds] and flies back; scared, it flies to its other perch, about
## [member flee_hop] x metres away).
@export var behaviour: StringName = &"hopper"
## Amphibians live on ground up to this high above the water (m).
@export_range(0.0, 5.0, 0.05, "suffix:m") var bank_height: float = 0.8
## Amphibians stay under water this long after diving, whistlers in their burrow (min, max, s).
@export var dive_seconds: Vector2 = Vector2(4.0, 8.0)
## Hours of the day it is out (from, to; game hours, wrapping past midnight, e.g. 20 → 5).
## Zero: always. Out of its hours it is not simulated, not drawn and cannot be met.
@export var hours: Vector2 = Vector2.ZERO
## Waders stand in water this deep (min, max, m).
@export var wade_depth: Vector2 = Vector2(0.05, 0.4)
## Swimmers only use water at least this deep (m).
@export_range(0.0, 5.0, 0.05, "suffix:m") var min_depth: float = 0.4
## Biome id → how many in a chunk that hosts them (min, max).
@export var biome_counts: Dictionary[StringName, Vector2i] = {}
## Chance that a full-detail chunk hosts some.
@export_range(0.0, 1.0, 0.01) var chance: float = 0.0
## Random size range (× the mesh).
@export var scale_range: Vector2 = Vector2(0.9, 1.1)
## Spread of a chunk's group around a random point in the chunk (m).
@export_range(0.0, 64.0, 0.5, "suffix:m") var group_spread: float = 6.0

## Whistlers: whether they call when scared (marmots whistle, lizards just dart away).
@export var alarm_call: bool = true
## Whistlers: whether they sit up on their haunches now and then to keep watch.
@export var sits_up: bool = true

## Otters and beavers swim with their feet this far under the water (m), so only the head and
## back show; floating on its back, an otter lies [member floats_up] above it.
@export_range(0.0, 1.0, 0.01, "suffix:m") var swims_low: float = 0.08
@export_range(0.0, 1.0, 0.01, "suffix:m") var floats_up: float = 0.17

@export_group("Otters")
## The fox within this distance (and not rushing at it) is watched with curiosity (m).
@export_range(0.0, 50.0, 0.5, "suffix:m") var curious_radius: float = 0.0
## A watching otter swims back to keep the fox at least this far (m).
@export_range(0.0, 20.0, 0.5, "suffix:m") var keep_distance: float = 0.0
## A family of this many (min, max) lives at each otter den of the islands (Phase 19).
@export var den_family: Vector2i = Vector2i.ZERO
## Its group builds a lodge on the waterline at the group's centre (beavers, Phase 19).
@export var builds_lodge: bool = false
## Calm, it glides to the side of its partner (the nearest of its kind in its chunk): swans
## live in pairs (Phase 19).
@export var keeps_pair: bool = false

@export_group("Moving")
## They graze within this distance of their home (m).
@export_range(0.5, 50.0, 0.5, "suffix:m") var home_radius: float = 4.0
## Seconds between hops while calm (min, max).
@export var idle_seconds: Vector2 = Vector2(1.0, 4.0)
## A calm hop: length and height (m), and duration (s).
@export var graze_hop: Vector3 = Vector3(0.4, 0.08, 0.25)
## A fleeing hop: length and height (m), and duration (s).
@export var flee_hop: Vector3 = Vector3(1.4, 0.25, 0.28)
## Fleeing hops zig-zag by up to this angle (degrees).
@export_range(0.0, 90.0, 1.0, "suffix:°") var zigzag: float = 35.0
## Highest slope they hop onto (degrees, from the height function).
@export_range(0.0, 89.0, 1.0, "suffix:°") var max_slope: float = 35.0

@export_group("Fleeing")
## The fox closer than this, and closing faster than [member flee_trigger_speed], scares them.
@export_range(0.0, 50.0, 0.5, "suffix:m") var flee_radius: float = 7.0
## Closing speed that scares them (m/s; the fox walks at ≈ 1.1, trots at 4).
@export_range(0.0, 20.0, 0.1, "suffix:m/s") var flee_trigger_speed: float = 2.0
## Closer than this they flee whatever the speed (m).
@export_range(0.0, 10.0, 0.1, "suffix:m") var startle_radius: float = 1.5
## They keep fleeing at least this long, then calm down where they are (s).
@export_range(0.5, 30.0, 0.5, "suffix:s") var calm_seconds: float = 6.0


## Whether it is out at [param hour] (0…24).
func is_out(hour: float) -> bool:
	if hours == Vector2.ZERO:
		return true
	if hours.x <= hours.y:
		return hour >= hours.x and hour < hours.y
	return hour >= hours.x or hour < hours.y
