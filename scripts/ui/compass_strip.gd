class_name CompassStrip
extends CanvasLayer
## A thin compass at the top of the screen: the points (N, NE, E…) slide past a mark in the
## middle that is where the camera looks. North is −Z, up on the map. Shown while
## [code]Settings.compass[/code] is on. Built in code.
## [br][br]
## Budget: an atan2 per frame; it redraws (at most 5 letters and 13 ticks) only when the view
## turned by [constant REDRAW_ANGLE].

## The eight points, clockwise from north.
const POINTS: PackedStringArray = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
## Size of the strip (pixels).
const SIZE: Vector2 = Vector2(380.0, 34.0)
## Distance to the top of the screen (pixels).
const TOP: float = 10.0
## How much of the horizon it spans (radians).
const SPAN: float = PI
## Angle between ticks (radians).
const TICK: float = PI / 12.0
## The view turns this much before it redraws (radians; under half a pixel).
const REDRAW_ANGLE: float = 0.003
## Colour of the letters and ticks.
const TINT: Color = Color(1.0, 0.97, 0.9, 1.0)
## Colour of the N.
const NORTH_TINT: Color = Color(1.0, 0.62, 0.38, 1.0)
## Outline of the letters and ticks.
const EDGE: Color = Color(0.0, 0.0, 0.0, 0.6)
## Shade behind the middle of the strip (it melts away towards the ends), so the letters read
## against a bright sky.
const SHADE: Color = Color(0.05, 0.05, 0.08, 0.45)

## The view it follows; defaults to the viewport's camera.
@export var camera: Camera3D

var _heading: float = INF
var _strip: Control


func _ready() -> void:
	layer = 30
	_strip = Control.new()
	_strip.name = "Strip"
	_strip.custom_minimum_size = SIZE
	_strip.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_strip.offset_left = -SIZE.x * 0.5
	_strip.offset_right = SIZE.x * 0.5
	_strip.offset_top = TOP
	_strip.offset_bottom = TOP + SIZE.y
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip.draw.connect(_draw_strip)
	add_child(_strip)
	update()


func _process(_delta: float) -> void:
	update()


## Follows the view, and shows or hides the strip with the setting.
func update() -> void:
	var view := camera if camera != null else get_viewport().get_camera_3d()
	_strip.visible = view != null and Settings.compass == &"on"
	if not _strip.visible:
		return
	var now := heading_of(-view.global_basis.z)
	if is_inf(_heading) or absf(angle_difference(_heading, now)) >= REDRAW_ANGLE:
		_heading = now
		_strip.queue_redraw()


## Whether the strip shows now.
func is_showing() -> bool:
	return _strip.visible


## Where the view looks (radians, clockwise from north) as last updated.
func heading() -> float:
	return _heading


## The direction [param forward] seen from above, clockwise from north (radians in 0…τ).
static func heading_of(forward: Vector3) -> float:
	return fposmod(atan2(forward.x, -forward.z), TAU)


## Where [param direction] lies on the strip while looking towards [param facing] (both
## clockwise from north): −1 and 1 are its ends, 0 its middle; beyond them it is out of sight.
static func place_of(direction: float, facing: float) -> float:
	return angle_difference(facing, direction) / (SPAN * 0.5)


func _draw_strip() -> void:
	var middle := _strip.size.x * 0.5
	_draw_shade(middle)
	var font := ThemeDB.fallback_font
	for i in roundi(TAU / TICK):
		var place := place_of(i * TICK, _heading)
		if absf(place) >= 1.0:
			continue
		var x := middle + place * middle
		var fade := 1.0 - pow(absf(place), 3.0)  # melts away towards the ends
		if i % 3 != 0:  # a tick between two points
			_strip.draw_line(Vector2(x, 13), Vector2(x, 19), _faded(EDGE, fade), 3.0)
			_strip.draw_line(Vector2(x, 13), Vector2(x, 19), _faded(TINT, fade * 0.7), 1.5)
			continue
		var text := POINTS[i / 3]
		var size := 22 if text.length() == 1 else 15
		var tint := NORTH_TINT if text == "N" else TINT
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var at := Vector2(x - width * 0.5, 16.0 + size * 0.36)
		var left := HORIZONTAL_ALIGNMENT_LEFT
		_strip.draw_string_outline(font, at, text, left, -1, size, 5, _faded(EDGE, fade))
		_strip.draw_string(font, at, text, left, -1, size, _faded(tint, fade))
	var mark := PackedVector2Array(
		[Vector2(middle, 27), Vector2(middle + 5, 34), Vector2(middle - 5, 34)]
	)
	_strip.draw_colored_polygon(mark, TINT)


func _draw_shade(middle: float) -> void:
	var clear := Color(SHADE, 0.0)
	var high := _strip.size.y
	for end: float in [0.0, _strip.size.x]:
		var half := lerpf(middle, end, 0.45)
		_strip.draw_polygon(
			[Vector2(middle, 0), Vector2(half, 0), Vector2(half, high), Vector2(middle, high)],
			[SHADE, SHADE, SHADE, SHADE]
		)
		_strip.draw_polygon(
			[Vector2(half, 0), Vector2(end, 0), Vector2(end, high), Vector2(half, high)],
			[SHADE, clear, clear, SHADE]
		)


static func _faded(color: Color, by: float) -> Color:
	return Color(color, color.a * by)
