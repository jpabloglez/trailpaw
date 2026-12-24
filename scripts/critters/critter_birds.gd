class_name CritterBirds
extends CritterCore
## The birds of the critter layer, between [CritterCore] and [CritterSystem]: how waders (herons)
## fly off, and the whole life of fishers (the kingfisher, Phase 22). A fisher has two perches,
## branches standing in the shallows ([KingfisherPerches]). From one it watches the water, now
## and then plunges in for a fish and flies back; scared, it flies to the other.
## [br][br]
## Budget: a fisher's decision takes ≤ 6 height samples; finding its second perch ≤ 36 sites
## (≤ 17 samples each, mostly 1), once when its chunk loads.

var _perches: KingfisherPerches


## The kingfishers' perches (null without kingfishers).
func perches() -> KingfisherPerches:
	return _perches


## Whether critter [param i] is a bird in flight (not just wading a step away).
func is_flying(i: int) -> bool:
	var kind := kinds[_kind[i]]
	if _t[i] >= 1.0:
		return false
	if kind.behaviour == &"fisher":
		return true
	return (
		kind.behaviour == &"wader"
		and _state[i] == State.FLEE
		and _hop_height[i] >= kind.flee_hop.y * 0.5
	)


## The wings of a winged [param behaviour]: folded or beating ([code]shaders/bird.gdshader[/code]),
## the kingfisher's small and quick, the heron's long and slow.
static func wing_material(behaviour: StringName) -> ShaderMaterial:
	var small := behaviour == &"fisher"
	var wings := ShaderMaterial.new()
	wings.shader = preload("res://shaders/bird.gdshader")
	wings.set_shader_parameter(&"flap_rate", 26.0 if small else 7.0)
	wings.set_shader_parameter(&"flap_angle", 0.9 if small else 0.8)
	wings.set_shader_parameter(&"tuck", 0.12 if small else 0.05)
	wings.set_shader_parameter(&"shoulder", Vector2(0.03, 0.11) if small else Vector2(0.07, 0.7))
	return wings


func _add_perch_view() -> void:
	_perches = KingfisherPerches.new()
	_perches.name = "Perches"
	add_child(_perches)


# Puts up the perches of fisher [param i], just spawned in chunk [param coord]: one under it and
# one about [member CritterKind.flee_hop] x metres away. Without room for the second it does not
# live here.
func _give_perches(i: int, coord: Vector2i) -> void:
	var kind := kinds[_kind[i]]
	var first := _home[i]
	var turn := float(absi(hash(coord)) % 628) / 100.0
	for reach: float in [1.0, 0.7, 1.4]:
		for d in 12:
			var direction := Vector3.FORWARD.rotated(Vector3.UP, turn + d * TAU / 12.0)
			var second := first + direction * kind.flee_hop.x * reach
			if not _perch_site(second, kind):
				continue
			_perches.add(coord, first, turn)
			_perches.add(coord, second, turn + 2.0)
			return
	_remove(i)


# A fisher's tick: in the water for a moment, then back to its perch; perched, it flies to the
# other one when scared, else between waits it plunges for a fish or turns to look elsewhere.
func _fisher_tick(i: int, kind: CritterKind, distance: float, threat: Vector3) -> void:
	if _t[i] < 1.0 or _fisher_lands(i, kind):
		return
	if _scared(kind, distance) and _to_other_perch(i, kind, threat):
		return
	if _timer[i] > 0.0:
		return
	_timer[i] = _rng.randf_range(kind.idle_seconds.x, kind.idle_seconds.y)
	if _rng.randf() < 0.3:
		_yaw[i] = _rng.randf() * TAU
		return
	for attempt in 6:
		var way := Vector3.FORWARD.rotated(Vector3.UP, _rng.randf() * TAU)
		var spot := _home[i] + way * _rng.randf_range(0.5, 1.0) * kind.graze_hop.x
		spot.y = GameState.water_level
		if _deep(spot, kind):
			_wing(i, spot, kind.graze_hop, State.DIVE)
			return


# What a fisher does at the end of a flight, and under the water; false when it is perched.
func _fisher_lands(i: int, kind: CritterKind) -> bool:
	match _state[i]:
		State.IDLE:
			return false
		State.DIVE:
			_plop_at(_to[i])
			_state[i] = State.UNDER
			_timer[i] = _rng.randf_range(kind.dive_seconds.x, kind.dive_seconds.y)
		State.UNDER:
			if _timer[i] <= 0.0:
				_wing(i, _home[i], kind.graze_hop, State.HOP)
		_:  # back on its perch
			_state[i] = State.IDLE
			_timer[i] = _rng.randf_range(kind.idle_seconds.x, kind.idle_seconds.y)
	return true


# Flies to the perch of its chunk farthest from [param threat]; false when it is on it already.
func _to_other_perch(i: int, kind: CritterKind, threat: Vector3) -> bool:
	var best := _home[i]
	for perch in _perches.of(_chunk[i]):
		if perch.distance_squared_to(threat) > best.distance_squared_to(threat) + 1.0:
			best = perch
	if best == _home[i]:
		return false
	_home[i] = best
	_wing(i, best, kind.flee_hop, State.FLEE)
	return true


# Starts a flight to [param to]: [param flight] is its reach (unused), rise (m) and seconds.
func _wing(i: int, to: Vector3, flight: Vector3, state: int) -> void:
	var from := _to[i]
	_from[i] = from
	_to[i] = to
	_t[i] = 0.0
	_hop_seconds[i] = flight.z
	_hop_height[i] = flight.y
	_yaw[i] = atan2(-(to.x - from.x), -(to.z - from.z))
	_state[i] = state


# Flies off to shallow water about [member CritterKind.flee_hop] [code]x[/code] metres away,
# preferring directions away from [param threat], with a splash as it takes off; when none is
# found it wades a step away instead. ≤ 48 height samples, only when scared.
func _fly(i: int, kind: CritterKind, threat: Vector3) -> void:
	var from := _to[i]
	var away := Vector3(from.x - threat.x, 0.0, from.z - threat.z)
	if away.length_squared() < 1e-6:
		away = Vector3(sin(_yaw[i]), 0.0, cos(_yaw[i]))
	away = away.normalized()
	for turn: float in DIVE_TURNS:
		var direction := away.rotated(Vector3.UP, turn)
		for reach: float in [1.0, 0.7, 1.4, 0.5]:
			if _hop(i, from, from + direction * kind.flee_hop.x * reach, kind.flee_hop, kind):
				_splash(from)
				return
	var step := away * kind.graze_hop.x
	if not _hop(i, from, from + step, kind.graze_hop, kind):
		_t[i] = 1.0
