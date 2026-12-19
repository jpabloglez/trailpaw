class_name DenDirector
extends Node3D
## The den (Phase 21): builds the den sites of [DenPlan] near the fox — a dark hollow under
## rocks or the roots of an old stump — and frees those left behind. Each offers an
## [Interactable]: "Make this your den" (a SETTLE interaction) until it is the fox's
## [member home], then "Rest in your den" (a REST interaction with id
## [constant Rester.HOME_ID], so resting there recovers fastest). Only one den is home at a
## time: choosing another moves it and emits [code]EventBus.den_chosen[/code].
## [br][br]
## At home, the finds collected ([member AnimalJournal.finds]) lie on a ring round the den, one
## fixed place per kind, and resting there for [member DenSettings.save_after] seconds emits
## [code]EventBus.den_rested[/code] once a rest (the [WorldController] saves the game). Close
## to a den that is not home, [code]EventBus.den_nearby[/code] fires once a second (the hint).
## [br][br]
## A den is one node in the floating-origin group. Budget: a look once a second (≈ 4 cells,
## each ≤ 30 height samples); per frame, one distance test while resting.

## Half the arc (radians) round a root den's mouth that its roots keep clear of.
const MOUTH_GAP: float = 0.8

## Where dens are and what home does.
@export var settings: DenSettings
## The world (heights, sea level, biomes, hamlets and landmarks to keep clear of).
@export var terrain: TerrainSettings
## The journal keeping the finds shown at home (optional).
@export var encounters: EncounterTracker
## The kinds of finds (their looks and places on the ring; optional).
@export var finds: FindSettings
## The player's state machine: resting is being in [constant Rester.REST_STATE].
@export var state_machine: StateMachine
## The player; defaults to the [code]player[/code] group.
@export var player: Node3D

## The den chosen as home (saved by the [WorldController]).
var home := DenHome.new()

var _built: Dictionary[String, Node3D] = {}  # site key → its root
var _sites: Dictionary[String, DenSite] = {}
var _since: float = 1.0
var _rested: float = 0.0
var _told: bool = false  # den_rested emitted during this rest
var _sampler: HeightSampler
var _sampler_seed: int = -1
var _settle: InteractionDefinition
var _move: InteractionDefinition
var _rest: InteractionDefinition
var _looks: Dictionary[StringName, Array] = {}  # find kind id → [main, accent] materials
var _materials: Dictionary[StringName, StandardMaterial3D] = {}


func _ready() -> void:
	EventBus.find_collected.connect(func(_id: StringName, _first: bool) -> void: _redisplay())


func _process(delta: float) -> void:
	_since += delta
	if _since >= 1.0:
		_since = 0.0
		refresh()
	var resting := state_machine != null and state_machine.current_state_name() == Rester.REST_STATE
	watch(delta, resting)


## Builds the dens that came within reach and frees those left behind.
func refresh() -> void:
	var focus := _player()
	if focus == null or settings == null or terrain == null:
		return
	var at := GameState.absolute_position(focus.global_position)
	for key: String in _built.keys():
		if _flat_distance(_sites[key].at, at) > settings.free_radius:
			_built[key].queue_free()
			_built.erase(key)
			_sites.erase(key)
	for site in DenPlan.near(
		at.x, at.z, settings.build_radius, settings, _sampler_for(), GameState.world_seed, terrain
	):
		if not _built.has(site.key()):
			_build(site)
	for key: String in _sites:
		var close := _flat_distance(_sites[key].at, at) <= settings.home_radius + settings.reach
		if close and not home.is_home(key):
			EventBus.den_nearby.emit(key)
			break


## Counts the fox's rest at home; after [member DenSettings.save_after] seconds,
## [code]EventBus.den_rested[/code] fires (once a rest). Returns whether it fired now.
func watch(delta: float, resting: bool) -> bool:
	var focus := _player()
	if not resting or focus == null or not home.has_home():
		_rested = 0.0
		_told = false
		return false
	var at := GameState.absolute_position(focus.global_position)
	if _flat_distance(home.at, at) > settings.home_radius:
		_rested = 0.0
		return false
	_rested += delta
	if _told or _rested < settings.save_after:
		return false
	_told = true
	EventBus.den_rested.emit(home.key)
	return true


## Makes the den site [param key] (built now) the home. Returns whether it moved from another
## den; false too when [param key] is not built or is already home.
func choose(key: String) -> bool:
	var site: DenSite = _sites.get(key)
	if site == null or home.is_home(key):
		return false
	var before := home.key
	var moved := home.choose(key, site.at)
	if _built.has(before):
		_dress(before)
	_dress(key)
	EventBus.den_chosen.emit(key, moved)
	return moved


## Keys of the den sites built now.
func built_keys() -> Array[String]:
	return _built.keys()


## The node of the den site [param key], or null.
func node_of(key: String) -> Node3D:
	return _built.get(key)


## The den site [param key] built now, or null.
func site_of(key: String) -> DenSite:
	return _sites.get(key)


