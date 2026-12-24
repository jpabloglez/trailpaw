class_name HeartRow
extends Control
## A row of hearts that fills from left to right with [member value] (0…1): how much a species
## trusts the fox (Phase 23, the journal's cards). Drawn in code, so it needs no font glyph.

## Hearts in the row.
const HEARTS: int = 5
## Width of a heart and the gap between two (px).
const HEART: float = 18.0
const GAP: float = 5.0
## Vertices of the outline.
const SEGMENTS: int = 32
const FULL: Color = Color(0.93, 0.45, 0.42)
const EMPTY: Color = Color(1.0, 1.0, 1.0, 0.16)

## How full the row is (0…1).
var value: float = 0.0:
	set(new_value):
		value = clampf(new_value, 0.0, 1.0)
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(HEARTS * HEART + (HEARTS - 1) * GAP, HEART)


## How full heart [param index] is (0…1).
func fill(index: int) -> float:
	return clampf(value * HEARTS - index, 0.0, 1.0)


func _draw() -> void:
	var left := (size.x - custom_minimum_size.x) * 0.5  # centred in the card
	for i in HEARTS:
		var outline := heart_points(HEART)
		var at := Vector2(left + i * (HEART + GAP), 0.0)
		draw_set_transform(at)
		draw_colored_polygon(outline, EMPTY)
		var full := fill(i)
		if full <= 0.0:
			continue
		var part := Rect2(0.0, 0.0, HEART * full, HEART)
		var window := PackedVector2Array(
			[part.position, Vector2(part.end.x, 0.0), part.end, Vector2(0.0, part.end.y)]
		)
		for piece in Geometry2D.intersect_polygons(outline, window):
			if piece.size() >= 3:
				draw_colored_polygon(piece, FULL)


## A heart's outline in a box [param width] wide, its top left corner at the origin.
static func heart_points(width: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in SEGMENTS:
		var t := TAU * i / SEGMENTS
		var x := 16.0 * pow(sin(t), 3.0)
		var y := 13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t)
		points.append(Vector2(x + 16.0, 13.0 - y) * width / 32.0)
	return points
