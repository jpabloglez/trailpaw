class_name LandmarkDirector
extends Node3D
## Builds the landmarks ([LandmarkPlan]) near the player and frees them when far, and tells the
## journal when the fox reaches one ([code]EventBus.landmark_reached[/code]). Phase 21, ADR-013.
## [br][br]
## Shapes ([enum LandmarkKind.Shape]), built from the nature kit's pieces, scaled up:
## [br]- [b]Standing stones:[/b] a ring of upright slabs round a fallen one.
## [br]- [b]Great tree:[/b] one tree many times its usual size, with a trunk collider; its crown
##   shades the ground ([method is_shaded], asked through [constant WorldStreamer.SHADE_GROUP]).
## [br]- [b]Fallen giant:[/b] a huge log lying in the grass, mushrooms along it.
## [br]- [b]Rookery:[/b] tall bare trunks, each with a nest of sticks on top.
## [br]- [b]Tor:[/b] boulders stacked into a rocky crown the fox can climb.
## [br]- [b]Hot spring:[/b] a warm turquoise pool ringed by rocks, steaming; resting by it is as
##   restful as a den ([method is_cosy], [constant Rester.COSY_GROUP]).
## [br]- [b]Arch:[/b] two rock pillars bridged by a third.
## [br][br]
## [b]Seen from afar:[/b] beyond the distance fog, a landmark within its kind's
## [member LandmarkKind.far_radius] shows as a silhouette: the same pieces in one flat, hazy
## colour that ignores the fog (like the hamlets' smoke), without colliders. It fades in where
## the fog hides the landmark itself ([member LandmarkSettings.far_fade]) and out towards the
## far radius, darker than the fog's colour of the hour, and grows with the distance
## ([method far_scale]) so it stays a readable clue. A hot spring shows its steam instead
## (none on the Low preset). Low kinds (the fallen giant) have none.
## [br][br]
## A landmark is one node in the floating-origin group. Budget: landmarks are looked up once a
## second; cells already worked out (usually by the chunk workers) cost a dictionary lookup, and
## at most one new cell is worked out per lookup. Building one is a few dozen nodes, once; a
## silhouette's colour is set once a second.

## A landmark was built near the player ([param root] at its place, in the floating-origin
## group).
signal landmark_built(landmark: Landmark, root: Node3D)

## Where the landmarks are; none without [member TerrainSettings.landmarks].
@export var terrain: TerrainSettings
## The player; defaults to the [code]player[/code] group.
@export var player: Node3D

var _built: Dictionary[Vector2i, Node3D] = {}  # cell → its root
var _landmarks: Dictionary[Vector2i, Landmark] = {}
var _far: Dictionary[Vector2i, Node3D] = {}  # cell → its silhouette
var _far_marks: Dictionary[Vector2i, Landmark] = {}
var _far_looks: Dictionary[Vector2i, StandardMaterial3D] = {}
var _far_look: StandardMaterial3D  # set while a silhouette is being built
var _since: float = 1.0
var _sampler: HeightSampler
var _sampler_seed: int = -1
var _bark: StandardMaterial3D
var _nest: StandardMaterial3D
var _pool: StandardMaterial3D


func _ready() -> void:
	add_to_group(WorldStreamer.SHADE_GROUP)
	add_to_group(Rester.COSY_GROUP)


func _process(delta: float) -> void:
	_since += delta
	if _since >= 1.0:
		_since = 0.0
		refresh()


