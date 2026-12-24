## Tests for the journal screen in the game flow: J opens it paused and closes it, Esc closes it,
## the pause menu opens it, it is off in the main menu; the counter and the cards follow the
## journal (met animals show their name and line, the others a silhouette and where they live);
## the action is remappable; and the hint after the first animal met.
extends GdUnitTestSuite

const MAIN_SCENE: String = "res://scenes/main/main.tscn"
const TEST_DIR: String = "user://test_journal_saves"
const MAX_FRAMES: int = 1500
const JOURNAL: JournalSettings = preload("res://data/journal/journal.tres")

var _saved_dir: String
var _flow: GameFlow


func before_test() -> void:
	_saved_dir = SaveSystem.save_dir
	SaveSystem.save_dir = TEST_DIR
	SaveSystem.erase()


func after_test() -> void:
	InputDevice.set_gamepad(false)  # pad events in other suites switch it
	get_tree().paused = false
	if _flow != null and is_instance_valid(_flow):
		_flow.free()
	SaveSystem.erase()
	SaveSystem.save_dir = _saved_dir
	FloatingOrigin.reset()
	get_tree().auto_accept_quit = true


func _until(condition: Callable) -> bool:
	for i in MAX_FRAMES:
		await get_tree().process_frame
		if condition.call():
			return true
	return false


func _playing() -> GameFlow:
	_flow = load(MAIN_SCENE).instantiate() as GameFlow
	_flow.suppress_quit = true
	add_child(_flow)
	_flow.start_new_game(12345)
	var landed := await _until(
		func() -> bool: return _flow.world() != null and not _flow.world().spawner.is_parked()
	)
	assert_bool(landed).is_true()
	_flow.world().animal.get_node("%PlayerInput").set_physics_process(false)
	return _flow


