class_name Landmark
extends RefCounted
## One landmark: where it is (absolute) and what it is. Made by [LandmarkPlan].

## World cell it belongs to.
var cell: Vector2i
## Its centre (absolute; [code]y[/code] is the ground).
var centre: Vector3
## What it is.
var kind: LandmarkKind
## Its heading (rad) and a seed for its looks.
var yaw: float = 0.0
var seed: int = 0


## Stable key of the landmark for saves ("x,y" of its cell).
func key() -> String:
	return "%d,%d" % [cell.x, cell.y]