## Builds landmarks that came within reach, frees those left behind and reports the one reached.
func refresh() -> void:
	var focus := _player()
	if focus == null or terrain == null or terrain.landmarks == null:
		return
	var settings := terrain.landmarks
	var at := GameState.absolute_position(focus.global_position)
	for cell: Vector2i in _built.keys():
		var centre := _landmarks[cell].centre
		if Vector2(centre.x - at.x, centre.z - at.z).length() > settings.free_radius:
			_built[cell].queue_free()
			_built.erase(cell)
			_landmarks.erase(cell)
	for cell: Vector2i in _far.keys():
		var centre := _far_marks[cell].centre
		if Vector2(centre.x - at.x, centre.z - at.z).length() > _far_marks[cell].kind.far_radius:
			_far[cell].queue_free()
			_far.erase(cell)
			_far_marks.erase(cell)
			_far_looks.erase(cell)
	var haze := _haze()
	for found in _nearby(at, settings):
		var d := Vector2(found.centre.x - at.x, found.centre.z - at.z).length()
		if d <= settings.build_radius and not _built.has(found.cell):
			_build(found)
		if d <= found.kind.far_radius and not _far.has(found.cell):
			_build_far(found)
		if _far_looks.has(found.cell):
			_tint(_far_looks[found.cell], found.kind, d, settings, haze)
			_far[found.cell].scale = Vector3.ONE * far_scale(d, settings)
		if d <= found.kind.discover_radius:
			EventBus.landmark_reached.emit(found.key(), found.kind.id, found.centre)


## Cells of the landmarks built now.
func built_cells() -> Array[Vector2i]:
	return _built.keys()


## The node of the landmark of [param cell], or null.
func landmark_root(cell: Vector2i) -> Node3D:
	return _built.get(cell)


## The silhouette of the landmark of [param cell] (seen from afar), or null.
func silhouette_of(cell: Vector2i) -> Node3D:
	return _far.get(cell)


## The landmarks whose silhouettes stand now.
func far_landmarks() -> Array[Landmark]:
	return _far_marks.values()


## How opaque the silhouette of [param cell] is now (0 when it has none).
func far_alpha(cell: Vector2i) -> float:
	var look: StandardMaterial3D = _far_looks.get(cell)
	return look.albedo_color.a if look != null else 0.0


## How much a silhouette [param d] metres away is enlarged: 1 up to
## [member LandmarkSettings.far_ref_distance], then growing with the distance.
static func far_scale(d: float, settings: LandmarkSettings) -> float:
	return clampf(d / settings.far_ref_distance, 1.0, settings.far_max_scale)


## The landmark of [param cell] built now, or null.
func landmark_of(cell: Vector2i) -> Landmark:
	return _landmarks.get(cell)


## Whether global position [param where] is in a landmark's shade (a great tree's crown).
func is_shaded(where: Vector3) -> bool:
	var at := GameState.absolute_position(where)
	for cell: Vector2i in _landmarks:
		var found := _landmarks[cell]
		var r := found.kind.shade_radius
		if r > 0.0 and Vector2(found.centre.x - at.x, found.centre.z - at.z).length() <= r:
			return true
	return false


## Whether global position [param where] is by a hot spring (restful as a den).
func is_cosy(where: Vector3) -> bool:
	var at := GameState.absolute_position(where)
	for cell: Vector2i in _landmarks:
		var found := _landmarks[cell]
		var r := found.kind.cosy_radius
		if r > 0.0 and Vector2(found.centre.x - at.x, found.centre.z - at.z).length() <= r:
			return true
	return false


# Landmarks within the build radius or the widest far radius; works out at most one new cell
# this call.
func _nearby(at: Vector3, settings: LandmarkSettings) -> Array[Landmark]:
	var out: Array[Landmark] = []
	var sampler := _sampler_for()
	var r := maxf(settings.build_radius, settings.widest_far_radius())
	var lo := Vector2i(
		floori((at.x - r) / settings.cell_size), floori((at.z - r) / settings.cell_size)
	)
	var hi := Vector2i(
		floori((at.x + r) / settings.cell_size), floori((at.z + r) / settings.cell_size)
	)
	var budget := 1
	for cx in range(lo.x, hi.x + 1):
		for cz in range(lo.y, hi.y + 1):
			var cell := Vector2i(cx, cz)
			if not LandmarkPlan.is_cached(cell, GameState.world_seed):
				if budget == 0:
					continue
				budget -= 1
			var found := LandmarkPlan.landmark(
				cell, settings, sampler, GameState.world_seed, terrain.sea_level, terrain.hamlets
			)
			if (
				found != null
				and Vector2(found.centre.x - at.x, found.centre.z - at.z).length() <= r
			):
				out.append(found)
	return out


