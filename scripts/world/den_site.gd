class_name DenSite
extends RefCounted
## One den site: a hollow under rocks or roots that may become the fox's home (absolute). Made
## by [DenPlan].

## World cell it belongs to.
var cell: Vector2i
## Where it is (absolute; [code]y[/code] is the ground).
var at: Vector3
## Whether it is a hollow under rocks (otherwise under roots).
var rocky: bool = false
## Which way its mouth faces (radians).
var yaw: float = 0.0
## A seed for its looks.
var seed: int = 0


## Stable key of the site for saves ("x,y" of its cell).
func key() -> String:
	return "%d,%d" % [cell.x, cell.y]
