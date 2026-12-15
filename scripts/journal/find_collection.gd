class_name FindCollection
extends RefCounted
## The finds the fox has picked up (Phase 21): how many of each kind, when the first was, and
## which spots are picked (they stay empty). Kept in [member AnimalJournal.finds] and saved with
## it ([method to_dict] / [method from_dict]).

var _kinds: Dictionary[StringName, Dictionary] = {}  # id → {count, minutes}
var _picked: Dictionary[String, bool] = {}  # find keys


## Records the find [param key] of kind [param kind_id] picked up at game minute
## [param minutes]. Returns whether it was the first of its kind; a spot picked already
## records nothing (and is not a first).
func collect(key: String, kind_id: StringName, minutes: float) -> bool:
	if _picked.has(key):
		return false
	_picked[key] = true
	if _kinds.has(kind_id):
		_kinds[kind_id].count = int(_kinds[kind_id].count) + 1
		return false
	_kinds[kind_id] = {"count": 1, "minutes": minutes}
	return true


## Whether the spot [param key] has been picked.
func is_picked(key: String) -> bool:
	return _picked.has(key)


## How many of kind [param kind_id] were picked up.
func count(kind_id: StringName) -> int:
	return int(_kinds[kind_id].count) if _kinds.has(kind_id) else 0


## How many kinds were found at least once.
func kind_count() -> int:
	return _kinds.size()


## Forgets everything.
func clear() -> void:
	_kinds.clear()
	_picked.clear()


## Plain, JSON-friendly copy.
func to_dict() -> Dictionary:
	var kinds := {}
	for id: StringName in _kinds:
		kinds[String(id)] = _kinds[id].duplicate()
	return {"kinds": kinds, "picked": _picked.keys()}


## Replaces the contents with [param data] (from [method to_dict]); bad records are skipped.
func from_dict(data: Dictionary) -> void:
	clear()
	var kinds: Variant = data.get("kinds", {})
	if kinds is Dictionary:
		for id: Variant in kinds:
			var record: Variant = kinds[id]
			if record is Dictionary and int(record.get("count", 0)) > 0:
				_kinds[StringName(str(id))] = {
					"count": int(record.count), "minutes": float(record.get("minutes", 0.0))
				}
	var picked: Variant = data.get("picked", [])
	if picked is Array:
		for key: Variant in picked:
			_picked[str(key)] = true
