class_name FindSettings
extends Resource
## Where finds lie and when they show ([FindPlan], [FindDirector], Phase 21). Values live in
## [code]data/world/finds.tres[/code].

## Side of a find cell (m) and the chance it holds one.
@export_range(10.0, 500.0, 1.0, "suffix:m") var cell_size: float = 50.0
@export_range(0.0, 1.0, 0.01) var chance: float = 0.4
## A spot is "at the water's edge" when its ground is between these heights above the water
## (m); no find lies lower than the first.
@export var shore_band: Vector2 = Vector2(0.15, 2.0)
## Finds are built within this distance of the fox (m) and freed beyond the second.
@export_range(10.0, 300.0, 1.0, "suffix:m") var build_radius: float = 70.0
@export_range(10.0, 400.0, 1.0, "suffix:m") var free_radius: float = 85.0
## Seconds between looks.
@export_range(0.1, 5.0, 0.1, "suffix:s") var interval: float = 0.5
## Reach of a find for the fox's nose (m) and how long picking it up takes (s).
@export_range(0.1, 3.0, 0.05, "suffix:m") var reach: float = 0.6
@export_range(0.1, 5.0, 0.05, "suffix:s") var pick_seconds: float = 0.8
## Finds are drawn this many times their [member FindKind.size], to read at the camera's
## distance.
@export_range(0.5, 5.0, 0.05) var look_scale: float = 2.2
@export_group("When")
## Dawn and night, in minutes after midnight (night wraps past midnight).
@export var dawn: Vector2 = Vector2(300.0, 480.0)
@export var night: Vector2 = Vector2(1260.0, 300.0)
## After rain: the ground at least this wet ([member Weather.wetness]).
@export_range(0.0, 1.0, 0.01) var wet_ground: float = 0.3
@export_group("Glint")
## A soft glint over each find, pulsing this many times a second, at most this opaque.
@export_range(0.05, 5.0, 0.05, "suffix:Hz") var glint_rate: float = 0.6
@export_range(0.0, 1.0, 0.01) var glint_alpha: float = 0.55
@export_group("")
## Every kind of find.
@export var kinds: Array[FindKind] = []


## The kinds that lie in biome [param biome_id].
func kinds_for(biome_id: StringName) -> Array[FindKind]:
	var out: Array[FindKind] = []
	for kind in kinds:
		if kind.biomes.has(biome_id):
			out.append(kind)
	return out


## The kind [param id], or null.
func find_kind(id: StringName) -> FindKind:
	for kind in kinds:
		if kind.id == id:
			return kind
	return null


## Whether [param kind] shows at [param minutes] after midnight with the ground
## [param wetness] wet.
func shows(kind: FindKind, minutes: float, wetness: float) -> bool:
	match kind.when:
		FindKind.When.DAWN:
			return _within(minutes, dawn)
		FindKind.When.NIGHT:
			return _within(minutes, night)
		FindKind.When.AFTER_RAIN:
			return wetness >= wet_ground
	return true


## Problems with these values ([code][][/code] when fine).
func validate() -> PackedStringArray:
	var out := PackedStringArray()
	if free_radius < build_radius:
		out.append("free_radius must not be smaller than build_radius")
	var ids: Dictionary[StringName, bool] = {}
	for kind in kinds:
		out.append_array(kind.validate())
		if ids.has(kind.id):
			out.append("kind %s is listed twice" % kind.id)
		ids[kind.id] = true
	return out


static func _within(minutes: float, span: Vector2) -> bool:
	var t := fposmod(minutes, 1440.0)
	if span.x <= span.y:
		return t >= span.x and t < span.y
	return t >= span.x or t < span.y
