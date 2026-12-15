class_name FindShapes
extends RefCounted
## The looks of finds ([FindKind.Shape]), built from a few primitive meshes lying on the
## ground at the origin of a node, [member FindKind.size] long, in the kind's main and accent
## materials. Low-poly on purpose, to sit with the nature kit.

static var _glint_texture: GradientTexture2D


## Builds the look of [param kind] under [param root]; [param looks] is [main, accent].
static func build(root: Node3D, kind: FindKind, looks: Array, rng: RandomNumberGenerator) -> void:
	var s := kind.size
	var main: Material = looks[0]
	var accent: Material = looks[1]
	match kind.shape:
		FindKind.Shape.FEATHER:
			var tilt := rng.randf_range(0.05, 0.2)
			var vane := _add(root, _ball(0.5, 1.0), main, Vector3(0, 0.02, 0), Vector3(tilt, 0, 0))
			vane.scale = Vector3(s * 0.24, 0.015, s)  # a flat, pointed oval
			_add(
				root,
				_rod(0.006, s * 1.1),
				accent,
				Vector3(0, 0.03, 0),
				Vector3(PI / 2 + tilt, 0, 0)
			)
		FindKind.Shape.SHELL:
			_add(root, _ball(s * 0.5, s * 0.55), main, Vector3(0, s * 0.1, 0))
			_add(root, _ball(s * 0.2, s * 0.2), accent, Vector3(s * 0.12, s * 0.3, 0))
		FindKind.Shape.CONE:
			_add(root, _ball(s * 0.3, s), main, Vector3(0, s * 0.25, 0), Vector3(0, 0, PI / 2))
			_add(
				root,
				_ball(s * 0.18, s * 0.5),
				accent,
				Vector3(s * 0.3, s * 0.25, 0),
				Vector3(0, 0, PI / 2)
			)
		FindKind.Shape.FLOWER:
			var stem := StandardMaterial3D.new()
			stem.albedo_color = Color(0.3, 0.5, 0.22)
			_add(root, _rod(0.008, s), stem, Vector3(0, s * 0.5, 0))
			for i in 3:
				var at := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * s * 0.12
				_add(
					root, _ball(s * 0.24, s * 0.16), main, at + Vector3(0, s * (0.85 + 0.1 * i), 0)
				)
			_add(root, _ball(s * 0.06, s * 0.06), accent, Vector3(0, s * 1.08, 0))
		FindKind.Shape.ANTLER:
			_add(root, _rod(s * 0.035, s), main, Vector3(0, s * 0.04, 0), Vector3(0, 0, PI / 2))
			for i in 3:
				var x := (float(i) - 0.6) * s * 0.3
				var tine := Vector3(rng.randf_range(-0.3, 0.3), 0, 0.6 + rng.randf_range(-0.2, 0.2))
				_add(root, _rod(s * 0.022, s * 0.35), accent, Vector3(x, s * 0.15, 0), tine)
		FindKind.Shape.FOSSIL:
			_add(root, _disc(s * 0.5, s * 0.16), main, Vector3(0, s * 0.06, 0))
			var coil := TorusMesh.new()
			coil.inner_radius = s * 0.18
			coil.outer_radius = s * 0.34
			coil.rings = 12
			coil.ring_segments = 6
			_add(root, coil, accent, Vector3(0, s * 0.15, 0))
		FindKind.Shape.CRYSTAL:
			for i in 3:
				var point := CylinderMesh.new()
				point.top_radius = 0.0
				point.bottom_radius = s * rng.randf_range(0.14, 0.22)
				point.height = s * rng.randf_range(0.7, 1.1)
				point.radial_segments = 6
				point.rings = 1
				var lean := Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.5, 0.5))
				_add(
					root, point, main if i > 0 else accent, Vector3(0, point.height * 0.4, 0), lean
				)
		FindKind.Shape.PEBBLE:
			_add(root, _ball(s * 0.5, s * 0.42), main, Vector3(0, s * 0.15, 0))
			var band := TorusMesh.new()
			band.inner_radius = s * 0.36
			band.outer_radius = s * 0.4
			band.rings = 12
			band.ring_segments = 4
			_add(root, band, accent, Vector3(0, s * 0.17, 0), Vector3(0.3, 0, 0))
		FindKind.Shape.ROSE:
			for i in 5:
				var tilt := Vector3(
					rng.randf_range(-0.9, 0.9), rng.randf() * TAU, rng.randf_range(-0.9, 0.9)
				)
				var at := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * s * 0.12
				_add(
					root,
					_disc(s * 0.32, 0.012),
					main if i % 2 == 0 else accent,
					at + Vector3(0, s * 0.3, 0),
					tilt
				)
		FindKind.Shape.CLOVER:
			var stalk := _add(root, _rod(0.006, s * 0.6), main, Vector3(0, s * 0.03, s * 0.3))
			stalk.rotation = Vector3(PI / 2, 0, 0)
			for i in 4:
				var leaf_at := Vector3.FORWARD.rotated(Vector3.UP, i * PI / 2 + PI / 4) * s * 0.17
				var leaf := _add(root, _ball(0.5, 1.0), main, leaf_at + Vector3(0, s * 0.05, 0))
				leaf.scale = Vector3(s * 0.26, 0.012, s * 0.26)
			_add(root, _ball(s * 0.05, s * 0.05), accent, Vector3(0, s * 0.07, 0))
		FindKind.Shape.QUILL:
			_add(
				root, _rod(0.007, s * 0.5), main, Vector3(0, 0.01, s * 0.25), Vector3(PI / 2, 0, 0)
			)
			_add(
				root,
				_rod(0.007, s * 0.5),
				accent,
				Vector3(0, 0.01, -s * 0.25),
				Vector3(PI / 2, 0, 0)
			)