## How many finds lie round the home den now (0 when it is not built).
func displayed() -> int:
	var root: Node3D = _built.get(home.key)
	if root == null or not root.has_node(^"Display"):
		return 0
	return root.get_node(^"Display").get_child_count()


func _build(site: DenSite) -> void:
	var root := Node3D.new()
	root.name = "Den_%d_%d" % [site.cell.x, site.cell.y]
	root.add_to_group(FloatingOrigin.SHIFTABLE_GROUP)
	add_child(root)
	root.global_position = GameState.local_position(site.at)
	var rng := RandomNumberGenerator.new()
	rng.seed = site.seed
	var shell := Node3D.new()
	shell.name = "Shell"
	shell.rotation.y = site.yaw
	root.add_child(shell)
	if site.rocky:
		_rocks(shell, rng)
	else:
		_roots(shell, rng)
	var s := settings.size
	var hollow := _mesh(shell, _ball(s * 0.32, s * 0.4), _material(&"hollow"))
	hollow.name = "Hollow"
	hollow.scale = Vector3(1.0, 0.8, 0.7)
	hollow.position = Vector3(0.0, s * 0.08, -s * 0.12)
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1
	body.collision_mask = 0
	var collider := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = s * 0.3
	shape.height = s * 0.6
	collider.shape = shape
	body.add_child(collider)
	body.position = Vector3(0.0, s * 0.3, s * 0.2)  # behind the mouth: the fox lies in front
	shell.add_child(body)
	var area := Interactable.new()
	area.name = "Den"
	var reach := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = settings.reach
	reach.shape = sphere
	area.add_child(reach)
	area.position = Vector3(0.0, 0.3, -s * 0.55)
	area.consumed.connect(_on_settled.bind(site.key()))
	shell.add_child(area)
	_built[site.key()] = root
	_sites[site.key()] = site
	_dress(site.key())


# Sets the den's interaction, bedding and finds for whether it is home now.
func _dress(key: String) -> void:
	var root := _built[key]
	var shell := root.get_node(^"Shell") as Node3D
	var area := shell.get_node(^"Den") as Interactable
	var is_home := home.is_home(key)
	area.definition = _rest_action() if is_home else _settle_action(home.has_home())
	for old: StringName in [&"Bedding", &"Display"]:
		var node := root.get_node_or_null(NodePath(old))
		if node == null:
			node = shell.get_node_or_null(NodePath(old))
		if node != null:
			node.get_parent().remove_child(node)
			node.queue_free()
	if not is_home:
		return
	var s := settings.size
	var bedding := _mesh(shell, _disc(s * 0.28, 0.06), _material(&"bedding"))
	bedding.name = "Bedding"
	bedding.position = Vector3(0.0, 0.03, -s * 0.38)
	root.add_child(_display(_sites[key]))


# The finds collected on a ring round the den: kind i of the settings keeps slot i.
func _display(site: DenSite) -> Node3D:
	var shown := Node3D.new()
	shown.name = "Display"
	if encounters == null or finds == null or finds.kinds.is_empty():
		return shown
	var collection := encounters.journal.finds
	var slots := finds.kinds.size()
	var sampler := _sampler_for()
	for i in slots:
		var kind := finds.kinds[i]
		if collection.count(kind.id) <= 0:
			continue
		var angle := site.yaw + PI + (float(i) + 0.5) / slots * TAU  # starts behind the den
		var offset := Vector2.from_angle(angle) * settings.display_radius
		var ground := sampler.height_at(site.at.x + offset.x, site.at.z + offset.y)
		var look := Node3D.new()
		look.name = String(kind.id)
		look.position = Vector3(offset.x, ground - site.at.y + 0.02, offset.y)
		look.rotation.y = -angle
		look.scale = Vector3.ONE * settings.display_scale
		shown.add_child(look)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(kind.id)
		FindShapes.build(look, kind, _looks_of(kind), rng)
	return shown


func _redisplay() -> void:
	if _built.has(home.key):
		_dress(home.key)


# Two boulders either side of the mouth and a flat capstone over them, with a few pebbles.
func _rocks(shell: Node3D, rng: RandomNumberGenerator) -> void:
	var s := settings.size
	var stone := _material(&"stone")
	for side in [-1.0, 1.0]:
		var r := s * rng.randf_range(0.26, 0.32)
		var boulder := _mesh(shell, _ball(r, r * 1.6), stone)
		boulder.position = Vector3(side * s * 0.34, r * 0.55, s * 0.02)
		boulder.rotation = Vector3(rng.randf_range(-0.2, 0.2), rng.randf() * TAU, 0.0)
	var cap := _mesh(shell, _ball(s * 0.5, s * 0.36), stone)
	cap.position = Vector3(0.0, s * 0.62, s * 0.08)
	cap.scale = Vector3(1.0, 1.0, 0.85)
	cap.rotation = Vector3(rng.randf_range(-0.12, 0.12), rng.randf() * TAU, 0.0)
	var back := _mesh(shell, _ball(s * 0.36, s * 0.6), stone)
	back.position = Vector3(0.0, s * 0.25, s * 0.34)
	for i in 3:
		var pebble := _mesh(shell, _ball(s * 0.07, s * 0.08), stone)
		var at := Vector2.from_angle(rng.randf() * TAU) * s * rng.randf_range(0.5, 0.7)
		pebble.position = Vector3(at.x, s * 0.02, at.y)


