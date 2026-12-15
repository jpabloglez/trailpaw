class_name LookoutSettings
extends Resource
## Where lookouts are and what resting on one does ([LookoutPlan], [LookoutDirector], Phase 21).
## Values live in [code]data/world/lookouts.tres[/code].

## Side of a lookout cell (m): at most one lookout each.
@export_range(200.0, 4000.0, 10.0, "suffix:m") var cell_size: float = 700.0
@export_group("Finding the top")
## Heights sampled per side of a cell to find its highest ground.
@export_range(2, 12) var grid: int = 5
## Steps climbing from there to the top, the first this long (m), halving when no step rises.
@export_range(1, 32) var climb_steps: int = 12
@export_range(2.0, 200.0, 1.0, "suffix:m") var climb_step: float = 40.0
## The top must stand this high (m) above the mean ground on a ring this far round it (m)…
@export_range(0.0, 200.0, 1.0, "suffix:m") var min_prominence: float = 25.0
@export_range(20.0, 500.0, 5.0, "suffix:m") var prominence_radius: float = 120.0
## …and this high above the sea (m).
@export_range(0.0, 200.0, 1.0, "suffix:m") var above_water: float = 6.0
## No lookout this close to a hamlet or a landmark (m, beyond its footprint).
@export_range(0.0, 500.0, 5.0, "suffix:m") var clearance: float = 40.0
@export_group("Building")
## Cairns are built within this distance of the fox (m) and freed beyond the second.
@export_range(50.0, 1000.0, 10.0, "suffix:m") var build_radius: float = 300.0
@export_range(50.0, 1200.0, 10.0, "suffix:m") var free_radius: float = 360.0
## Height of a cairn (m).
@export_range(0.5, 6.0, 0.1, "suffix:m") var cairn_height: float = 1.8
@export_group("Looking out")
## Resting this close to a cairn (m) for this long (s) uses the lookout.
@export_range(2.0, 60.0, 1.0, "suffix:m") var use_radius: float = 14.0
@export_range(0.5, 30.0, 0.5, "suffix:s") var rest_seconds: float = 3.0
## The map's fog clears within this distance (m).
@export_range(50.0, 2000.0, 10.0, "suffix:m") var reveal_radius: float = 500.0
## Landmarks not found within this distance (m) are circled on the map, with a radius of this
## fraction of their distance, within the bounds (m).
@export_range(100.0, 5000.0, 50.0, "suffix:m") var sight_reach: float = 1800.0
@export_range(0.01, 1.0, 0.01) var hint_fraction: float = 0.15
@export_range(10.0, 1000.0, 5.0, "suffix:m") var hint_max_radius: float = 220.0


## Problems with these values ([code][][/code] when fine).
func validate() -> PackedStringArray:
	var out := PackedStringArray()
	if free_radius < build_radius:
		out.append("free_radius must not be smaller than build_radius")
	if prominence_radius * 2.0 > cell_size:
		out.append("prominence_radius must be at most half of cell_size")
	return out
