class_name VegetationPatch
extends Resource
## Plants that grow together in a shape: a drift of flowers, a ring, a ribbon of colours, a clump
## of grass ([member BiomeDefinition.patches]). They come on top of the scattered plants of
## [VegetationEntry], whose slope and height rules they follow.
##
## The world is divided in squares of [member cell_size]; each holds one patch or none, always the
## same for a world seed, so a patch crosses chunk borders without a seam. Pure and read-only once
## loaded: worker tasks share it.
## [br][br]
## Budget (worker thread): [method points] is O(plants of the patch); keep a patch under about
## [constant MAX_PLANTS].

## What a patch draws on the ground.
enum Shape {
	DRIFT,  ## A long oval, dense in the middle and loose at its edge.
	RING,  ## Two circles, one inside the other, with bare ground between.
	RIBBON,  ## A winding band with a stripe of each plant.
	SPIRAL,  ## Two arms turning out from the middle, one plant each.
	FIELD,  ## A wide round field in wavy bands, one plant each.
}

## Floats per plant in [method points]: x, z (m, absolute), index in [member types], keep roll,
## yaw (rad), scale roll.
const STRIDE: int = 6
## Most plants one patch may hold.
const MAX_PLANTS: int = 900
## A turn that never lines up plants (golden angle).
const GOLDEN_ANGLE: float = 2.39996323
## Width of a stripe of a ribbon, and of a band of a field (m).
const STRIPE_WIDTH: float = 0.75
const BAND_WIDTH: float = 3.6
## Turns of a spiral's arm.
const SPIRAL_TURNS: float = 1.35

## Tells apart the patches of a biome; also salts where they fall, so changing it moves them.
@export var id: StringName = &""
## Shapes it may take, equally likely.
@export var shapes: Array[Shape] = []
## Plants in it. They must be in the biome's vegetation and grow near the player only.
@export var types: Array[VegetationType] = []
## Take the plants in a random order (which colour leads), instead of as listed.
@export var shuffle_types: bool = false
## Side of the squares that hold one patch at most.
@export_range(4.0, 1000.0, 1.0, "suffix:m") var cell_size: float = 0.0
## Chance that a square has its patch.
@export_range(0.0, 1.0, 0.01) var chance: float = 0.0
## Radius of the patch (half its length for drifts and ribbons).
@export_range(0.5, 40.0, 0.1, "suffix:m") var radius_min: float = 0.0
## Radius of the patch.
@export_range(0.5, 40.0, 0.1, "suffix:m") var radius_max: float = 0.0
## Plants per square metre of the shape.
@export_range(0.1, 10.0, 0.05) var density: float = 0.0


## Farthest a plant can be from the patch's centre (m).
func reach() -> float:
	return radius_max * 1.15 + 1.5


## Centres (absolute, m) of the patches that may touch [param area], with their seeds:
## [code](x, z, seed)[/code] triples.
func centres_in(area: Rect2, world_seed: int) -> Array[Array]:
	var found: Array[Array] = []
	var wide := area.grow(reach())
	var salt := HeightSampler.layer_seed(world_seed, String(id).hash())
	var rng := RandomNumberGenerator.new()
	for cz in range(floori(wide.position.y / cell_size), floori(wide.end.y / cell_size) + 1):
		for cx in range(floori(wide.position.x / cell_size), floori(wide.end.x / cell_size) + 1):
			var patch_seed := HeightSampler.layer_seed(salt, cx * 73856093 ^ cz * 19349663)
			rng.seed = patch_seed
			if rng.randf() >= chance:
				continue
			var centre := Vector2(cx + rng.randf(), cz + rng.randf()) * cell_size
			if wide.has_point(centre):
				found.append([centre.x, centre.y, patch_seed])
	return found


