class_name LandmarkHintSettings
extends Resource
## How landmarks are hinted at on the map before they are found ([LandmarkHinter], Phase 21).
## Values live in [code]data/world/landmark_hints.tres[/code].

## Seconds between two looks for hints.
@export_range(0.1, 10.0, 0.1, "suffix:s") var interval: float = 1.0
## A hint circle is never smaller than this (m).
@export_range(10.0, 500.0, 5.0, "suffix:m") var min_radius: float = 40.0
@export_group("Sight")
## A silhouette on screen this opaque counts as seen.
@export_range(0.0, 1.0, 0.01) var sight_min_alpha: float = 0.3
## Seen from [i]d[/i] metres, the hint circle has this fraction of [i]d[/i] as its radius,
## within [member sight_max_radius]: it shrinks as the fox walks towards it.
@export_range(0.01, 1.0, 0.01) var sight_fraction: float = 0.25
@export_range(50.0, 2000.0, 10.0, "suffix:m") var sight_max_radius: float = 350.0
@export_group("Hamlets")
## Within this distance of a hamlet's well, the villagers tell of landmarks (m).
@export_range(10.0, 200.0, 5.0, "suffix:m") var hamlet_visit_radius: float = 60.0
## …the nearest not known yet within this distance (m), this many per visit, with circles of
## this radius (m).
@export_range(200.0, 6000.0, 50.0, "suffix:m") var hamlet_reach: float = 2500.0
@export_range(1, 5) var hamlet_tells: int = 2
@export_range(50.0, 1000.0, 10.0, "suffix:m") var hamlet_radius: float = 300.0
@export_group("Sniffing")
## A sniff picks up the nearest landmark not known yet within this distance (m), with a circle
## of this radius (m).
@export_range(100.0, 3000.0, 10.0, "suffix:m") var sniff_reach: float = 900.0
@export_range(30.0, 600.0, 10.0, "suffix:m") var sniff_radius: float = 200.0
