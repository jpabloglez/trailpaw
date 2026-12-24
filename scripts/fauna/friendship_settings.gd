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

@export_group("Effects")
## A familiar species' flee, startle and safe distances, next to a stranger's.
@export_range(0.05, 1.0, 0.05) var familiar_flee_scale: float = 0.6
## Friends that never came closer before do so within this distance (m)…
@export_range(1.0, 100.0, 0.5, "suffix:m") var friend_approach_radius: float = 12.0
## …with this chance per decision.
@export_range(0.0, 1.0, 0.01) var friend_approach_chance: float = 0.15
## Friends come at least this close (m).
@export_range(0.5, 50.0, 0.5, "suffix:m") var friend_approach_stop: float = 3.0


## Returns human-readable problems with the data; empty when valid.
func get_validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if greet_points <= 0.0 or play_points <= 0.0:
		errors.append("greeting and playing must earn trust")
	if daily_cap <= 0.0:
		errors.append("daily_cap must be > 0")
	if familiar_at <= 0.0 or familiar_at >= friend_at or friend_at > Friendship.MAX_TRUST:
		errors.append("tiers must satisfy 0 < familiar_at < friend_at <= %d" % Friendship.MAX_TRUST)
	if friend_approach_stop >= friend_approach_radius:
		errors.append("friend_approach_stop must be < friend_approach_radius")
	return errors
