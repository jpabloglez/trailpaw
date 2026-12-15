class_name Find
extends RefCounted
## One find lying in the world (absolute). Made by [FindPlan].

## World cell it belongs to.
var cell: Vector2i
## Where it lies (absolute; [code]y[/code] is the ground).
var at: Vector3
## What it is.
var kind: FindKind
## Its heading (rad) and a seed for its looks.
var yaw: float = 0.0
var seed: int = 0


## Stable key of the find for saves ("x,y" of its cell).
func key() -> String:
	return "%d,%d" % [cell.x, cell.y]
