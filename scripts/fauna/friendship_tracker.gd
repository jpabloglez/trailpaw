class_name FriendshipTracker
extends Node
## Keeps the world's [Friendship] (Phase 23): greetings and play
## ([code]EventBus.animal_greeted[/code] / [code]animal_played[/code]) earn a species' trust,
## and a new tier is announced on [code]EventBus.friendship_tier_reached[/code].
## [br][br]
## Budget: nothing per frame; a few float operations per greeting.

## How trust grows.
@export var settings: FriendshipSettings

## What the animals think of the fox.
var friendship: Friendship


func _init() -> void:
	friendship = Friendship.new(FriendshipSettings.new())


func _ready() -> void:
	if settings != null:
		friendship.settings = settings
	friendship.tier_reached.connect(
		func(id: StringName, tier: int) -> void: EventBus.friendship_tier_reached.emit(id, tier)
	)
	EventBus.animal_greeted.connect(_on_greeted)
	EventBus.animal_played.connect(_on_played)


# Not while disabled (the main menu's world).
func _on_greeted(species_id: StringName) -> void:
	if can_process():
		friendship.greeted(species_id, GameState.game_minutes)


func _on_played(species_id: StringName) -> void:
	if can_process():
		friendship.played(species_id, GameState.game_minutes)
