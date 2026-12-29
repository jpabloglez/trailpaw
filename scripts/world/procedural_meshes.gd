class_name ProceduralMeshes
extends RefCounted
## Low-poly meshes built in code where the CC0 packs have nothing suitable: a round berry bush,
## a prickly pear, berry clusters, fallen fruit and tufts of reeds or dry grass. Each stands on
## its origin and is about 1 m across (scaled per instance).

## Known shapes (see [member VegetationType.procedural_shape]).
const SHAPES: Array[StringName] = [
	&"bush",
	&"berry_cluster",
	&"fruit",
	&"reeds",
	&"cattails",
	&"water_lily",
	&"water_lily_flower",
	&"dry_grass",
	&"prickly_pear",
]
## Shapes whose colours are in the vertex colours (the foliage material multiplies them in).
const COLOURED: Array[StringName] = [
	&"cattails",
	&"water_lily",
	&"water_lily_flower",
	&"prickly_pear",
]
## Outer pads of the prickly pear, evenly spaced around it: its fruit sits on their tops
## ([member VegetationDrop.slots]).
const PRICKLY_PEAR_PADS: int = 6


## Mesh for [param shape] (no material).
static func build(shape: StringName) -> ArrayMesh:
	match shape:
		&"reeds":
			return _tuft(9, Vector2(0.8, 1.3), 0.035, 0.22, Color.WHITE, false)
		&"cattails":
			return _tuft(6, Vector2(0.9, 1.4), 0.03, 0.16, Color(0.42, 0.55, 0.3), true)
		&"dry_grass":  # a knee-high tuft of the savanna (tinted golden by its type)
			return _tuft(8, Vector2(0.45, 0.8), 0.03, 0.2, Color.WHITE, false)
		&"water_lily":
			return _lily_pad(false)
		&"water_lily_flower":
			return _lily_pad(true)
		&"prickly_pear":
			return _prickly_pear()
		&"bush":
			return spheres(
				[
					Vector4(0.0, 0.38, 0.0, 0.44),
					Vector4(0.24, 0.26, 0.1, 0.3),
					Vector4(-0.22, 0.25, 0.15, 0.3),
					Vector4(0.03, 0.25, -0.24, 0.3),
				],
				Vector3(1.0, 0.85, 1.0),
				7,
				5
			)
		&"berry_cluster":
			return spheres(
				[
					Vector4(0.0, 0.3, 0.0, 0.3),
					Vector4(0.28, 0.24, 0.12, 0.24),
					Vector4(-0.24, 0.26, 0.18, 0.25),
					Vector4(0.05, 0.25, -0.28, 0.24),
					Vector4(-0.1, 0.62, 0.02, 0.22),
				],
				Vector3.ONE,
				6,
				4
			)
	return spheres([Vector4(0.0, 0.46, 0.0, 0.5)], Vector3(1.0, 0.9, 1.0), 8, 4)


## A beaver lodge (Phase 19): a dome of sticks and mud ≈ 3 m across and 1.3 m high, standing
## on its origin (set on the waterline, its foot under the water). Vertex coloured.
static func lodge() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x10D6E
	var sticks: Array = []
	var mud := Color(0.3, 0.22, 0.15)
	sticks.append([Vector3(0, 0.35, 0), Vector3(1.35, 0.85, 1.35), Basis.IDENTITY, mud])
	for i in 64:
		var around := rng.randf() * TAU
		var up := rng.randf_range(0.0, 1.25)  # from the foot to near the top of the dome
		var reach := 1.4 * cos(up)
		var at := Vector3(cos(around) * reach, 0.35 + 0.85 * sin(up), sin(around) * reach)
		var along := Vector3(-sin(around), 0.0, cos(around)).rotated(
			at.normalized(), rng.randf_range(-1.2, 1.2)
		)
		var basis := Basis.looking_at(along, Vector3.UP if absf(along.y) < 0.95 else Vector3.RIGHT)
		var shade := rng.randf_range(0.75, 1.15)
		var colour := Color(0.42 * shade, 0.31 * shade, 0.2 * shade)
		sticks.append([at, Vector3(0.035, 0.035, rng.randf_range(0.5, 0.9)), basis, colour])
	return turned_ellipsoids(sticks, 6, 3)


## A prickly pear (Phase 24): a few upright pads in the middle and a ring of
## [constant PRICKLY_PEAR_PADS] leaning out, their tops ≈ 0.38 m from the centre and 0.6 m up.
static func _prickly_pear() -> ArrayMesh:
	var old := Color(0.36, 0.47, 0.3)
	var young := Color(0.46, 0.6, 0.36)
	var parts: Array = []
	for i in 3:
		var turned := Basis(Vector3.UP, i * PI / 3.0)
		parts.append([Vector3(0.0, 0.34, 0.0), Vector3(0.22, 0.34, 0.06), turned, old])
	for i in PRICKLY_PEAR_PADS:
		var angle := i * TAU / PRICKLY_PEAR_PADS
		var out := Vector3(cos(angle), 0.0, sin(angle))
		var along := Vector3(-sin(angle), 0.0, cos(angle))
		var up := Vector3.UP.rotated(-along, deg_to_rad(25.0))
		var pad := Basis(along, up, along.cross(up))
		parts.append([out * 0.29 + Vector3.UP * 0.4, Vector3(0.15, 0.23, 0.045), pad, young])
	return turned_ellipsoids(parts, 8, 5)


