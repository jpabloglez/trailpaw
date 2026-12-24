class_name KingfisherPerches
extends Node3D
## The kingfishers' perches (Phase 22): bare branches standing in the shallows, two for each
## bird, kept by the [CritterSystem] that rolls it and dropped with its chunk. Drawn with one
## [MultiMeshInstance3D]; too thin to need colliders. Places are where the bird's feet go
## ([constant CritterCore.PERCH_HEIGHT] above the water), local, and follow floating-origin
## rebases.
## [br][br]
## Budget: a handful near the fox; the MultiMesh is rewritten only when one is added or dropped.

var _chunks: Array[Vector2i] = []
var _places := PackedVector3Array()
var _yaws := PackedFloat32Array()
var _view: MultiMeshInstance3D


func _ready() -> void:
	_view = MultiMeshInstance3D.new()
	_view.name = "Branches"
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = ProceduralMeshes.perch()
	_view.multimesh = multimesh
	var look := StandardMaterial3D.new()
	look.vertex_color_use_as_albedo = true
	look.roughness = 0.95
	_view.material_override = look
	add_child(_view)
	EventBus.origin_shifted.connect(_on_origin_shifted)


## Adds a perch of chunk [param chunk] with its top at local [param at], turned [param yaw].
func add(chunk: Vector2i, at: Vector3, yaw: float) -> void:
	_chunks.append(chunk)
	_places.append(at)
	_yaws.append(yaw)
	_redraw()


## Drops the perches of chunks not in [param available] (chunk → true).
func keep_only(available: Dictionary) -> void:
	var before := _chunks.size()
	for i in range(before - 1, -1, -1):
		if not available.has(_chunks[i]):
			_chunks.remove_at(i)
			_places.remove_at(i)
			_yaws.remove_at(i)
	if _chunks.size() != before:
		_redraw()


## The perches of [param chunk] (local).
func of(chunk: Vector2i) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in _chunks.size():
		if _chunks[i] == chunk:
			out.append(_places[i])
	return out


## Perches standing now.
func count() -> int:
	return _places.size()


func _redraw() -> void:
	if _view == null:
		return
	var multimesh := _view.multimesh
	multimesh.instance_count = _places.size()
	for i in _places.size():
		multimesh.set_instance_transform(i, Transform3D(Basis(Vector3.UP, _yaws[i]), _places[i]))


func _on_origin_shifted(offset: Vector3) -> void:
	for i in _places.size():
		_places[i] -= offset
	_redraw()
