class_name DenHome
extends RefCounted
## The fox's home (Phase 21): the one den site chosen, by key and absolute position (so the
## compass and the map need no plan lookup and floating-origin shifts do not matter). Saved
## in [member SaveData.den].

## Key of the den site ([method DenSite.key]), or empty while the fox has no home.
var key: String = ""
## Where the den is (absolute).
var at: Vector3 = Vector3.ZERO


## Whether the fox has a home.
func has_home() -> bool:
	return not key.is_empty()


## Whether [param site_key] is the home.
func is_home(site_key: String) -> bool:
	return has_home() and key == site_key


## Makes the site [param site_key] at [param where] (absolute) the home, in place of any other.
## Returns whether it moved from another den (false for the first home or the same one).
func choose(site_key: String, where: Vector3) -> bool:
	var moved := has_home() and key != site_key
	key = site_key
	at = where
	return moved


## No home any more (a new game).
func clear() -> void:
	key = ""
	at = Vector3.ZERO


## Plain, JSON-friendly copy (empty without a home).
func to_dict() -> Dictionary:
	if not has_home():
		return {}
	return {"key": key, "at": [at.x, at.y, at.z]}


## Restores from [method to_dict]; anything malformed leaves no home.
func from_dict(data: Dictionary) -> void:
	clear()
	var where: Variant = data.get("at")
	var site_key: Variant = data.get("key")
	if not site_key is String or (site_key as String).is_empty():
		return
	if not where is Array or (where as Array).size() != 3:
		return
	var point: Array = where
	for value: Variant in point:
		if not (value is float or value is int):
			return
	key = site_key
	at = Vector3(float(point[0]), float(point[1]), float(point[2]))