## A kingfisher's perch (Phase 22): a bare branch, its top at the origin
## ([constant CritterCore.PERCH_HEIGHT] above the water) and its foot 2.1 m below, with a side
## twig to sit on. No material.
static func perch() -> ArrayMesh:
	var bark := Color(0.4, 0.32, 0.24)
	var pale := Color(0.55, 0.46, 0.36)
	return ellipsoids(
		[
			[Vector3(0, -1.0, 0), Vector3(0.05, 1.12, 0.05), bark],
			[Vector3(0.12, -0.02, 0), Vector3(0.3, 0.022, 0.022), pale],
			[Vector3(-0.1, -0.45, 0.05), Vector3(0.16, 0.018, 0.02), bark],
		]
	)


## A stick carried in a beaver's teeth (Phase 19): ≈ 0.7 m long along X, no material.
static func stick() -> ArrayMesh:
	return turned_ellipsoids(
		[
			[Vector3.ZERO, Vector3(0.35, 0.02, 0.02), Basis.IDENTITY, Color(0.45, 0.33, 0.2)],
			[
				Vector3(0.12, 0.03, 0.0),
				Vector3(0.05, 0.03, 0.03),
				Basis.IDENTITY,
				Color(0.3, 0.45, 0.22)
			],
		],
		6,
		3
	)


## Like [method ellipsoids], each part also turned: [code][centre, radii, basis, colour][/code].
static func turned_ellipsoids(parts: Array, radial_segments: int = 7, rings: int = 5) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radial_segments = radial_segments
	sphere.rings = rings
	var source := sphere.get_mesh_arrays()
	var unit_vertices: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	var unit_indices: PackedInt32Array = source[Mesh.ARRAY_INDEX]
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part: Array in parts:
		var centre: Vector3 = part[0]
		var radii: Vector3 = part[1]
		var basis: Basis = part[2]
		tool.set_color(part[3])
		for index in unit_indices:
			tool.add_vertex(centre + basis * (unit_vertices[index] * 2.0 * radii))
	tool.generate_normals()
	return tool.commit()


## A rare island flower (Phase 19): a slender stem with a star of five petals round a pale heart,
## ≈ 0.3 m tall. The petals are white in the vertex colours (the instance colour tints them);
## stem and heart keep their own colours under it.
static func rare_flower() -> ArrayMesh:
	var parts: Array = [
		[Vector3(0.0, 0.13, 0.0), Vector3(0.02, 0.13, 0.02), Color(0.3, 0.5, 0.25)],
		[Vector3(0.0, 0.27, 0.0), Vector3(0.045, 0.035, 0.045), Color(1.0, 0.95, 0.7)],
	]
	for i in 5:
		var out := Vector3.FORWARD.rotated(Vector3.UP, i * TAU / 5.0)
		parts.append([out * 0.09 + Vector3.UP * 0.26, Vector3(0.075, 0.02, 0.075), Color.WHITE])
	return ellipsoids(parts, 6, 3)


## One surface made of spheres (centre xyz, radius w), each scaled by [param squash], with flat
## faces (low-poly look).
static func spheres(
	parts: Array[Vector4], squash: Vector3, radial_segments: int, rings: int
) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radial_segments = radial_segments
	sphere.rings = rings
	var source := sphere.get_mesh_arrays()
	var unit_vertices: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	var unit_indices: PackedInt32Array = source[Mesh.ARRAY_INDEX]
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part in parts:
		var centre := Vector3(part.x, part.y, part.z)
		for index in unit_indices:
			# SphereMesh vertices have radius 0.5.
			tool.add_vertex(centre + unit_vertices[index] * 2.0 * part.w * squash)
	tool.generate_normals()  # unindexed: flat shading
	return tool.commit()


## One vertex-coloured surface of ellipsoids, flat shaded (low-poly critters). Each part is
## [code][centre: Vector3, radii: Vector3, colour: Color][/code].
static func ellipsoids(parts: Array, radial_segments: int = 7, rings: int = 5) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radial_segments = radial_segments
	sphere.rings = rings
	var source := sphere.get_mesh_arrays()
	var unit_vertices: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	var unit_indices: PackedInt32Array = source[Mesh.ARRAY_INDEX]
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part: Array in parts:
		var centre: Vector3 = part[0]
		var radii: Vector3 = part[1]
		tool.set_color(part[2])
		for index in unit_indices:
			tool.add_vertex(centre + unit_vertices[index] * 2.0 * radii)  # unit radius 0.5
	tool.generate_normals()
	return tool.commit()