func _build(found: Landmark) -> void:
	var root := _shape(found, "Landmark_%d_%d" % [found.cell.x, found.cell.y])
	_built[found.cell] = root
	_landmarks[found.cell] = found
	landmark_built.emit(found, root)


# The silhouette: the same pieces in one hazy colour, no colliders (or a steam column).
func _build_far(found: Landmark) -> void:
	_far_look = StandardMaterial3D.new()
	_far_look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_far_look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_far_look.disable_fog = true  # it must read above the hazy horizon
	_far_look.albedo_color = Color(0, 0, 0, 0)
	var root := _shape(found, "Far_%d_%d" % [found.cell.x, found.cell.y])
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_far[found.cell] = root
	_far_marks[found.cell] = found
	_far_looks[found.cell] = _far_look
	_far_look = null


# Builds the pieces of [param found] under a new root named [param node_name].
func _shape(found: Landmark, node_name: String) -> Node3D:
	var root := Node3D.new()
	root.name = node_name
	root.add_to_group(FloatingOrigin.SHIFTABLE_GROUP)
	add_child(root)
	root.global_position = GameState.local_position(found.centre)
	root.rotation.y = found.yaw
	var rng := RandomNumberGenerator.new()
	rng.seed = found.seed
	var kind := found.kind
	match kind.shape:
		LandmarkKind.Shape.STANDING_STONES:
			_standing_stones(root, kind, rng)
		LandmarkKind.Shape.GREAT_TREE:
			_great_tree(root, kind, rng)
		LandmarkKind.Shape.FALLEN_GIANT:
			_fallen_giant(root, kind, rng)
		LandmarkKind.Shape.ROOKERY:
			_rookery(root, kind, rng)
		LandmarkKind.Shape.TOR:
			_tor(root, kind, rng)
		LandmarkKind.Shape.HOT_SPRING:
			_hot_spring(root, kind, rng)
		LandmarkKind.Shape.ARCH:
			_arch(root, kind)
	return root


# Sets a silhouette's colour: darker than the fog's, fading in past the fog and out towards
# the far radius. A steam column stays pale.
func _tint(
	look: StandardMaterial3D, kind: LandmarkKind, d: float, settings: LandmarkSettings, haze: Color
) -> void:
	var alpha := (
		smoothstep(settings.far_fade.x, settings.far_fade.y, d)
		* (1.0 - smoothstep(kind.far_radius * 0.7, kind.far_radius, d))
		* settings.far_alpha
	)
	var colour := (
		haze.lightened(0.6)
		if kind.shape == LandmarkKind.Shape.HOT_SPRING
		else haze.darkened(1.0 - settings.far_shade)
	)
	colour.a = alpha
	look.albedo_color = colour


# The fog's colour now (the colour the far land takes), or a grey-blue without one.
func _haze() -> Color:
	var world := get_world_3d()
	var environment := world.environment if world != null else null
	if environment == null or not environment.fog_enabled:
		return Color(0.62, 0.68, 0.74)
	return environment.fog_light_color


# A ring of standing slabs (the rock stretched upright, its mossy top still on top), facing
# the middle, round a fallen one.
func _standing_stones(root: Node3D, kind: LandmarkKind, rng: RandomNumberGenerator) -> void:
	var count := 7
	for i in count:
		var around := (i + rng.randf_range(-0.15, 0.15)) * TAU / count
		var tall := rng.randf_range(0.85, 1.15)
		var stone := _piece(kind.vegetation, "Stone%d" % i)
		var out := Vector3(cos(around), 0.0, sin(around))
		var yaw := -around + PI * 0.5  # its broad face towards the middle
		stone.scale = Vector3(3.0, 15.0 * tall, 1.4)
		stone.rotation.y = yaw
		stone.position = out * kind.size + Vector3.UP * -0.3
		root.add_child(stone)
		var height := 0.26 * 15.0 * tall
		_box(root, out * kind.size + Vector3.UP * height * 0.5, Vector3(2.3, height, 1.3), yaw)
	var altar := _piece(kind.vegetation, "Altar")
	altar.scale = Vector3(3.0, 2.0, 3.0)
	altar.rotation.y = rng.randf() * TAU
	root.add_child(altar)


