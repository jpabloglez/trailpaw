class_name DenCompass
extends CanvasLayer
## A faint arrow at the top of the screen pointing to the fox's home den, with how far it is,
## shown only when the den is farther than [member DenSettings.compass_min_distance] and the
## home compass is on ([code]Settings.home_compass[/code], Phase 21). The direction comes from
## absolute positions ([member DenHome.at] and the fox's), so floating-origin shifts do not
## move it. Built in code.
## [br][br]
## Budget: 10 updates a second (a subtraction, an atan2); the arrow redraws only then.

## Seconds between updates.
const INTERVAL: float = 0.1
## Distance to the top of the screen (pixels), alone and under the [CompassStrip].
const TOP: float = 14.0
const TOP_UNDER_STRIP: float = 54.0
## Colour of the arrow and its text.
const TINT: Color = Color(1.0, 0.96, 0.88, 0.7)

## When it shows.
@export var settings: DenSettings
## Keeps the home.
@export var dens: DenDirector
## The player; defaults to the [code]player[/code] group.
@export var player: Node3D
## The view the arrow is relative to; defaults to the viewport's camera.
@export var camera: Camera3D

var _since: float = INTERVAL
var _angle: float = 0.0
var _distance: float = 0.0
var _showing: bool = false
var _box: Control
var _arrow: Control
var _label: Label


func _ready() -> void:
	layer = 30
	_box = VBoxContainer.new()
	_box.name = "Compass"
	_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_box.position.y = TOP
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_theme_constant_override(&"separation", 2)
	add_child(_box)
	_arrow = Control.new()
	_arrow.name = "Arrow"
	_arrow.custom_minimum_size = Vector2(34, 34)
	_arrow.pivot_offset = Vector2(17, 17)
	_arrow.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arrow.draw.connect(_draw_arrow)
	_box.add_child(_arrow)
	_label = MenuStyle.label("", 16, "Distance")
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.modulate = TINT
	_box.add_child(_label)
	_box.visible = false


func _process(delta: float) -> void:
	_since += delta
	if _since >= INTERVAL:
		_since = 0.0
		update()


## Works out where home is from the fox and the view, and shows or hides the arrow.
func update() -> void:
	_showing = false
	var focus := _player()
	var view := camera if camera != null else get_viewport().get_camera_3d()
	if (
		focus != null
		and view != null
		and dens != null
		and dens.home.has_home()
		and Settings.home_compass == &"on"
	):
		var from := GameState.absolute_position(focus.global_position)
		_distance = Vector2(dens.home.at.x - from.x, dens.home.at.z - from.z).length()
		_angle = bearing(-view.global_basis.z, from, dens.home.at)
		_showing = _distance > settings.compass_min_distance
	_box.visible = _showing
	if _showing:
		_box.position.y = TOP_UNDER_STRIP if Settings.compass == &"on" else TOP
		_arrow.rotation = _angle
		_label.text = "Home · %s" % TravelPage.distance_text(_distance)
		_arrow.queue_redraw()


## Whether the arrow shows now.
func is_showing() -> bool:
	return _showing


## The arrow's angle (radians, clockwise from straight ahead) as last updated.
func angle() -> float:
	return _angle


## How far home is (m, on the ground) as last updated.
func distance() -> float:
	return _distance


## The angle, clockwise from [param forward] seen from above, of the way from [param from] to
## [param to] (radians in −π…π: 0 straight ahead, π/2 to the right).
static func bearing(forward: Vector3, from: Vector3, to: Vector3) -> float:
	var ahead := Vector2(forward.x, forward.z)
	var way := Vector2(to.x - from.x, to.z - from.z)
	if ahead.is_zero_approx() or way.is_zero_approx():
		return 0.0
	ahead = ahead.normalized()
	way = way.normalized()
	return atan2(ahead.x * way.y - ahead.y * way.x, ahead.dot(way))


func _draw_arrow() -> void:
	var c := _arrow.size * 0.5
	var points := PackedVector2Array(
		[c + Vector2(0, -15), c + Vector2(11, 11), c + Vector2(0, 5), c + Vector2(-11, 11)]
	)
	_arrow.draw_colored_polygon(points, TINT)
	var edge := Color(0.0, 0.0, 0.0, 0.45)
	_arrow.draw_polyline(points + PackedVector2Array([points[0]]), edge, 1.5, true)


func _player() -> Node3D:
	if player != null and is_instance_valid(player):
		return player
	return get_tree().get_first_node_in_group(Animal.PLAYER_GROUP) as Node3D
