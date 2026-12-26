class_name MapScreen
extends CanvasLayer
## The map (the [code]map[/code] action, M): what the player has explored around them, with
## water, the player as an arrow, the start point and the water sniffed from far away. Opening
## it pauses the world; M, Esc or the gamepad's View, Menu or B close it, and the camera zoom
## inputs (mouse wheel, LB / RB) change the scale. The image is drawn by a [MapRenderer] on a
## worker thread and kept while nothing changed. Built in code.
## [br][br]
## Budget: on open, one worker task (see [MapRenderer]); while open, a few draw calls for the
## markers. Nothing while closed.

## Look and zoom levels.
const SETTINGS: MapSettings = preload("res://data/ui/map.tres")

## Whether M opens the map (off while in the main menu).
var enabled: bool = false
## The world being played (set by [GameFlow]).
var world: WorldController

var _root: Control
var _texture_rect: TextureRect
var _overlay: Control
var _status: Label
var _zoom: int = 0
var _renderer: MapRenderer
var _shown: MapRenderer
var _shown_revision: int = -1
var _sampler: HeightSampler
var _sampler_seed: int = 0


func _ready() -> void:
	layer = 55
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var box := MenuStyle.centred_box(_root, "MapPage")
	box.add_child(MenuStyle.label("Map", 36))
	var frame := Control.new()
	frame.name = "Frame"
	frame.custom_minimum_size = Vector2.ONE * SETTINGS.display_size
	frame.clip_contents = true  # the circle of a far hint ends at the map's edge
	box.add_child(frame)
	_texture_rect = TextureRect.new()
	_texture_rect.name = "Image"
	_texture_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_texture_rect.stretch_mode = TextureRect.STRETCH_SCALE
	frame.add_child(_texture_rect)
	_overlay = Control.new()
	_overlay.name = "Markers"
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_markers)
	frame.add_child(_overlay)
	_status = MenuStyle.label("", 18, "Status")
	box.add_child(_status)
	visible = false
	set_process(false)


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	if event.is_action_pressed(&"map"):
		if visible:
			close()
		else:
			open()
		get_viewport().set_input_as_handled()
	elif visible and (event.is_action_pressed(&"pause") or event.is_action_pressed(&"ui_cancel")):
		close()
		get_viewport().set_input_as_handled()
	elif visible and event.is_action_pressed(&"camera_zoom_in"):
		zoom(-1)
		get_viewport().set_input_as_handled()
	elif visible and event.is_action_pressed(&"camera_zoom_out"):
		zoom(1)
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if _renderer != null and WorkerThreadPool.is_task_completed(_renderer.task_id):
		_finish_render()


func _exit_tree() -> void:
	if _renderer != null:
		WorkerThreadPool.wait_for_task_completion(_renderer.task_id)
		_renderer = null


## Pauses the world and shows the map around the player.
func open() -> void:
	if world == null:
		return
	visible = true
	MenuStyle.fade_in(_root)
	get_tree().paused = true
	EventBus.map_opened.emit()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_process(true)
	_request_render()
	_overlay.queue_redraw()


## Hides the map and resumes the world.
func close() -> void:
	visible = false
	get_tree().paused = false
	set_process(false)


## Moves [param steps] zoom levels out (positive) or in (negative), within the levels.
func zoom(steps: int) -> void:
	var level := clampi(_zoom + steps, 0, SETTINGS.spans.size() - 1)
	if level == _zoom:
		return
	_zoom = level
	if visible:
		_request_render()


## Metres across the map at the current zoom.
func span() -> float:
	return SETTINGS.spans[_zoom]


## Whether the image is still being drawn.
func is_rendering() -> bool:
	return _renderer != null


## Waits for the drawing in progress (if any) and shows it (tests and tools).
func finish_render_now() -> void:
	if _renderer != null:
		_finish_render()


## The image shown (null before the first drawing).
func image() -> Image:
	return _shown.image if _shown != null else null


## Map pixel (fractional, in the image) of absolute point ([param x], [param z]).
func pixel_of(x: float, z: float) -> Vector2:
	return _shown.pixel_of(x, z) if _shown != null else Vector2.INF


## Unit screen direction the player arrow points (north is up).
func player_direction() -> Vector2:
	var yaw := world.animal.rotation.y
	return Vector2(-sin(yaw), -cos(yaw))


## The note under the map.
func status_text() -> String:
	return _status.text


