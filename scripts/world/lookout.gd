class_name Lookout
extends RefCounted
## One lookout: a hilltop with a cairn (absolute). Made by [LookoutPlan].

## World cell it belongs to.
var cell: Vector2i
## The top (absolute; [code]y[/code] is the ground).
var centre: Vector3
## How high it stands above the ground round it (m).
var prominence: float = 0.0
## A seed for its cairn's looks.
var seed: int = 0


## Stable key of the lookout for saves ("x,y" of its cell).
func key() -> String:
	return "%d,%d" % [cell.x, cell.y]
