class_name FriendshipSettings
extends Resource
## How trust between the fox and a species grows ([Friendship], Phase 23, ADR-014). Values live
## in [code]data/fauna/friendship.tres[/code].

## Trust a greeting earns.
@export_range(0.0, 100.0, 0.5) var greet_points: float = 5.0
## Trust playing earns.
@export_range(0.0, 100.0, 0.5) var play_points: float = 8.0
## The most one species' trust grows in a game day.
@export_range(1.0, 100.0, 0.5) var daily_cap: float = 25.0
## Trust at which a species is familiar.
@export_range(1.0, 100.0, 0.5) var familiar_at: float = 25.0
## Trust at which it is a friend.
@export_range(1.0, 100.0, 0.5) var friend_at: float = 70.0


## Returns human-readable problems with the data; empty when valid.
func get_validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if greet_points <= 0.0 or play_points <= 0.0:
		errors.append("greeting and playing must earn trust")
	if daily_cap <= 0.0:
		errors.append("daily_cap must be > 0")
	if familiar_at <= 0.0 or familiar_at >= friend_at or friend_at > Friendship.MAX_TRUST:
		errors.append("tiers must satisfy 0 < familiar_at < friend_at <= %d" % Friendship.MAX_TRUST)
	return errors