func _great_tree(root: Node3D, kind: LandmarkKind, rng: RandomNumberGenerator) -> void:
	var tree := _piece(kind.vegetation, "GreatTree")
	tree.scale = Vector3.ONE * kind.size
	tree.rotation.y = rng.randf() * TAU
	tree.position.y = -0.3  # roots into the slope
	root.add_child(tree)
	_cylinder(root, Vector3(0.0, 3.0, 0.0), kind.size * 0.05, 6.0)


# A huge log lying on the ground, mushrooms growing along it.
func _fallen_giant(root: Node3D, kind: LandmarkKind, rng: RandomNumberGenerator) -> void:
	var trunk := _piece(kind.vegetation, "Trunk")
	var width := kind.size * 0.34
	trunk.scale = Vector3(kind.size, width, width)
	trunk.position.y = -0.25
	root.add_child(trunk)
	_box(root, Vector3(0.0, 0.42 * width * 0.5, 0.0), Vector3(kind.size, 0.42 * width, 0.5 * width))
	if kind.accent == null:
		return
	for i in 5:
		var mushrooms := _piece(kind.accent, "Mushrooms%d" % i)
		mushrooms.scale = Vector3.ONE * rng.randf_range(5.0, 8.0)
		var along := rng.randf_range(-0.4, 0.4) * kind.size
		var side := (0.28 * width) * (1.0 if i % 2 == 0 else -1.0)
		mushrooms.position = Vector3(along, 0.0, side)
		root.add_child(mushrooms)


# Tall bare trunks, each with a nest of sticks on top.
func _rookery(root: Node3D, kind: LandmarkKind, rng: RandomNumberGenerator) -> void:
	_materials()
	for i in 4:
		var height := rng.randf_range(0.75, 1.0) * kind.size
		var at := Vector3.ZERO if i == 0 else Vector3.FORWARD.rotated(Vector3.UP, i * TAU / 3.0)
		at *= rng.randf_range(3.5, 5.5)
		var pole := MeshInstance3D.new()
		pole.name = "Trunk%d" % i
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.22
		mesh.bottom_radius = 0.55
		mesh.height = height
		mesh.radial_segments = 7
		mesh.rings = 1
		mesh.material = _far_look if _far_look != null else _bark
		pole.mesh = mesh
		pole.position = at + Vector3.UP * (height * 0.5 - 0.2)
		pole.rotation = Vector3(rng.randf_range(-0.06, 0.06), 0.0, rng.randf_range(-0.06, 0.06))
		root.add_child(pole)
		_cylinder(root, at + Vector3.UP * 2.0, 0.5, 4.0)
		for b in 2:  # two bare branches reaching out below the nest
			var branch := MeshInstance3D.new()
			branch.name = "Branch%d_%d" % [i, b]
			var limb := CylinderMesh.new()
			limb.top_radius = 0.06
			limb.bottom_radius = 0.16
			limb.height = rng.randf_range(2.0, 3.2)
			limb.radial_segments = 5
			limb.rings = 1
			limb.material = _far_look if _far_look != null else _bark
			branch.mesh = limb
			var turn := rng.randf() * TAU
			branch.basis = Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, rng.randf_range(0.7, 1.0))
			branch.position = (
				at
				+ Vector3.UP * height * rng.randf_range(0.55, 0.8)
				+ branch.basis.y * limb.height * 0.5
			)
			root.add_child(branch)
		var nest := MeshInstance3D.new()
		nest.name = "Nest%d" % i
		var bowl := CylinderMesh.new()
		bowl.top_radius = 1.2
		bowl.bottom_radius = 0.7
		bowl.height = 0.7
		bowl.radial_segments = 9
		bowl.rings = 1
		bowl.material = _far_look if _far_look != null else _nest
		nest.mesh = bowl
		nest.position = at + Vector3.UP * (height - 0.3)
		root.add_child(nest)