## Every plant of the patch at [param centre], [constant STRIDE] floats each. The same
## [param patch_seed] always gives the same patch.
func points(centre: Vector2, patch_seed: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = HeightSampler.layer_seed(patch_seed, 1)
	var order: Array[int] = []
	for i in types.size():
		order.insert(rng.randi_range(0, i) if shuffle_types else i, i)
	var shape := shapes[rng.randi_range(0, shapes.size() - 1)]
	var radius := lerpf(radius_min, radius_max, rng.randf())
	var turn := Transform2D(rng.randf() * TAU, centre)
	var out := PackedFloat32Array()
	match shape:
		Shape.DRIFT:
			_drift(out, order, radius, turn, rng)
		Shape.RING:
			_ring(out, order, radius, turn, rng)
		Shape.RIBBON:
			_ribbon(out, order, radius, turn, rng)
		Shape.SPIRAL:
			_spiral(out, order, radius, turn, rng)
		Shape.FIELD:
			_field(out, order, radius, turn, rng)
	return out


## Returns human-readable problems with the data; empty when valid.
func get_validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if id == &"":
		errors.append("id must not be empty")
	if shapes.is_empty():
		errors.append("shapes must not be empty")
	if types.is_empty():
		errors.append("types must not be empty")
	for type in types:
		if type == null or not type.near_only:
			errors.append("types must be plants that grow near the player only (near_only)")
	if radius_min <= 0.0 or radius_min > radius_max:
		errors.append("radii must satisfy 0 < radius_min <= radius_max")
	if cell_size < reach():
		errors.append("cell_size must be at least the patch's reach (%.1f m)" % reach())
	if density <= 0.0:
		errors.append("density must be > 0")
	elif density * PI * radius_max * radius_max > MAX_PLANTS and shapes.has(Shape.FIELD):
		errors.append("a field would hold more than %d plants" % MAX_PLANTS)
	return errors


## Returns [code]true[/code] when [method get_validation_errors] finds no problems.
func is_valid() -> bool:
	return get_validation_errors().is_empty()


func _add(
	out: PackedFloat32Array, turn: Transform2D, at: Vector2, type: int, rng: RandomNumberGenerator
) -> void:
	var p := turn * at
	out.append_array([p.x, p.y, type, rng.randf(), rng.randf() * TAU, rng.randf()])


static func _jitter(rng: RandomNumberGenerator, amount: float) -> Vector2:
	return Vector2(rng.randf_range(-amount, amount), rng.randf_range(-amount, amount))


# One plant leads; the others come in at the edge.
func _drift(
	out: PackedFloat32Array,
	order: Array[int],
	radius: float,
	turn: Transform2D,
	rng: RandomNumberGenerator
) -> void:
	var thin := rng.randf_range(0.45, 0.85)
	var bow := rng.randf_range(-0.25, 0.25) / radius
	var count := ceili(density * PI * radius * radius * thin)
	for i in count:
		var share := pow((i + 0.5) / count, 0.6)  # above 0.5: denser in the middle
		var at := Vector2.from_angle(i * GOLDEN_ANGLE) * radius * share
		at = Vector2(at.x, at.y * thin + bow * at.x * at.x) + _jitter(rng, 0.18)
		var guest := order.size() > 1 and rng.randf() < 0.45 * share * share
		_add(out, turn, at, order[rng.randi_range(1, order.size() - 1) if guest else 0], rng)


func _ring(
	out: PackedFloat32Array,
	order: Array[int],
	radius: float,
	turn: Transform2D,
	rng: RandomNumberGenerator
) -> void:
	for k in 2:
		var r := radius * (1.0 - 0.45 * k)
		var count := ceili(density * TAU * r * STRIPE_WIDTH)
		for i in count:
			var angle := TAU * i / count
			var at := Vector2.from_angle(angle) * (r + rng.randf_range(-0.5, 0.5) * STRIPE_WIDTH)
			_add(out, turn, at + _jitter(rng, 0.08), order[k % order.size()], rng)


func _ribbon(
	out: PackedFloat32Array,
	order: Array[int],
	radius: float,
	turn: Transform2D,
	rng: RandomNumberGenerator
) -> void:
	var sway := radius * 0.28
	var phase := rng.randf() * TAU
	var count := ceili(density * 2.0 * radius * STRIPE_WIDTH)
	for k in order.size():
		var across := (k - (order.size() - 1) * 0.5) * STRIPE_WIDTH
		for i in count:
			var x := ((i + rng.randf()) / count * 2.0 - 1.0) * radius
			var y := sin(x / radius * PI + phase) * sway + across
			var ends := 1.0 - 0.5 * absf(x) / radius  # stripes come together at the ends
			y += rng.randf_range(-0.42, 0.42) * STRIPE_WIDTH * ends
			_add(out, turn, Vector2(x, y), order[k], rng)


func _spiral(
	out: PackedFloat32Array,
	order: Array[int],
	radius: float,
	turn: Transform2D,
	rng: RandomNumberGenerator
) -> void:
	var length := PI * SPIRAL_TURNS * radius  # of one arm, about
	var count := ceili(density * length * STRIPE_WIDTH)
	for k in 2:
		for i in count:
			var share := sqrt((i + 0.5) / count)  # evenly along the arm
			var angle := TAU * SPIRAL_TURNS * share + PI * k
			var at := Vector2.from_angle(angle) * radius * share
			_add(out, turn, at + _jitter(rng, STRIPE_WIDTH * 0.35), order[k % order.size()], rng)


func _field(
	out: PackedFloat32Array,
	order: Array[int],
	radius: float,
	turn: Transform2D,
	rng: RandomNumberGenerator
) -> void:
	var count := ceili(density * PI * radius * radius)
	var phase := rng.randf() * TAU
	for i in count:
		var share := sqrt((i + 0.5) / count)
		var angle := i * GOLDEN_ANGLE
		# The outline goes in and out a little, so it is not a perfect circle.
		var edge := 0.9 + 0.1 * sin(angle * 3.0 + phase)
		var at := Vector2.from_angle(angle) * radius * share * edge + _jitter(rng, 0.35)
		var band := floori((at.y + 1.6 * sin(at.x * 0.28 + phase)) / BAND_WIDTH)
		_add(out, turn, at, order[posmod(band, order.size())], rng)