func _player_absolute() -> Vector3:
	return GameState.absolute_position(world.animal.global_position)


func _request_render() -> void:
	var at := _player_absolute()
	var centre := Vector2(at.x, at.z)
	var explored := world.exploration.explored
	if (
		_shown != null
		and _shown_revision == explored.revision
		and is_equal_approx(_shown.span, span())
	):
		var mpp := _shown.span / SETTINGS.image_size
		if _shown.centre.distance_to(centre) < mpp * 2.0:
			return  # nothing changed since it was drawn
	if _renderer != null:
		WorkerThreadPool.wait_for_task_completion(_renderer.task_id)
		_renderer = null
	if _sampler == null or _sampler_seed != GameState.world_seed:
		_sampler = HeightSampler.new(world.streamer.terrain, GameState.world_seed)
		_sampler_seed = GameState.world_seed
	_renderer = MapRenderer.new(
		_sampler,
		explored.cells_snapshot(),
		explored.cell_size,
		centre,
		span(),
		GameState.water_level,
		SETTINGS
	)
	_renderer.snow_line = world.streamer.terrain.snow_line
	_renderer.snow_blend = world.streamer.terrain.snow_blend
	_shown_revision = explored.revision
	_renderer.task_id = WorkerThreadPool.add_task(_renderer.run, false, "Map")
	_status.text = "Drawing the map…"


func _finish_render() -> void:
	WorkerThreadPool.wait_for_task_completion(_renderer.task_id)
	_shown = _renderer
	_renderer = null
	_texture_rect.texture = ImageTexture.create_from_image(_shown.image)
	_status.text = "%d m across · wheel to zoom · M or Esc to close" % roundi(_shown.span)
	_overlay.queue_redraw()


func _draw_markers() -> void:
	if _shown == null or world == null:
		return
	var scale := _overlay.size.x / SETTINGS.image_size
	var r := SETTINGS.marker_size * 0.5
	var start := _shown.pixel_of(
		WorldController.NEW_GAME_POSITION.x, WorldController.NEW_GAME_POSITION.z
	)
	_marker(start * scale, r, SETTINGS.start_color, true)
	for mark in world.exploration.explored.water_marks():
		_marker(_shown.pixel_of(mark.x, mark.z) * scale, r, SETTINGS.water_mark_color, false)
	var at := _player_absolute()
	for centre in hamlet_marks():
		_house(_shown.pixel_of(centre.x, centre.z) * scale, r)
	for centre in island_marks():
		_star(_shown.pixel_of(centre.x, centre.z) * scale, r)
	for top in lookout_marks():
		_peak(_shown.pixel_of(top.x, top.z) * scale, r)
	for den in home_marks():
		_den(_shown.pixel_of(den.x, den.z) * scale, r)
	for circle in hint_marks():
		var centre: Vector2 = circle.centre
		var px_radius: float = circle.radius * SETTINGS.image_size / _shown.span * scale
		_hint_circle(_shown.pixel_of(centre.x, centre.y) * scale, px_radius, circle.color)
	for mark in landmark_marks():
		var centre: Vector3 = mark.at
		_diamond(_shown.pixel_of(centre.x, centre.z) * scale, r, mark.color)
	var friend := companion_mark()
	if friend != Vector3.INF:
		_heart(_shown.pixel_of(friend.x, friend.z) * scale, r)
	var tip := _shown.pixel_of(at.x, at.z) * scale
	var forward := player_direction()
	var side := Vector2(-forward.y, forward.x)
	var arrow := PackedVector2Array(
		[
			tip + forward * r * 1.4,
			tip - forward * r + side * r * 0.9,
			tip - forward * r * 0.4,
			tip - forward * r - side * r * 0.9,
		]
	)
	_overlay.draw_colored_polygon(arrow, SETTINGS.player_color)
	_overlay.draw_polyline(arrow + PackedVector2Array([arrow[0]]), Color.BLACK, 2.0, true)
	var points := compass_points(_overlay.size)
	for letter: String in points:
		_letter(points[letter], letter)


## Where the compass letters go on a map of [param size] (pixels): the middle of each edge.
static func compass_points(size: Vector2) -> Dictionary[String, Vector2]:
	var inset := SETTINGS.compass_inset
	return {
		"N": Vector2(size.x * 0.5, inset),
		"E": Vector2(size.x - inset, size.y * 0.5),
		"S": Vector2(size.x * 0.5, size.y - inset),
		"W": Vector2(inset, size.y * 0.5),
	}