## A matte material of [param colour], a little bright so a find reads in the grass.
static func material(colour: Color) -> StandardMaterial3D:
	var look := StandardMaterial3D.new()
	look.albedo_color = colour
	look.roughness = 0.8
	look.emission_enabled = true
	look.emission = colour
	look.emission_energy_multiplier = 0.15
	return look


## A soft round spot: white in the middle, fading out (the glint).
static func glint_texture() -> GradientTexture2D:
	if _glint_texture == null:
		var fade := Gradient.new()
		fade.set_color(0, Color(1, 1, 1, 1))
		fade.set_color(1, Color(1, 1, 1, 0))
		_glint_texture = GradientTexture2D.new()
		_glint_texture.gradient = fade
		_glint_texture.fill = GradientTexture2D.FILL_RADIAL
		_glint_texture.fill_from = Vector2(0.5, 0.5)
		_glint_texture.fill_to = Vector2(1.0, 0.5)
		_glint_texture.width = 32
		_glint_texture.height = 32
	return _glint_texture


static func _add(
	root: Node3D, mesh: Mesh, look: Material, at: Vector3, turn: Vector3 = Vector3.ZERO
) -> MeshInstance3D:
	var shown := MeshInstance3D.new()
	shown.name = "Part%d" % root.get_child_count()
	shown.mesh = mesh
	shown.material_override = look
	shown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shown.position = at
	shown.rotation = turn
	root.add_child(shown)
	return shown


static func _box(size: Vector3) -> BoxMesh:
	var box := BoxMesh.new()
	box.size = size
	return box


static func _rod(radius: float, length: float) -> CylinderMesh:
	var rod := CylinderMesh.new()
	rod.top_radius = radius
	rod.bottom_radius = radius
	rod.height = length
	rod.radial_segments = 5
	rod.rings = 1
	return rod


static func _ball(radius: float, height: float) -> SphereMesh:
	var ball := SphereMesh.new()
	ball.radius = radius
	ball.height = height
	ball.radial_segments = 8
	ball.rings = 4
	return ball


static func _disc(radius: float, height: float) -> CylinderMesh:
	var disc := _rod(radius, height)
	disc.radial_segments = 10
	return disc
