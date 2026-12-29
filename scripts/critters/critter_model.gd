class_name CritterModel
extends RefCounted
## Draws one [CritterKind] that has a model ([member CritterKind.model]) instead of a mesh built
## in code: one skin whose legs, ears and head move ([code]shaders/critter.gdshader[/code]). Two
## [MultiMesh]es per kind: the full model near the player and a lighter one farther away.
## Birds use [code]shaders/winged.gdshader[/code] instead: wings that open and beat.
## [br][br]
## The model file ([code]tools/make_critters.py[/code]) holds two meshes: [code]<id>[/code] and
## [code]<id>_far[/code].
## [br][br]
## Budget: one transform and one custom value per critter and frame, no allocations.

## Strength of a calm hop next to a fleeing one (1), for the swing of the legs.
const CALM_HOP: float = 0.45
## How fast a mood (scared, sitting up) comes and goes (per second).
const MOOD_RATE: float = 5.0

## The full models and the lighter ones (tests).
var near: MultiMesh
var far: MultiMesh

var _views: Array[MultiMeshInstance3D] = []
var _near_count: int = 0
var _far_count: int = 0


## Draws up to [param most] of the animal in [param scene] under [param parent], moved by
## [param material] ([method material_of], [method wings]).
func _init(scene: PackedScene, material: Material, most: int, parent: Node3D) -> void:
	near = _add_view(mesh_in(scene), most, parent, material)
	far = _add_view(mesh_in(scene, true), most, parent, material)


## Draws up to [param most] of [param kind] under [param parent].
static func of_kind(kind: CritterKind, most: int, parent: Node3D) -> CritterModel:
	return CritterModel.new(kind.model, material_of(kind), most, parent)


## What moves the model of [param kind].
static func material_of(kind: CritterKind) -> ShaderMaterial:
	if kind.winged:
		return wings(kind.model_motion)
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/critter.gdshader")
	material.set_shader_parameter(&"neck", kind.model_neck)
	for setting: StringName in kind.model_motion:
		material.set_shader_parameter(setting, kind.model_motion[setting])
	return material


## What moves a bird: [param motion] are values for [code]shaders/winged.gdshader[/code], and
## [param tints] the colours its flocks may have.
static func wings(
	motion: Dictionary[StringName, Variant], tints: Array[Color] = []
) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/winged.gdshader")
	for setting: StringName in motion:
		material.set_shader_parameter(setting, motion[setting])
	if not tints.is_empty():
		var colours := PackedVector3Array()
		for tint in tints:
			colours.append(Vector3(tint.r, tint.g, tint.b))
		material.set_shader_parameter(&"tints", colours)
	return material


## The mesh of [param kind]: from its model (the lighter one with [param light]) or built in code.
static func mesh_of(kind: CritterKind, light: bool = false) -> Mesh:
	if kind.model == null:
		return ProceduralMeshes.critter(kind.shape)
	return mesh_in(kind.model, light)


## The mesh in the model file [param from] (the lighter one with [param light]).
static func mesh_in(from: PackedScene, light: bool = false) -> Mesh:
	var scene := from.instantiate()
	var found: Mesh = null
	for node: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		if String(node.name).ends_with("_far") == light:
			found = node.mesh
	scene.free()
	return found


## Adds one critter at [param place] to the frame being drawn; [param data] is the shader's
## per-instance data ([method motion]).
func add(place: Transform3D, data: Color, light: bool) -> void:
	var view := far if light else near
	var index := _far_count if light else _near_count
	view.set_instance_transform(index, place)
	view.set_instance_custom_data(index, data)
	if light:
		_far_count += 1
	else:
		_near_count += 1


## The shader's per-instance data: how far through its move ([param progress], 0 … 1) and how
## [param strong] the move is, the animal's own [param phase], whether it swims, and its
## [param mood] (1 scared, −1 sitting up).
static func motion(progress: float, strong: float, phase: float, swims: bool, mood: float) -> Color:
	var own := fposmod(phase, 1.0) * 0.99
	return Color(progress, strong if progress < 1.0 else 0.0, own + (1.0 if swims else 0.0), mood)


## The per-instance data of a bird: how [param open] its wings are (0 … 1), its own [param phase],
## whether it swims, how far through a [param step] it is (negative: it stays put and does not
## peck) and the index of its flock's [param colour].
static func flight(
	open: float, phase: float, swims: bool = false, step: float = 0.0, colour: int = 0
) -> Color:
	return Color(open, fposmod(phase, 1.0) * 0.99 + (1.0 if swims else 0.0), step, colour)


## How open the wings are at [param t] (0 … 1) of a flight of [param seconds]: they open as it
## takes off and fold as it lands.
static func wings_at(t: float, seconds: float) -> float:
	return clampf(minf(t, 1.0 - t) * seconds / 0.15, 0.0, 1.0) if t < 1.0 else 0.0


## Keeps these from casting shadows (small birds, birds high above).
func without_shadows() -> void:
	for view in _views:
		view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Shows the critters added since the last call.
func show_added() -> void:
	near.visible_instance_count = _near_count
	far.visible_instance_count = _far_count
	_near_count = 0
	_far_count = 0


func _add_view(mesh: Mesh, most: int, parent: Node3D, material: Material) -> MultiMesh:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.use_colors = true  # without them the Compatibility renderer tints with garbage
	multimesh.mesh = mesh
	multimesh.instance_count = most
	multimesh.visible_instance_count = 0
	for i in most:
		multimesh.set_instance_color(i, Color.WHITE)
	var node := MultiMeshInstance3D.new()
	node.multimesh = multimesh
	node.material_override = material
	parent.add_child(node)
	_views.append(node)
	return multimesh