## Explored hamlets within the map's span (absolute well positions).
func hamlet_marks() -> PackedVector3Array:
	var out := PackedVector3Array()
	if world == null or world.hamlets == null or world.exploration == null:
		return out
	var at := _player_absolute()
	for hamlet in world.hamlets.hamlets_near(at, SETTINGS.spans[_zoom] * 0.75):
		if world.exploration.explored.is_explored(hamlet.centre.x, hamlet.centre.z):
			out.append(hamlet.centre)
	return out


## Lookouts climbed (absolute tops; Phase 21).
func lookout_marks() -> Array[Vector3]:
	if world == null or world.exploration == null:
		return []
	return world.exploration.explored.lookout_marks()


## The home den, if the fox has one (its absolute position; Phase 21).
func home_marks() -> Array[Vector3]:
	if world == null or world.dens == null or not world.dens.home.has_home():
		return []
	return [world.dens.home.at]


## Island treasures found (absolute positions; Phase 19), from the journal.
func island_marks() -> PackedVector3Array:
	if world == null or world.encounters == null:
		return PackedVector3Array()
	return world.encounters.journal.island_positions()


## Landmarks found (Phase 21), from the journal: [code]{at: Vector3, color: Color}[/code] each
## (absolute position, the kind's colour).
func landmark_marks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if world == null or world.encounters == null:
		return out
	var kinds := world.streamer.terrain.landmarks if world.streamer != null else null
	for found in world.encounters.journal.landmarks_found():
		var kind := kinds.find_kind(found.kind) if kinds != null else null
		out.append({"at": found.at, "color": kind.color if kind != null else Color.WHITE})
	return out


## Hints at landmarks not found yet (Phase 21), from the journal: [code]{centre: Vector2,
## radius: float, color: Color}[/code] each (the circle's absolute x, z and radius in metres,
## the kind's colour).
func hint_marks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if world == null or world.encounters == null:
		return out
	var kinds := world.streamer.terrain.landmarks if world.streamer != null else null
	var journal := world.encounters.journal
	for hint in journal.hints.open(journal):
		var kind := kinds.find_kind(hint.kind) if kinds != null else null
		(
			out
			. append(
				{
					"centre": hint.centre,
					"radius": hint.radius,
					"color": kind.color if kind != null else Color.WHITE,
				}
			)
		)
	return out


## Where the companion is (absolute) while it is not with the fox, for example waiting on a
## shore; [constant Vector3.INF] otherwise.
func companion_mark() -> Vector3:
	if world == null or world.companions == null or world.companions.companion() == null:
		return Vector3.INF
	var friend := world.companions.companion()
	if friend.horizontal_distance_to(world.animal.global_position) <= SETTINGS.companion_apart:
		return Vector3.INF
	return GameState.absolute_position(friend.global_position)


# A compass letter on a dark disc, so it reads over land, snow and fog alike.
func _letter(at: Vector2, letter: String) -> void:
	var tint := CompassStrip.NORTH_TINT if letter == "N" else Color.WHITE
	var font := ThemeDB.fallback_font
	var size := roundi(SETTINGS.compass_inset)
	var width := font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	_overlay.draw_circle(at, SETTINGS.compass_inset * 0.75, Color(0.1, 0.09, 0.08, 0.65))
	var corner := at + Vector2(-width * 0.5, size * 0.36)
	_overlay.draw_string(font, corner, letter, HORIZONTAL_ALIGNMENT_LEFT, -1, size, tint)


# A heart: the companion.
func _heart(at: Vector2, r: float) -> void:
	var shape := PackedVector2Array()
	for i in 24:
		var t := TAU * i / 24.0
		var y := 13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t)
		shape.append(at + Vector2(16.0 * pow(sin(t), 3.0), -y) * r / 16.0)
	_overlay.draw_colored_polygon(shape, SETTINGS.companion_color)
	_overlay.draw_polyline(shape + PackedVector2Array([shape[0]]), Color.WHITE, 1.5, true)


