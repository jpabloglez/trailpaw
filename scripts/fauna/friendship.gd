class_name Friendship
extends RefCounted
## How much each wild species trusts the fox (Phase 23, ADR-014): 0 to [constant MAX_TRUST]
## points per species, earned by greeting and playing, at most
## [member FriendshipSettings.daily_cap] a game day. Trust never goes down (ADR-003). Pure;
## saved through [method to_dict] / [method from_dict].

## [param species_id] reached [param tier] (a [enum Tier]). Not sent when loading.
signal tier_reached(species_id: StringName, tier: int)

## How well a species knows the fox.
enum Tier { STRANGER, FAMILIAR, FRIEND }

## Full trust.
const MAX_TRUST: float = 100.0

## How trust grows.
var settings: FriendshipSettings

var _trust: Dictionary[StringName, float] = {}
var _day: int = -1  # game day [member _today] belongs to
var _today: Dictionary[StringName, float] = {}  # earned that day


func _init(with_settings: FriendshipSettings) -> void:
	settings = with_settings


## The fox greeted one of [param species_id] at [param game_minutes]. Returns the trust earned.
func greeted(species_id: StringName, game_minutes: float) -> float:
	return _earn(species_id, settings.greet_points, game_minutes)


## The fox played with one of [param species_id] at [param game_minutes]. Returns the trust
## earned.
func played(species_id: StringName, game_minutes: float) -> float:
	return _earn(species_id, settings.play_points, game_minutes)


## Trust of [param species_id] (0 when never greeted).
func trust(species_id: StringName) -> float:
	return _trust.get(species_id, 0.0)


## How well [param species_id] knows the fox.
func tier(species_id: StringName) -> Tier:
	var points := trust(species_id)
	if points >= settings.friend_at:
		return Tier.FRIEND
	return Tier.FAMILIAR if points >= settings.familiar_at else Tier.STRANGER


## Plain, JSON-friendly copy.
func to_dict() -> Dictionary:
	return {"trust": _plain(_trust), "day": _day, "today": _plain(_today)}


## Restores what [method to_dict] gave; anything malformed is left out.
func from_dict(data: Dictionary) -> void:
	_trust = _points(data.get("trust"))
	_today = _points(data.get("today"))
	var day: Variant = data.get("day")
	_day = int(day) if day is float or day is int else -1


func _earn(species_id: StringName, points: float, game_minutes: float) -> float:
	if species_id == &"":
		return 0.0
	var day := floori(game_minutes / GameState.DAY_MINUTES)
	if day != _day:
		_day = day
		_today.clear()
	var earned: float = _today.get(species_id, 0.0)
	var had := trust(species_id)
	var gain := minf(points, minf(settings.daily_cap - earned, MAX_TRUST - had))
	if gain <= 0.0:
		return 0.0
	var before := tier(species_id)
	_today[species_id] = earned + gain
	_trust[species_id] = had + gain
	var now := tier(species_id)
	if now != before:
		tier_reached.emit(species_id, now)
	return gain


static func _plain(points: Dictionary[StringName, float]) -> Dictionary:
	var out := {}
	for id in points:
		out[String(id)] = points[id]
	return out


static func _points(data: Variant) -> Dictionary[StringName, float]:
	var out: Dictionary[StringName, float] = {}
	if data is Dictionary:
		for id: Variant in data:
			var value: Variant = data[id]
			if value is float or value is int:
				out[StringName(str(id))] = clampf(float(value), 0.0, MAX_TRUST)
	return out
