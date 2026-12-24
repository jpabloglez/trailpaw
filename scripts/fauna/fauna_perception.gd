class_name FaunaPerception
extends RefCounted
## What an animal knows about the player at a perception tick (plain values, reused).

## Horizontal distance to the player (INF when there is none).
var player_distance: float = INF
## How fast the player closes in (m/s, positive = coming closer).
var closing_speed: float = 0.0
## How fast the player moves, whichever way (m/s).
var player_speed: float = 0.0
## What the player is doing (its state's name, e.g. [code]&"Swim"[/code]; empty if unknown).
var player_state: StringName = &""
## Horizontal direction from the animal to the player (unit, zero when none).
var to_player: Vector3 = Vector3.ZERO
## Which way the player faces (horizontal, unit).
var player_forward: Vector3 = Vector3.FORWARD
## The player's position (global).
var player_position: Vector3 = Vector3.ZERO
