class_name LandmarkHints
extends RefCounted
## Landmarks hinted at before they are found (Phase 21): for each, its kind, true centre and
## the radius of the circle drawn round it on the map, which only ever shrinks. Kept in the
## [AnimalJournal] ([member AnimalJournal.hints]) and saved with it.

## What [method hint] did.
enum Hint { NONE, NEW, NARROWED }

var _hints: Dictionary[String, Dictionary] = {}


## Records a hint at the landmark [param key] of kind [param kind_id] whose true centre is
## [param absolute]: a circle of [param radius] round it. A new hint is [constant Hint.NEW]; a
## smaller circle for one already hinted narrows it ([constant Hint.NARROWED]); a wider one
## changes nothing ([constant Hint.NONE]). The caller skips landmarks already found.
func hint(
	key: String, kind_id: StringName, absolute: Vector3, radius: float, game_minutes: float
) -> Hint:
	if _hints.has(key):
		if radius >= float(_hints[key].radius):
			return Hint.NONE
		_hints[key].radius = radius
		return Hint.NARROWED
	_hints[key] = {
		"minutes": game_minutes,
		"kind": String(kind_id),
		"x": absolute.x,
		"z": absolute.z,
		"radius": radius,
	}
	return Hint.NEW


## Whether the landmark [param key] has been hinted at.
func has(key: String) -> bool:
	return _hints.has(key)


## The radius of the hint circle of [param key] (INF when not hinted).
func radius_of(key: String) -> float:
	return float(_hints[key].radius) if _hints.has(key) else INF


## The hints of landmarks not found in [param journal]: [code]{key, kind: StringName,
## centre: Vector2, radius: float}[/code], where [code]centre[/code] is the circle's (absolute
## x, z), shifted from the true spot so the circle does not give it away ([method circle_centre]).
func open(journal: AnimalJournal) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for key: String in _hints:
		if journal != null and journal.has_landmark(key):
			continue
		var record := _hints[key]
		var radius := float(record.radius)
		(
			out
			. append(
				{
					"key": key,
					"kind": StringName(record.kind),
					"centre": circle_centre(key, Vector2(record.x, record.z), radius),
					"radius": radius,
				}
			)
		)
	return out


## The true spot (absolute x, z) of the nearest landmark hinted at and not found in
## [param journal], at most [param within] metres from [param at]; [constant Vector2.INF] if none.
func nearest(journal: AnimalJournal, at: Vector2, within: float) -> Vector2:
	var best := Vector2.INF
	var best_distance := within
	for key: String in _hints:
		if journal != null and journal.has_landmark(key):
			continue
		var spot := Vector2(_hints[key].x, _hints[key].z)
		var distance := spot.distance_to(at)
		if distance <= best_distance:
			best_distance = distance
			best = spot
	return best


## Where a hint circle of [param radius] round the true spot [param at] is drawn: half its
## radius away, in a direction fixed per [param key], so the spot is inside but not its middle.
static func circle_centre(key: String, at: Vector2, radius: float) -> Vector2:
	var angle := float(hash(key) % 3600) / 3600.0 * TAU
	return at + Vector2.from_angle(angle) * radius * 0.5


## Forgets every hint.
func clear() -> void:
	_hints.clear()


## Plain, JSON-friendly copy.
func to_dict() -> Dictionary:
	var out := {}
	for key: String in _hints:
		out[key] = _hints[key].duplicate()
	return out


## Replaces the hints with [param data] (from [method to_dict]; bad values are skipped).
func from_dict(data: Dictionary) -> void:
	clear()
	for key: String in data:
		var record: Dictionary = data[key] if data[key] is Dictionary else {}
		var radius := float(record.get("radius", 0.0))
		if radius <= 0.0:
			continue
		_hints[key] = {
			"minutes": float(record.get("minutes", 0.0)),
			"kind": str(record.get("kind", "")),
			"x": float(record.get("x", 0.0)),
			"z": float(record.get("z", 0.0)),
			"radius": radius,
		}
