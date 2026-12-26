## Tests for the compass at the top of the screen: headings, where the points lie on it, that it
## agrees with the words of the discovery cards, and the setting that hides it.
extends GdUnitTestSuite

var _saved: StringName


func before_test() -> void:
	_saved = Settings.compass


func after_test() -> void:
	Settings.compass = _saved


func test_headings_run_clockwise_from_north() -> void:
	assert_float(CompassStrip.heading_of(Vector3(0, 0, -1))).is_equal_approx(0.0, 1e-5)
	assert_float(CompassStrip.heading_of(Vector3(1, 0, 0))).is_equal_approx(PI / 2, 1e-5)
	assert_float(CompassStrip.heading_of(Vector3(0, -0.5, 1))).is_equal_approx(PI, 1e-5)
	assert_float(CompassStrip.heading_of(Vector3(-1, 0, 0))).is_equal_approx(PI * 1.5, 1e-5)


func test_points_agree_with_the_words_of_the_cards() -> void:
	var words := {"N": "north", "SE": "south-east", "W": "west", "NW": "north-west"}
	for point: String in words:
		var angle := CompassStrip.POINTS.find(point) * TAU / 8.0
		var to := Vector3(sin(angle), 0, -cos(angle)) * 100.0
		assert_str(LandmarkHinter.direction(Vector3.ZERO, to)).is_equal(words[point])
		assert_float(CompassStrip.heading_of(to)).is_equal_approx(angle, 1e-4)


func test_points_slide_past_the_middle() -> void:
	assert_float(CompassStrip.place_of(0.0, 0.0)).is_equal_approx(0.0, 1e-5)
	# Looking north, east is at the right end and west at the left; south is out of sight.
	assert_float(CompassStrip.place_of(PI / 2, 0.0)).is_equal_approx(1.0, 1e-5)
	assert_float(CompassStrip.place_of(PI * 1.5, 0.0)).is_equal_approx(-1.0, 1e-5)
	assert_float(absf(CompassStrip.place_of(PI, 0.0))).is_greater(1.0)
	# Across north, from north-west to north-east, nothing jumps.
	assert_float(CompassStrip.place_of(0.0, TAU - PI / 4)).is_equal_approx(0.5, 1e-5)
	assert_float(CompassStrip.place_of(0.0, PI / 4)).is_equal_approx(-0.5, 1e-5)


func test_it_follows_the_camera_and_the_setting() -> void:
	Settings.compass = &"on"
	var camera: Camera3D = auto_free(Camera3D.new())
	add_child(camera)
	var strip: CompassStrip = auto_free(CompassStrip.new())
	strip.camera = camera
	add_child(strip)
	assert_bool(strip.is_showing()).is_true()
	assert_float(strip.heading()).is_equal_approx(0.0, 1e-4)
	camera.global_basis = Basis(Vector3.UP, -PI / 2)  # a turn to the right: east
	strip.update()
	assert_float(strip.heading()).is_equal_approx(PI / 2, 1e-4)
	await get_tree().process_frame  # draws without errors
	Settings.compass = &"off"
	strip.update()
	assert_bool(strip.is_showing()).is_false()
