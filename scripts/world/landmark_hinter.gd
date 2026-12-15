class_name LandmarkHinter
extends Node
## Hints at landmarks before they are found (Phase 21), as circles on the map kept in the
## journal ([LandmarkHints]). Three sources:
## [br]- [b]Sight:[/b] a silhouette ([LandmarkDirector]) on screen and opaque enough, looked at
##   once per [member LandmarkHintSettings.interval]. Its circle's radius is a fraction of the
##   distance, so it shrinks as the fox walks towards it.
## [br]- [b]Hamlets:[/b] coming near a hamlet's well, the villagers tell of the nearest landmarks
##   not known yet (once per hamlet a session).
## [br]- [b]Sniffing:[/b] a sniff picks up the nearest landmark not known yet within reach.
## [br]- [b]Lookouts:[/b] from a hilltop ([LookoutDirector]) every landmark not found within
##   reach is circled at once ([method look_out]); the lookout's own card counts them.
## [br][br]
## A first hint emits [code]EventBus.landmark_hinted[/code] with the direction from the fox
## ("north-east"; north is −Z, as on the map); narrowing it is silent.
## [br][br]
## Budget: one look per interval — a frustum test per silhouette standing (a handful) and a
## distance test per hamlet built; a hamlet visit or a sniff asks [LandmarkPlan] for the cells
## within reach (≤ 25, cached after the first time).

## The eight compass points, clockwise from north.
const COMPASS: PackedStringArray = [
	"north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"
]

## Tunables.
@export var settings: LandmarkHintSettings
## The landmarks and their silhouettes.
@export var director: LandmarkDirector
## The hamlets (optional).
@export var hamlets: HamletDirector
## The fox's nose (optional).
@export var sniffer: Sniffer
## The journal keeping the hints.
@export var encounters: EncounterTracker
## The player; defaults to the [code]player[/code] group.
@export var player: Node3D

var _since: float = 0.0
var _told: Dictionary[Vector2i, bool] = {}  # hamlets that already told, this session


func _ready() -> void:
	if sniffer != null:
		sniffer.sniffed.connect(_on_sniffed)


func _process(delta: float) -> void:
	_since += delta
	if _since >= settings.interval:
		_since = 0.0
		look()


## Looks for silhouettes in sight and hamlets close by, now.
func look() -> void:
	var focus := _player()
	if focus == null or encounters == null or director == null:
		return
	var at := GameState.absolute_position(focus.global_position)
	var eye := get_viewport().get_camera_3d() if is_inside_tree() else null
	for found in director.far_landmarks():
		if director.far_alpha(found.cell) < settings.sight_min_alpha:
			continue
		var far := director.silhouette_of(found.cell)
		if eye == null or far == null:
			continue
		var top := far.global_position + Vector3.UP * 10.0 * far.scale.y  # well above its foot
		if not eye.is_position_in_frustum(top):
			continue
		var d := _distance(found, at)
		hint(found, clampf(d * settings.sight_fraction, 0.0, settings.sight_max_radius), &"sight")
	if hamlets == null:
		return
	for hamlet in hamlets.hamlets_near(at, settings.hamlet_visit_radius):
		if not _told.has(hamlet.cell):
			_told[hamlet.cell] = true
			tell_from(hamlet.centre)


## The villagers of a hamlet at [param centre] (absolute) tell of the nearest landmarks not
## known yet. Returns how many.
func tell_from(centre: Vector3) -> int:
	var unknown := _unknown_near(centre, settings.hamlet_reach)
	var told := 0
	for found in unknown.slice(0, settings.hamlet_tells):
		told += int(hint(found, settings.hamlet_radius, &"hamlet") == LandmarkHints.Hint.NEW)
	return told


## From a lookout at [param top] (absolute), circles every landmark not found within
## [param reach], each with [param fraction] of its distance as radius (at most
## [param max_radius]), quietly. Returns how many were new.
func look_out(top: Vector3, reach: float, fraction: float, max_radius: float) -> int:
	var terrain := director.terrain if director != null else null
	if terrain == null or terrain.landmarks == null or encounters == null:
		return 0
	var sampler := HeightSampler.new(terrain, GameState.world_seed)
	var added := 0
	for found in LandmarkPlan.near(
		top.x,
		top.z,
		reach,
		terrain.landmarks,
		sampler,
		GameState.world_seed,
		terrain.sea_level,
		terrain.hamlets
	):
		var radius := minf(_distance(found, top) * fraction, max_radius)
		added += int(hint(found, radius, &"lookout", false) == LandmarkHints.Hint.NEW)
	return added


## Hints at [param found] with a circle of [param radius] from [param source]. Landmarks already
## found are skipped. A new hint is announced unless [param tell] is false.
func hint(
	found: Landmark, radius: float, source: StringName, tell: bool = true
) -> LandmarkHints.Hint:
	var journal := encounters.journal
	if journal.has_landmark(found.key()):
		return LandmarkHints.Hint.NONE
	var result := journal.hints.hint(
		found.key(),
		found.kind.id,
		found.centre,
		maxf(radius, settings.min_radius),
		GameState.game_minutes
	)
	if result == LandmarkHints.Hint.NEW and tell:
		var focus := _player()
		var from := (
			GameState.absolute_position(focus.global_position) if focus != null else found.centre
		)
		EventBus.landmark_hinted.emit(found.kind.id, source, direction(from, found.centre))
	return result


## The compass point from [param from] to [param to] (absolute; north is −Z).
static func direction(from: Vector3, to: Vector3) -> String:
	var east := to.x - from.x
	var north := from.z - to.z
	var bearing := fposmod(atan2(east, north), TAU)
	return COMPASS[roundi(bearing / (TAU / 8.0)) % 8]


func _on_sniffed(_count: int) -> void:
	var focus := _player()
	if focus == null or encounters == null:
		return
	var at := GameState.absolute_position(focus.global_position)
	var unknown := _unknown_near(at, settings.sniff_reach)
	if not unknown.is_empty():
		hint(unknown[0], settings.sniff_radius, &"sniff")


# Landmarks within [param reach] of [param at] not found and not hinted yet, nearest first.
func _unknown_near(at: Vector3, reach: float) -> Array[Landmark]:
	var terrain := director.terrain
	var journal := encounters.journal
	var out: Array[Landmark] = []
	if terrain == null or terrain.landmarks == null:
		return out
	var sampler := HeightSampler.new(terrain, GameState.world_seed)
	for found in LandmarkPlan.near(
		at.x,
		at.z,
		reach,
		terrain.landmarks,
		sampler,
		GameState.world_seed,
		terrain.sea_level,
		terrain.hamlets
	):
		if not journal.has_landmark(found.key()) and not journal.hints.has(found.key()):
			out.append(found)
	out.sort_custom(
		func(a: Landmark, b: Landmark) -> bool: return _distance(a, at) < _distance(b, at)
	)
	return out


static func _distance(found: Landmark, at: Vector3) -> float:
	return Vector2(found.centre.x - at.x, found.centre.z - at.z).length()


func _player() -> Node3D:
	if player != null and is_instance_valid(player):
		return player
	return get_tree().get_first_node_in_group(Animal.PLAYER_GROUP) as Node3D