func _press(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	Input.parse_input_event(event)
	await get_tree().process_frame
	await get_tree().process_frame


func test_j_opens_the_journal_paused_and_closes_it() -> void:
	var flow := await _playing()
	var journal := flow.journal_screen()
	await _press(&"journal")
	assert_bool(journal.visible).is_true()
	assert_bool(get_tree().paused).is_true()
	await _press(&"journal")
	assert_bool(journal.visible).is_false()
	assert_bool(get_tree().paused).is_false()
	await _press(&"journal")
	await _press(&"pause")  # Esc closes it (and does not open the pause menu)
	assert_bool(journal.visible).is_false()
	assert_bool(flow.pause_menu().visible).is_false()
	assert_bool(get_tree().paused).is_false()


func test_the_cards_follow_the_journal() -> void:
	var flow := await _playing()
	var met := flow.world().encounters.journal
	met.clear()
	met.discover(&"frog", 600.0, &"wetland")
	met.discover(&"deer", 700.0, &"forest")
	var journal := flow.journal_screen()
	journal.open()
	assert_str(journal.counter_text()).is_equal("2 / %d animals" % JOURNAL.entries.size())
	var frog := journal.card_texts(&"frog")
	assert_str(frog.name).is_equal("Frog")
	assert_str(frog.blurb).is_equal(JOURNAL.entry(&"frog").blurb)
	assert_str(frog.biomes).contains("Wetland")
	assert_bool(frog.silhouette).is_false()
	var heron := journal.card_texts(&"heron")  # not met yet: a silhouette, and where to look
	assert_str(heron.name).is_equal("???")
	assert_str(heron.blurb).is_equal("")
	assert_str(heron.biomes).is_equal("Lives in: River Valley, Wetland")
	assert_bool(heron.silhouette).is_true()
	assert_object(journal.card_hearts(&"frog")).is_null()  # only wild herds make friends
	assert_bool(journal.card_hearts(&"deer").visible).is_true()
	assert_float(journal.card_hearts(&"deer").value).is_equal(0.0)
	assert_bool(journal.card_hearts(&"wolf").visible).is_false()  # not met yet
	flow.world().friends.friendship.greeted(&"deer", 700.0)
	journal.refresh()
	assert_float(journal.card_hearts(&"deer").value).is_equal_approx(0.05, 1e-4)
	assert_bool(await _until(func() -> bool: return not journal.is_loading())).is_true()
	for entry in JOURNAL.entries:  # every portrait rendered (blank headless) and kept
		assert_object(PortraitStudio.cached(entry.id)).is_not_null()
	journal.close()


func test_the_biomes_tab_shows_the_visited_biomes_and_the_area_explored() -> void:
	var flow := await _playing()
	var met := flow.world().encounters.journal
	met.clear()
	met.visit_biome(&"meadow", 600.0, Vector3.ZERO)  # day 1
	met.visit_biome(&"wetland", GameState.DAY_MINUTES * 2.0 + 30.0, Vector3(2500, 0, 0))  # day 3
	met.discover(&"frog", 3000.0, &"wetland")
	var journal := flow.journal_screen()
	journal.open()
	assert_int(journal.current_tab()).is_equal(0)
	assert_bool(journal.atlas().visible).is_false()
	journal.show_tab(1)
	assert_bool(journal.atlas().visible).is_true()
	var atlas := journal.atlas()
	var table := flow.world().streamer.terrain.biomes
	assert_str(atlas.counter_text()).is_equal("2 / %d biomes" % table.biomes.size())
	var wetland := atlas.card_texts(&"wetland")
	assert_str(wetland.name).is_equal("Wetland")
	assert_str(wetland.visit).is_equal("First visited: day 3")
	var lives := 0
	for entry in JOURNAL.entries:
		lives += int(entry.biome_ids(table).has(&"wetland"))
	assert_str(wetland.met).is_equal("Animals met here: 1 / %d" % lives)
	assert_bool(wetland.greyed).is_false()
	var hills := atlas.card_texts(&"hills")  # not visited yet
	assert_str(hills.name).is_equal("???")
	assert_str(hills.visit).is_equal("")
	assert_bool(hills.greyed).is_true()
	var km2 := flow.world().exploration.explored.area() / 1.0e6
	assert_str(atlas.explored_text()).is_equal("Explored: %.2f km²" % km2)
	journal.close()
	var card: DiscoveryCard = flow.world().get_node("DiscoveryCard")
	assert_object(card.terrain).is_not_null()  # the world gives the card its biomes


func test_the_finds_tab_lists_the_kinds_by_biome() -> void:
	var flow := await _playing()
	var met := flow.world().encounters.journal
	met.clear()
	met.finds.collect("4,5", &"pine_cone", 100.0)
	met.finds.collect("4,6", &"pine_cone", 120.0)
	var journal := flow.journal_screen()
	journal.open()
	journal.show_tab(3)
	var page := journal.finds_page()
	assert_bool(page.visible).is_true()
	assert_bool(journal.travel_page().visible).is_false()
	var kinds := JournalScreen.FINDS.kinds.size()
	assert_str(page.counter_text()).is_equal("1 / %d kinds of finds" % kinds)
	assert_str(page.line_text(&"forest")).contains("Pine cone ×2")
	assert_str(page.line_text(&"forest")).contains("??? · rare")  # the owl feather
	assert_str(page.line_text(&"desert")).not_contains("×")
	journal.close()


func test_q_e_and_the_arrows_switch_tabs() -> void:
	var flow := await _playing()
	var journal := flow.journal_screen()
	journal.open()
	var steps := [
		[KEY_E, 1],
		[KEY_E, 2],
		[KEY_E, 3],
		[KEY_E, 0],
		[KEY_Q, 3],
		[KEY_Q, 2],
		[KEY_Q, 1],
		[KEY_Q, 0]
	]
	for step: Array in steps:  # it wraps round both ways
		var key := InputEventKey.new()
		key.physical_keycode = step[0]
		key.pressed = true
		Input.parse_input_event(key)
		await get_tree().process_frame
		await get_tree().process_frame
		assert_int(journal.current_tab()).is_equal(step[1])
	await _press(&"ui_right")
	assert_int(journal.current_tab()).is_equal(1)
	await _press(&"ui_left")
	assert_int(journal.current_tab()).is_equal(0)
	(journal.find_child("BiomesTab", true, false) as Button).pressed.emit()
	assert_int(journal.current_tab()).is_equal(1)
	journal.close()


func test_gamepad_tabs_scroll_and_b_closes() -> void:
	var flow := await _playing()
	var journal := flow.journal_screen()
	journal.open()
	await _pad(JOY_BUTTON_RIGHT_SHOULDER)
	assert_int(journal.current_tab()).is_equal(1)
	await _pad(JOY_BUTTON_DPAD_LEFT)  # also the journal button: while open it is "previous tab"
	assert_bool(journal.visible).is_true()
	assert_int(journal.current_tab()).is_equal(0)
	var scroll := journal.find_child("Cards", true, false) as ScrollContainer
	await _pad(JOY_BUTTON_DPAD_DOWN)
	await get_tree().process_frame
	assert_int(scroll.scroll_vertical).is_greater(0)
	await _pad(JOY_BUTTON_B)
	assert_bool(journal.visible).is_false()
	assert_bool(get_tree().paused).is_false()
	assert_bool(flow.pause_menu().visible).is_false()


func _pad(button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = true
	Input.parse_input_event(event)
	var release := event.duplicate() as InputEventJoypadButton
	release.pressed = false
	Input.parse_input_event(release)
	await get_tree().process_frame
	await get_tree().process_frame


func test_the_pause_menu_opens_it_and_the_main_menu_does_not() -> void:
	var flow := await _playing()
	await _press(&"pause")
	flow.pause_menu().journal_requested.emit()
	await get_tree().process_frame
	assert_bool(flow.journal_screen().visible).is_true()
	assert_bool(flow.pause_menu().visible).is_false()
	flow.journal_screen().close()
	flow.show_menu()
	await get_tree().process_frame
	await _press(&"journal")
	assert_bool(flow.journal_screen().visible).is_false()  # nothing to show from the menu


func test_the_journal_key_is_remappable_and_hinted_after_the_first_animal() -> void:
	assert_bool(Settings.REMAPPABLE.has(&"journal")).is_true()
	assert_bool(HintDirector.ORDER.has(&"journal")).is_true()
	var hints: HintSettings = load("res://data/ui/hints.tres")
	assert_str(hints.texts[&"journal"]).contains("{journal}")
