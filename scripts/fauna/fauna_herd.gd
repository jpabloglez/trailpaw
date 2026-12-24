class_name FaunaHerd
extends RefCounted
## The animals that spawned together and live as a group: they wander around the group's
## current centre (not each around its own spawn point), drift back when they stray beyond the
## leash, and when one of them flees the others close by flee with it. Members keep the slot
## they were planned in ([FaunaPlan]), so the young find their mothers.
## [br][br]
## A trip to the water (Phase 22, [method start_drinking]): each member walks to its own spot
## along the shore and drinks; once all have (or the trip runs out of time) the herd heads back
## to where it was ([method return_point]). Points are kept absolute, so origin shifts do not
## move them.
## [br][br]
## Asleep (Phase 22), members lie in a huddle round where the centre was when the first of them
## went to bed ([method bed_spot]), the young by their mothers.
## [br][br]
## Budget: a pass over ≤ 5 members per call.

## Members still alive.
var members: Array[FaunaAgent] = []
## Members drift back beyond this distance from the centre (m).
var leash: float = 10.0
## Fleeing spreads to members within this distance (m)…
var alarm_radius: float = 15.0
## …for this long (s).
var alarm_seconds: float = 3.0

## Game day of the last look for water (one a day).
var drink_day: int = -1

var _slots: Dictionary[int, FaunaAgent] = {}
var _shore: Vector3 = Vector3.INF  # absolute, while a trip to the water is on
var _toward: Vector3 = Vector3.FORWARD  # horizontal, from the shore into the water
var _back: Vector3 = Vector3.INF  # absolute, where the herd heads back to
var _until: float = 0.0  # game minutes the trip gives up at
var _spacing: float = 1.8
var _drank: Dictionary[FaunaAgent, bool] = {}
var _bed: Vector3 = Vector3.INF  # absolute, the middle of the huddle
var _sleepers: Dictionary[FaunaAgent, bool] = {}


## Adds [param agent] (it keeps a reference to this herd), in planned [param slot] if given.
func add(agent: FaunaAgent, slot: int = -1) -> void:
	members.append(agent)
	agent.herd = self
	if slot >= 0:
		_slots[slot] = agent


## The member that spawned in [param slot], or null (never spawned, or gone).
func member_at(slot: int) -> FaunaAgent:
	var found: FaunaAgent = _slots.get(slot)
	return found if is_instance_valid(found) and members.has(found) else null


## A grown member, or null.
func any_adult() -> FaunaAgent:
	for member in members:
		if is_instance_valid(member) and not member.young:
			return member
	return null


## Removes [param agent] (when it leaves the world).
func remove(agent: FaunaAgent) -> void:
	members.erase(agent)
	_sleepers.erase(agent)
	var slot: Variant = _slots.find_key(agent)
	if slot != null:
		_slots.erase(slot)  # (asked for while the rest of the herd still spawns)


## Live members.
func size() -> int:
	return members.size()


## Average position of the live members (local), or [constant Vector3.INF] when empty.
func centroid() -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for member in members:
		if is_instance_valid(member) and member.is_inside_tree():
			sum += member.global_position
			count += 1
	return sum / count if count > 0 else Vector3.INF


## [param source] started to flee: the other members within [member alarm_radius] are alarmed
## for [member alarm_seconds] and flee too. Returns how many were alarmed.
func alarm(source: FaunaAgent) -> int:
	var alarmed := 0
	for member in members:
		if member == source or not is_instance_valid(member) or member.brain == null:
			continue
		if member.global_position.distance_to(source.global_position) <= alarm_radius:
			member.brain.alarm(alarm_seconds)
			alarmed += 1
	return alarmed


## Starts a trip to the water: [param shore] (local) is the last dry ground towards it,
## [param toward] the way into the water; members line up [param spacing] metres apart. The
## herd gives up after [param give_up] game minutes and then heads back to where it is now.
func start_drinking(shore: Vector3, toward: Vector3, spacing: float, give_up: float) -> void:
	_shore = GameState.absolute_position(shore)
	_toward = Vector3(toward.x, 0.0, toward.z).normalized()
	_spacing = spacing
	_until = GameState.game_minutes + give_up
	_drank.clear()
	var centre := centroid()
	_back = GameState.absolute_position(centre) if centre != Vector3.INF else Vector3.INF


## Whether a trip to the water is on.
func is_drinking() -> bool:
	if _shore == Vector3.INF:
		return false
	if GameState.game_minutes > _until:
		_shore = Vector3.INF  # gave up
		return false
	return true


## Whether [param agent] still has to drink on this trip.
func wants_drink(agent: FaunaAgent) -> bool:
	return is_drinking() and members.has(agent) and not _drank.has(agent)


## Where [param agent] drinks (local): its own place along the shore, a little back from it.
func drink_spot(agent: FaunaAgent) -> Vector3:
	var slot := maxi(0, members.find(agent))
	var side := Vector3(-_toward.z, 0.0, _toward.x)
	var offset := (slot - (members.size() - 1) * 0.5) * _spacing
	return GameState.local_position(_shore) + side * offset - _toward * 0.5


## Which way the water is from the shore (horizontal).
func water_direction() -> Vector3:
	return _toward


## [param agent] has drunk; once every member has, the trip is over.
func drank(agent: FaunaAgent) -> void:
	_drank[agent] = true
	for member in members:
		if is_instance_valid(member) and not _drank.has(member):
			return
	_shore = Vector3.INF


## Where the herd heads back to after a trip (local), or [constant Vector3.INF]: none, or it
## is back (its centre within half the leash).
func return_point() -> Vector3:
	if _back == Vector3.INF or is_drinking():
		return Vector3.INF
	var point := GameState.local_position(_back)
	var centre := centroid()
	if (
		centre == Vector3.INF
		or Vector2(centre.x - point.x, centre.z - point.z).length() < leash * 0.5
	):
		_back = Vector3.INF
		return Vector3.INF
	return point


## [param agent] goes to bed; the first to go chooses the place: the herd's centre now.
func go_to_bed(agent: FaunaAgent) -> void:
	if _sleepers.is_empty():
		var centre := centroid()
		_bed = GameState.absolute_position(
			centre if centre != Vector3.INF else agent.global_position
		)
	_sleepers[agent] = true


## [param agent] got up.
func leave_bed(agent: FaunaAgent) -> void:
	_sleepers.erase(agent)


## Where [param agent] sleeps (local): its own place in the huddle, places [param gap] metres
## apart or so; a young one's is half that from its mother's.
func bed_spot(agent: FaunaAgent, gap: float) -> Vector3:
	var slot := maxi(0, members.find(agent))
	var angle := slot * 2.4  # the golden angle: an even spread whatever the number
	var out := Vector3(cos(angle), 0.0, sin(angle))
	var mother := agent.mother_here()
	if mother != null and members.has(mother):
		return bed_spot(mother, gap) + out * gap * 0.5
	return GameState.local_position(_bed) + out * gap * 0.7 * sqrt(slot)


## Everybody up, for [param minutes] game minutes.
func rouse(minutes: float) -> void:
	for member in members:
		if is_instance_valid(member):
			member.stay_awake(minutes)