# Boulders stacked into a rocky crown; each is a box the fox can stand on.
func _tor(root: Node3D, kind: LandmarkKind, rng: RandomNumberGenerator) -> void:
	var y := -0.4
	var s := kind.size
	for i in 3:
		var rock := _piece(kind.vegetation, "Boulder%d" % i)
		var offset := Vector3(rng.randf_range(-0.12, 0.12), 0.0, rng.randf_range(-0.12, 0.12)) * s
		rock.scale = Vector3(s, s * 1.2, s)
		rock.rotation.y = rng.randf() * TAU
		rock.position = offset + Vector3.UP * y
		root.add_child(rock)
		var height := 0.32 * s * 1.2
		_box(root, offset + Vector3.UP * (y + height * 0.5), Vector3(0.8 * s, height, 0.8 * s))
		y += height * 0.8
		s *= 0.72


# A warm pool ringed by rocks, with steam rising (when motion effects are on).
func _hot_spring(root: Node3D, kind: LandmarkKind, rng: RandomNumberGenerator) -> void:
	_materials()
	if _far_look != null:
		if Settings.quality == null or Settings.quality.motion_effects:
			root.add_child(_steam_column(kind))
		return
	var pool := MeshInstance3D.new()
	pool.name = "Pool"
	var disc := CylinderMesh.new()
	disc.top_radius = kind.size
	disc.bottom_radius = kind.size
	disc.height = 0.2
	disc.radial_segments = 24
	disc.rings = 1
	disc.material = _pool
	pool.mesh = disc
	pool.position.y = 0.05
	root.add_child(pool)
	for i in 9:
		var around := (i + rng.randf_range(-0.2, 0.2)) * TAU / 9.0
		if kind.vegetation == null:
			break
		var rock := _piece(kind.vegetation, "Rock%d" % i)
		rock.scale = Vector3.ONE * rng.randf_range(1.2, 1.9)
		rock.rotation.y = rng.randf() * TAU
		rock.position = Vector3(cos(around), 0.0, sin(around)) * (kind.size + 0.7)
		root.add_child(rock)
	if Settings.quality != null and not Settings.quality.motion_effects:
		return
	var steam := GPUParticles3D.new()
	steam.name = "Steam"
	steam.amount = 40
	steam.lifetime = 5.0
	steam.position.y = 0.3
	steam.visibility_aabb = AABB(Vector3(-8, -1, -8), Vector3(16, 20, 16))
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(kind.size * 0.7, 0.1, kind.size * 0.7)
	process.direction = Vector3.UP
	process.spread = 12.0
	process.initial_velocity_min = 0.6
	process.initial_velocity_max = 1.2
	process.gravity = Vector3(0.0, 0.1, 0.0)
	process.scale_min = 1.0
	process.scale_max = 2.2
	steam.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 1.6
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.albedo_color = Color(1.0, 1.0, 1.0, 0.22)
	look.albedo_texture = _puff()
	quad.material = look
	steam.draw_pass_1 = quad
	root.add_child(steam)


# A tall, slow column of steam over a hot spring, seen from afar (its look is the silhouette's).
func _steam_column(kind: LandmarkKind) -> GPUParticles3D:
	var height := terrain.landmarks.steam_height
	var column := GPUParticles3D.new()
	column.name = "SteamColumn"
	column.amount = 32
	column.lifetime = 10.0
	column.preprocess = 10.0  # already risen when it appears
	column.local_coords = true  # grows with the silhouette's scale
	column.visibility_aabb = AABB(Vector3(-20, -2, -20), Vector3(40, height + 20.0, 40))
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = kind.size * 0.6
	process.direction = Vector3.UP
	process.spread = 5.0
	process.initial_velocity_min = height / 10.0 * 0.85
	process.initial_velocity_max = height / 10.0 * 1.15
	process.scale_min = 1.0
	process.scale_max = 1.6
	column.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 9.0  # a few pixels wide a kilometre away
	_far_look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_far_look.albedo_texture = _puff()
	quad.material = _far_look
	column.draw_pass_1 = quad
	return column