## Hamlet food and its places (Phase 16): [code]&"cabbage"[/code] (≈ 35 cm),
## [code]&"egg"[/code] (≈ 6 cm), [code]&"nest"[/code] (a ring of straw ≈ 50 cm) and
## [code]&"soil"[/code] (a dug bed ≈ 4 × 2.6 m), standing on their origin.
static func hamlet_food(shape: StringName) -> ArrayMesh:
	match shape:
		&"cabbage":
			var outer := Color(0.35, 0.55, 0.25)
			var inner := Color(0.62, 0.78, 0.42)
			return ellipsoids(
				[
					[Vector3(0, 0.1, 0), Vector3(0.17, 0.1, 0.17), outer],
					[Vector3(0.05, 0.13, 0.04), Vector3(0.12, 0.08, 0.12), outer],
					[Vector3(0, 0.15, 0), Vector3(0.1, 0.09, 0.1), inner],
				]
			)
		&"egg":
			return ellipsoids(
				[[Vector3(0, 0.03, 0), Vector3(0.022, 0.03, 0.022), Color(0.97, 0.94, 0.86)]], 6, 4
			)
		&"nest":
			var straw := Color(0.78, 0.66, 0.38)
			var parts := []
			for n in 8:
				var a := n * TAU / 8.0
				parts.append(
					[Vector3(cos(a) * 0.17, 0.04, sin(a) * 0.17), Vector3(0.1, 0.045, 0.1), straw]
				)
			parts.append([Vector3(0, 0.015, 0), Vector3(0.18, 0.015, 0.18), straw.darkened(0.15)])
			return ellipsoids(parts, 6, 3)
	return ellipsoids(
		[[Vector3(0, 0.0, 0), Vector3(2.0, 0.04, 1.3), Color(0.36, 0.25, 0.16)]], 8, 3
	)


# A tuft of [param count] slender blades (thin vertical triangles leaning outwards), heights
# in [param heights] (m); with [param heads], a few stems carry a brown cattail head.
# Deterministic: angles and lengths come from the blade index.
static func _tuft(
	count: int, heights: Vector2, width: float, lean: float, colour: Color, heads: bool
) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_color(colour)
	for i in count:
		var angle := float(i) * 2.399963  # golden angle: an even spread
		var out := Vector3(cos(angle), 0.0, sin(angle))
		var side := Vector3(-out.z, 0.0, out.x) * width
		var height := lerpf(heights.x, heights.y, fmod(float(i) * 0.618034, 1.0))
		var base := out * 0.03
		var tip := out * lean * height + Vector3.UP * height
		tool.add_vertex(base - side)
		tool.add_vertex(base + side)
		tool.add_vertex(tip)
	if heads:
		var head := Color(0.4, 0.27, 0.16)
		for i in 3:
			var angle := float(i) * 2.1 + 0.4
			var out := Vector3(cos(angle), 0.0, sin(angle)) * 0.05
			var top := heights.y * (0.92 - 0.08 * i)
			tool.set_color(colour)
			tool.add_vertex(out + Vector3(-0.008, 0.0, 0.0))
			tool.add_vertex(out + Vector3(0.008, 0.0, 0.0))
			tool.add_vertex(out + Vector3(0.0, top, 0.0))
			tool.set_color(head)
			var sphere := SphereMesh.new()
			sphere.radial_segments = 5
			sphere.rings = 3
			var source := sphere.get_mesh_arrays()
			var unit: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
			for index: int in source[Mesh.ARRAY_INDEX]:
				tool.add_vertex(
					(
						out
						+ Vector3(0.0, top - 0.12, 0.0)
						+ unit[index] * 2.0 * Vector3(0.02, 0.07, 0.02)
					)
				)
	tool.generate_normals()
	return tool.commit()


# A floating lily pad (a flat disc with a notch, ≈ 0.5 m), optionally with a flower.
static func _lily_pad(flower: bool) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_color(Color(0.28, 0.5, 0.24))
	var steps := 14
	var notch := 0.5  # radians left open
	for i in steps:
		var a0 := notch * 0.5 + (TAU - notch) * float(i) / steps
		var a1 := notch * 0.5 + (TAU - notch) * float(i + 1) / steps
		tool.add_vertex(Vector3(0.0, 0.012, 0.0))
		tool.add_vertex(Vector3(cos(a1), 0.0, sin(a1)) * 0.25 + Vector3.UP * 0.012)
		tool.add_vertex(Vector3(cos(a0), 0.0, sin(a0)) * 0.25 + Vector3.UP * 0.012)
	if flower:
		var petal := Color(0.98, 0.88, 0.92)
		for i in 6:
			var angle := float(i) * TAU / 6.0
			var out := Vector3(cos(angle), 0.0, sin(angle))
			var side := Vector3(-out.z, 0.0, out.x) * 0.025
			tool.set_color(petal)
			tool.add_vertex(Vector3(0.0, 0.03, 0.0) - side)
			tool.add_vertex(Vector3(0.0, 0.03, 0.0) + side)
			tool.add_vertex(out * 0.07 + Vector3.UP * 0.07)
		tool.set_color(Color(0.98, 0.82, 0.3))
		tool.add_vertex(Vector3(-0.015, 0.05, 0.0))
		tool.add_vertex(Vector3(0.015, 0.05, 0.0))
		tool.add_vertex(Vector3(0.0, 0.065, 0.015))
	tool.generate_normals()
	return tool.commit()