# An old stump behind the mouth, its roots arching down to the ground round it.
func _roots(shell: Node3D, rng: RandomNumberGenerator) -> void:
	var s := settings.size
	var bark := _material(&"bark")
	var stump := MeshInstance3D.new()
	stump.name = "Stump"
	var trunk := CylinderMesh.new()
	trunk.top_radius = s * 0.3
	trunk.bottom_radius = s * 0.38
	trunk.height = s * 0.75
	trunk.radial_segments = 7
	trunk.rings = 1
	stump.mesh = trunk
	stump.material_override = bark
	stump.position = Vector3(0.0, s * 0.55, s * 0.18)
	shell.add_child(stump)
	var top := _mesh(shell, _disc(s * 0.29, 0.03), _material(&"wood"))
	top.position = Vector3(0.0, s * 0.93, s * 0.18)
	var roots := 6
	for i in roots:
		var t := (float(i) + 0.5 + rng.randf_range(-0.2, 0.2)) / roots
		var angle := -PI / 2 + MOUTH_GAP + t * (TAU - 2.0 * MOUTH_GAP)  # none across the mouth
		var out := Vector2.from_angle(angle)
		var length := s * rng.randf_range(0.5, 0.65)
		var rod := CylinderMesh.new()
		rod.top_radius = s * 0.07
		rod.bottom_radius = s * 0.04
		rod.height = length
		rod.radial_segments = 5
		rod.rings = 1
		var root := MeshInstance3D.new()
		root.name = "Root%d" % i
		root.mesh = rod
		root.material_override = bark
		var down := Vector3(out.x, -0.9, out.y).normalized()
		var from := Vector3(out.x * s * 0.3, s * 0.48, s * 0.18 + out.y * s * 0.3)
		root.position = from + down * length * 0.5
		root.basis = Basis(Quaternion(Vector3.UP, down))  # the rod runs along its y axis
		shell.add_child(root)


func _settle_action(moving: bool) -> InteractionDefinition:
	if moving:
		if _move == null:
			_move = _settle_definition("Move your den here")
		return _move
	if _settle == null:
		_settle = _settle_definition("Make this your den")
	return _settle


func _settle_definition(prompt: String) -> InteractionDefinition:
	var action := InteractionDefinition.new()
	action.id = &"den_settle"
	action.type = InteractionDefinition.Type.SETTLE
	action.prompt = prompt
	action.mode = InteractionDefinition.Mode.ONCE
	action.animation = &"sniff"
	action.duration = settings.settle_seconds
	return action


func _rest_action() -> InteractionDefinition:
	if _rest == null:
		_rest = InteractionDefinition.new()
		_rest.id = Rester.HOME_ID
		_rest.type = InteractionDefinition.Type.REST
		_rest.prompt = "Rest in your den"
		_rest.mode = InteractionDefinition.Mode.HOLD
		_rest.animation = &"lie_down"
	return _rest


func _on_settled(key: String) -> void:
	choose(key)


func _material(id: StringName) -> StandardMaterial3D:
	if not _materials.has(id):
		var made := StandardMaterial3D.new()
		made.roughness = 0.95
		match id:
			&"stone":
				made.albedo_color = Color(0.52, 0.49, 0.45)
			&"bark":
				made.albedo_color = Color(0.36, 0.26, 0.18)
			&"wood":
				made.albedo_color = Color(0.62, 0.5, 0.34)
			&"bedding":
				made.albedo_color = Color(0.78, 0.68, 0.42)
			_:
				made.albedo_color = Color(0.07, 0.05, 0.04)  # the hollow
				made.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_materials[id] = made
	return _materials[id]


func _looks_of(kind: FindKind) -> Array:
	if not _looks.has(kind.id):
		_looks[kind.id] = [FindShapes.material(kind.color), FindShapes.material(kind.accent)]
	return _looks[kind.id]


static func _mesh(parent: Node3D, mesh: Mesh, material: Material) -> MeshInstance3D:
	var shown := MeshInstance3D.new()
	shown.mesh = mesh
	shown.material_override = material
	parent.add_child(shown)
	return shown


static func _ball(radius: float, height: float) -> SphereMesh:
	var mesh := SphereMesh.new()  # few facets: low-poly like the nature kit
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 7
	mesh.rings = 3
	return mesh


static func _disc(radius: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 1
	return mesh


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _sampler_for() -> HeightSampler:
	if _sampler == null or _sampler_seed != GameState.world_seed:
		_sampler = HeightSampler.new(terrain, GameState.world_seed)
		_sampler_seed = GameState.world_seed
	return _sampler


func _player() -> Node3D:
	if player != null and is_instance_valid(player):
		return player
	return get_tree().get_first_node_in_group(Animal.PLAYER_GROUP) as Node3D
