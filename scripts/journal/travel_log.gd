class_name TravelLog
extends RefCounted
## The trip so far (Phase 21): distance travelled by walking, running and swimming, the
## farthest point reached from home, and which milestones already had their card. Pure: fed
## with absolute positions by [TravelTracker], saved through [method to_dict].
## [br][br]
## Only horizontal movement counts. A sample farther than [member TravelSettings.max_step] from
## the last is a jump (loading, respawn) and is skipped; one closer than
## [member TravelSettings.min_step] waits, so idle sway never adds up but slow creeping does.

## A milestone was passed: [param kind] is [constant TRAVELLED] or [constant FARTHEST],
## [param km] its distance.
signal milestone_reached(kind: StringName, km: float)

## How the player moved.
enum Mode { WALK, RUN, SWIM }

## Milestone kinds.
const TRAVELLED: StringName = &"travelled"
const FARTHEST: StringName = &"farthest"
## Save keys of the modes, in [enum Mode] order.
const MODE_KEYS: PackedStringArray = ["walk", "run", "swim"]

## Tunables.
var settings: TravelSettings
## Where the trip started (absolute x, z).
var home: Vector2 = Vector2.ZERO

var _metres := PackedFloat64Array([0.0, 0.0, 0.0])  # per Mode
var _farthest: float = 0.0
var _travelled_marks: int = 0  # milestones of each kind already announced
var _farthest_marks: int = 0
var _last: Vector2 = Vector2.ZERO
var _has_last: bool = false


func _init(travel_settings: TravelSettings, start: Vector2 = Vector2.ZERO) -> void:
	settings = travel_settings
	home = start


## Adds the move to [param at] (absolute) made in [param mode].
func step(at: Vector3, mode: Mode) -> void:
	var here := Vector2(at.x, at.z)
	if not _has_last:
		_last = here
		_has_last = true
		return
	var length := here.distance_to(_last)
	if length > settings.max_step:
		_last = here  # a jump: start again from here
		return
	if length < settings.min_step:
		return
	_last = here
	_metres[mode] += length
	_farthest = maxf(_farthest, here.distance_to(home))
	_check_milestones()


## Forgets the last position: the next sample starts a new leg (after loading or a respawn).
func break_leg() -> void:
	_has_last = false


## Metres travelled in [param mode].
func metres(mode: Mode) -> float:
	return _metres[mode]


## Metres travelled in every mode.
func total_metres() -> float:
	return _metres[Mode.WALK] + _metres[Mode.RUN] + _metres[Mode.SWIM]


## The farthest the player has been from home (m).
func farthest_metres() -> float:
	return _farthest


## The next milestone of [param kind] still to come (km).
func next_milestone(kind: StringName) -> float:
	if kind == TRAVELLED:
		return _mark(settings.travelled_km, settings.travelled_repeat_km, _travelled_marks)
	return _mark(settings.farthest_km, settings.farthest_repeat_km, _farthest_marks)


## Starts a new trip from [param start].
func clear(start: Vector2 = home) -> void:
	_metres = PackedFloat64Array([0.0, 0.0, 0.0])
	_farthest = 0.0
	_travelled_marks = 0
	_farthest_marks = 0
	home = start
	_has_last = false


## Plain, JSON-friendly copy.
func to_dict() -> Dictionary:
	var metres := {}
	for mode in MODE_KEYS.size():
		metres[MODE_KEYS[mode]] = _metres[mode]
	return {
		"metres": metres,
		"farthest": _farthest,
		"home": [home.x, home.y],
		"milestones": {String(TRAVELLED): _travelled_marks, String(FARTHEST): _farthest_marks},
	}


## Restores from [method to_dict] output; missing values start at zero.
func from_dict(data: Dictionary) -> void:
	clear(home)
	var metres: Dictionary = data.get("metres", {})
	for mode in MODE_KEYS.size():
		_metres[mode] = maxf(float(metres.get(MODE_KEYS[mode], 0.0)), 0.0)
	_farthest = maxf(float(data.get("farthest", 0.0)), 0.0)
	var start: Array = data.get("home", [])
	if start.size() == 2:
		home = Vector2(float(start[0]), float(start[1]))
	var marks: Dictionary = data.get("milestones", {})
	_travelled_marks = maxi(int(marks.get(String(TRAVELLED), 0)), 0)
	_farthest_marks = maxi(int(marks.get(String(FARTHEST), 0)), 0)


# Several milestones passed at once (an old save resumed far from home) get one card: the
# highest.
func _check_milestones() -> void:
	var passed := -1.0
	while total_metres() / 1000.0 >= next_milestone(TRAVELLED):
		passed = next_milestone(TRAVELLED)
		_travelled_marks += 1
	if passed > 0.0:
		milestone_reached.emit(TRAVELLED, passed)
	passed = -1.0
	while _farthest / 1000.0 >= next_milestone(FARTHEST):
		passed = next_milestone(FARTHEST)
		_farthest_marks += 1
	if passed > 0.0:
		milestone_reached.emit(FARTHEST, passed)


static func _mark(marks: PackedFloat32Array, repeat: float, index: int) -> float:
	if index < marks.size():
		return marks[index]
	return marks[marks.size() - 1] + repeat * (index - marks.size() + 1)