# A soft circle in [param color] with a "?" in its middle: a landmark is somewhere inside.
func _hint_circle(at: Vector2, radius: float, color: Color) -> void:
	var r := maxf(radius, SETTINGS.marker_size * 0.6)
	var inside := Rect2(Vector2.ZERO, _overlay.size).grow(r)
	if not inside.has_point(at):
		return
	var fill := color
	fill.a = 0.18
	_overlay.draw_circle(at, r, fill)
	_overlay.draw_arc(at, r, 0.0, TAU, 48, color.darkened(0.2), 2.0, true)
	var font := ThemeDB.fallback_font
	var size := int(clampf(r * 0.9, 14.0, 28.0))
	var text_size := font.get_string_size("?", HORIZONTAL_ALIGNMENT_CENTER, -1, size)
	var corner := at + Vector2(-text_size.x * 0.5, text_size.y * 0.3)
	_overlay.draw_string(font, corner, "?", HORIZONTAL_ALIGNMENT_CENTER, -1, size, Color.BLACK)


# A low dome with a dark mouth: the home den.
func _den(at: Vector2, r: float) -> void:
	var dome := PackedVector2Array()
	for i in 9:
		dome.append(at + Vector2.from_angle(PI + PI * i / 8.0) * r * 0.9 + Vector2(0, r * 0.4))
	_overlay.draw_colored_polygon(dome, SETTINGS.den_color)
	_overlay.draw_polyline(dome + PackedVector2Array([dome[0]]), Color.WHITE, 1.5, true)
	_overlay.draw_circle(at + Vector2(0, r * 0.25), r * 0.3, Color(0.08, 0.06, 0.05))


# A small peak with a white edge: a lookout climbed.
func _peak(at: Vector2, r: float) -> void:
	var points := PackedVector2Array(
		[at + Vector2(0, -r), at + Vector2(r * 0.9, r * 0.7), at + Vector2(-r * 0.9, r * 0.7)]
	)
	_overlay.draw_colored_polygon(points, SETTINGS.lookout_color)
	_overlay.draw_polyline(points + PackedVector2Array([points[0]]), Color.WHITE, 1.5, true)


# A diamond in [param color].
func _diamond(at: Vector2, r: float, color: Color) -> void:
	var inside := Rect2(Vector2.ZERO, _overlay.size).grow(-r)
	if not inside.has_point(at):
		return
	var shape := PackedVector2Array(
		[
			at + Vector2(0, -r),
			at + Vector2(r * 0.7, 0),
			at + Vector2(0, r),
			at + Vector2(-r * 0.7, 0)
		]
	)
	_overlay.draw_colored_polygon(shape, color)
	_overlay.draw_polyline(shape + PackedVector2Array([shape[0]]), Color.BLACK, 2.0, true)


# A five-pointed star.
func _star(at: Vector2, r: float) -> void:
	var inside := Rect2(Vector2.ZERO, _overlay.size).grow(-r)
	if not inside.has_point(at):
		return
	var shape := PackedVector2Array()
	for i in 10:
		var reach := r * (0.85 if i % 2 == 0 else 0.38)
		shape.append(at + Vector2.from_angle(-PI * 0.5 + i * PI / 5.0) * reach)
	_overlay.draw_colored_polygon(shape, SETTINGS.island_color)
	_overlay.draw_polyline(shape + PackedVector2Array([shape[0]]), Color.BLACK, 2.0, true)


# A little house: a square with a roof.
func _house(at: Vector2, r: float) -> void:
	var inside := Rect2(Vector2.ZERO, _overlay.size).grow(-r)
	if not inside.has_point(at):
		return
	var shape := PackedVector2Array(
		[
			at + Vector2(-r * 0.6, r * 0.6),
			at + Vector2(-r * 0.6, -r * 0.1),
			at + Vector2(0.0, -r * 0.7),
			at + Vector2(r * 0.6, -r * 0.1),
			at + Vector2(r * 0.6, r * 0.6),
		]
	)
	_overlay.draw_colored_polygon(shape, SETTINGS.hamlet_color)
	_overlay.draw_polyline(shape + PackedVector2Array([shape[0]]), Color.BLACK, 2.0, true)


func _marker(at: Vector2, r: float, color: Color, square: bool) -> void:
	var inside := Rect2(Vector2.ZERO, _overlay.size).grow(-r)
	if not inside.has_point(at):
		return
	if square:
		_overlay.draw_rect(Rect2(at - Vector2.ONE * r * 0.7, Vector2.ONE * r * 1.4), color)
		_overlay.draw_rect(
			Rect2(at - Vector2.ONE * r * 0.7, Vector2.ONE * r * 1.4), Color.BLACK, false, 2.0
		)
	else:
		_overlay.draw_circle(at, r * 0.7, color)
		_overlay.draw_arc(at, r * 0.7, 0.0, TAU, 24, Color.BLACK, 2.0, true)