# Two rock pillars (stretched upright, mossy tops kept) bridged by a third lying across them.
func _arch(root: Node3D, kind: LandmarkKind) -> void:
	var s := kind.size
	var height := 0.26 * 3.9 * s  # the rock's height × its stretch
	for side: float in [-1.0, 1.0]:
		var pillar := _piece(kind.vegetation, "Pillar%s" % ("L" if side < 0.0 else "R"))
		pillar.scale = Vector3(0.48 * s, 3.9 * s, 0.34 * s)
		var x := side * 0.6 * s
		pillar.position = Vector3(x, -0.4, 0.0)
		root.add_child(pillar)
		_box(root, Vector3(x, 0.5 * height, 0.0), Vector3(0.36 * s, height, 0.32 * s))
	var lintel := _piece(kind.vegetation, "Lintel")
	lintel.scale = Vector3(1.75 * s, 0.9 * s, 0.45 * s)
	lintel.position.y = height - 0.9
	root.add_child(lintel)
	var thick := 0.26 * 0.9 * s
	_box(root, Vector3(0.0, height - 0.9 + thick * 0.5, 0.0), Vector3(1.6 * s, thick, 0.4 * s))


# One piece of the nature kit: the chunks' own mesh when the streamer has it (same colours as
# its kin), else the vegetation type's scene.
func _piece(type: VegetationType, node_name: String) -> Node3D:
	var shown: Node3D
	var streamer := get_tree().get_first_node_in_group(WorldStreamer.GROUP) as WorldStreamer
	var mesh := streamer.vegetation_mesh(type.id) if streamer != null else null
	if mesh != null:
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		shown = instance
	else:
		shown = type.scene.instantiate()
	shown.name = node_name
	if _far_look != null:
		for part: MeshInstance3D in shown.find_children("*", "MeshInstance3D", true, false):
			part.material_override = _far_look
		if shown is MeshInstance3D:
			(shown as MeshInstance3D).material_override = _far_look
	return shown


# A box collider centred at [param at] (relative to [param root]), turned by [param yaw].
func _box(root: Node3D, at: Vector3, size: Vector3, yaw: float = 0.0) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	_body(root, at, shape, yaw)


# An upright cylinder collider centred at [param at].
func _cylinder(root: Node3D, at: Vector3, radius: float, height: float) -> void:
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	_body(root, at, shape, 0.0)


func _body(root: Node3D, at: Vector3, shape: Shape3D, yaw: float) -> void:
	if _far_look != null:
		return  # a silhouette is only seen
	var body := StaticBody3D.new()
	body.name = "Body%d" % root.get_child_count()
	body.collision_layer = 1
	body.collision_mask = 0
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	body.position = at
	body.rotation.y = yaw
	root.add_child(body)


# A soft round puff: white in the middle, fading to nothing at the edge.
static func _puff() -> GradientTexture2D:
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	var puff := GradientTexture2D.new()
	puff.gradient = fade
	puff.fill = GradientTexture2D.FILL_RADIAL
	puff.fill_from = Vector2(0.5, 0.5)
	puff.fill_to = Vector2(1.0, 0.5)
	puff.width = 64
	puff.height = 64
	return puff


func _materials() -> void:
	if _bark != null:
		return
	_bark = StandardMaterial3D.new()
	_bark.albedo_color = Color(0.46, 0.42, 0.38)
	_bark.roughness = 0.95
	_nest = StandardMaterial3D.new()
	_nest.albedo_color = Color(0.5, 0.38, 0.24)
	_nest.roughness = 1.0
	_pool = StandardMaterial3D.new()
	_pool.albedo_color = Color(0.36, 0.78, 0.8, 0.85)
	_pool.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_pool.roughness = 0.08
	_pool.metallic_specular = 0.8


func _sampler_for() -> HeightSampler:
	if _sampler == null or _sampler_seed != GameState.world_seed:
		_sampler = HeightSampler.new(terrain, GameState.world_seed)
		_sampler_seed = GameState.world_seed
	return _sampler


func _player() -> Node3D:
	if player != null and is_instance_valid(player):
		return player
	return get_tree().get_first_node_in_group(Animal.PLAYER_GROUP) as Node3D
