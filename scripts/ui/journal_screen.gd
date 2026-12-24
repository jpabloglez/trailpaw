class_name JournalScreen
extends CanvasLayer
## The animal journal (the [code]journal[/code] action, J): a card per animal of the world, in
## journal order, under a count of those met. Met animals show their figure, name, the biomes
## they live in and a short line; the others a dark silhouette, "???" and where to look for them.
## Met wild species also show how much they trust the fox (a [HeartRow], Phase 23).
## Opening it pauses the world; J, Esc or the gamepad's Menu or B close it, and up / down
## (arrows, D-pad, left stick) scroll the cards. Portraits are rendered by a
## [PortraitStudio] one at a time on the first opening and kept for the session. Built in code.
## [br][br]
## Four tabs: Animals (the cards above), Biomes (a [BiomeAtlasPage], Phase 16b), Travel (a
## [TravelPage], Phase 21) and Finds (a [FindsPage], Phase 21), switched by their buttons,
## Q / E, the left and right arrows (D-pad, left stick) or LB / RB.
## [br][br]
## Budget: nothing while closed; on the first opening one portrait render per frame.

## The journal's entries.
const SETTINGS: JournalSettings = preload("res://data/journal/journal.tres")
## The kinds of finds.
const FINDS: FindSettings = preload("res://data/world/finds.tres")
## Size of a card and of its portrait (px).
const CARD_WIDTH: float = 238.0
const PORTRAIT: int = 132
## Cards per row.
const COLUMNS: int = 5
## Tint of an animal not met yet (its figure as a silhouette).
const SILHOUETTE: Color = Color(0.0, 0.0, 0.0, 0.75)
## Pixels the cards scroll per up / down press.
const SCROLL_STEP: int = 160
## The tabs, in order.
const TABS: PackedStringArray = ["Animals", "Biomes", "Travel", "Finds"]

## Whether J opens the journal (off while in the main menu).
var enabled: bool = false
## The world being played (set by [GameFlow]).
var world: WorldController

var _root: Control
var _tab: int = 0
var _tab_buttons: Array[Button] = []
var _animals: VBoxContainer
var _atlas: BiomeAtlasPage
var _travel: TravelPage
var _finds: FindsPage
var _counter: Label
var _scroll: ScrollContainer
var _cards: Dictionary[StringName, Dictionary] = {}  # id → {portrait, name, biomes, blurb, hearts}
var _studio: PortraitStudio
var _loading: bool = false
var _stick := StickPress.new()


func _ready() -> void:
	layer = 55
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var box := MenuStyle.centred_box(_root, "JournalPage")
	box.add_child(MenuStyle.label("Journal", 36))
	box.add_child(_tab_bar())
	_animals = VBoxContainer.new()
	_animals.name = "AnimalsPage"
	box.add_child(_animals)
	_counter = MenuStyle.label("", 20, "Counter")
	_animals.add_child(_counter)
	_scroll = ScrollContainer.new()
	_scroll.name = "Cards"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_animals.add_child(_scroll)
	_atlas = BiomeAtlasPage.new()
	box.add_child(_atlas)
	_travel = TravelPage.new()
	box.add_child(_travel)
	_finds = FindsPage.new()
	box.add_child(_finds)
	show_tab(0)
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override(&"h_separation", 12)
	grid.add_theme_constant_override(&"v_separation", 12)
	_scroll.add_child(grid)
	for entry in SETTINGS.entries:
		grid.add_child(_card(entry))
	_studio = PortraitStudio.new()
	_studio.name = "Studio"
	_studio.size = Vector2i.ONE * PORTRAIT * 2  # rendered at twice the size, shown smoothly
	_studio.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_studio)
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	# While open, navigation wins over the journal action: its default pad button (D-pad left)
	# is also "previous tab".
	var tab_step := _tab_step(event) if visible else 0
	var scroll_step := _scroll_step(event) if visible else 0
	if tab_step != 0:
		show_tab(posmod(_tab + tab_step, TABS.size()))
		get_viewport().set_input_as_handled()
	elif scroll_step != 0:
		_scroll.scroll_vertical += scroll_step * SCROLL_STEP
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"journal"):
		if visible:
			close()
		else:
			open()
		get_viewport().set_input_as_handled()
	elif visible and (event.is_action_pressed(&"pause") or event.is_action_pressed(&"ui_cancel")):
		close()
		get_viewport().set_input_as_handled()


## Pauses the world and shows the journal.
func open() -> void:
	if world == null:
		return
	visible = true
	MenuStyle.fade_in(_root)
	get_tree().paused = true
	EventBus.journal_opened.emit()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var height := _root.get_viewport_rect().size.y
	_scroll.custom_minimum_size = Vector2(
		(CARD_WIDTH + 12.0) * COLUMNS, minf(820.0, maxf(240.0, height - 230.0))
	)
	refresh()
	_load_portraits()


## Hides the journal and resumes the world.
func close() -> void:
	visible = false
	get_tree().paused = false


## Fills every card from the journal (met or not).
func refresh() -> void:
	var met := _journal()
	var count := 0
	for entry in SETTINGS.entries:
		var seen := met != null and met.is_seen(entry.id)
		count += int(seen)
		var card := _cards[entry.id]
		(card.name as Label).text = entry.display_name if seen else "???"
		(card.blurb as Label).text = entry.blurb if seen else ""
		var lives := (
			entry.lives_in if not entry.lives_in.is_empty() else ", ".join(_biome_names(entry))
		)
		(card.biomes as Label).text = "Lives in: " + lives
		var hearts := card.hearts as HeartRow
		if hearts != null:
			hearts.visible = seen
			hearts.value = _trust(entry)
		var portrait := card.portrait as TextureRect
		portrait.texture = PortraitStudio.cached(entry.id)
		portrait.self_modulate = Color.WHITE if seen else SILHOUETTE
	_counter.text = "%d / %d animals" % [count, SETTINGS.entries.size()]
	var explored: ExploredMap = null
	if world != null and world.exploration != null:
		explored = world.exploration.explored
	_atlas.refresh(_biome_table(), met, SETTINGS, explored)
	var table := _biome_table()
	var trip: TravelLog = null
	if world != null and world.travel != null:
		trip = world.travel.trip
	_travel.refresh(
		trip, met, SETTINGS, table.biomes.size() if table != null else 0, GameState.game_minutes
	)
	_finds.refresh(FINDS, met.finds if met != null else null, table)


## Shows tab [param index] (0 Animals, 1 Biomes, 2 Travel, 3 Finds).
func show_tab(index: int) -> void:
	_tab = index
	_animals.visible = index == 0
	_atlas.visible = index == 1
	_travel.visible = index == 2
	_finds.visible = index == 3
	for i in _tab_buttons.size():
		_tab_buttons[i].set_pressed_no_signal(i == index)


## The tab shown (0 Animals, 1 Biomes, 2 Travel, 3 Finds).
func current_tab() -> int:
	return _tab


## The Biomes tab.
func atlas() -> BiomeAtlasPage:
	return _atlas


## The Travel tab.
func travel_page() -> TravelPage:
	return _travel


## The Finds tab.
func finds_page() -> FindsPage:
	return _finds


## The counter's text.
func counter_text() -> String:
	return _counter.text


## What the card of [param id] shows: name, biomes, blurb, and whether it is a silhouette.
func card_texts(id: StringName) -> Dictionary:
	var card := _cards[id]
	return {
		"name": (card.name as Label).text,
		"biomes": (card.biomes as Label).text,
		"blurb": (card.blurb as Label).text,
		"silhouette": (card.portrait as TextureRect).self_modulate != Color.WHITE,
	}


## The hearts on the card of [param id], or null for animals that cannot be befriended.
func card_hearts(id: StringName) -> HeartRow:
	return _cards[id].hearts as HeartRow


## Whether portraits are still being rendered.
func is_loading() -> bool:
	return _loading


# Renders the portraits not cached yet, one per frame, showing each as soon as it is ready.
func _load_portraits() -> void:
	if _loading:
		return
	_loading = true
	for entry in SETTINGS.entries:
		if PortraitStudio.cached(entry.id) != null:
			continue
		var texture: Texture2D = await _studio.snapshot(entry)
		(_cards[entry.id].portrait as TextureRect).texture = texture
	_studio.show_entry(null)
	_loading = false


func _tab_bar() -> Control:
	var bar := HBoxContainer.new()
	bar.name = "Tabs"
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override(&"separation", 12)
	for i in TABS.size():
		var tab := MenuStyle.button(TABS[i], TABS[i] + "Tab")
		tab.toggle_mode = true
		tab.pressed.connect(show_tab.bind(i))
		bar.add_child(tab)
		_tab_buttons.append(tab)
	return bar


# −1 / +1 when [param event] asks for the previous / next tab (Q / E, left / right, LB / RB),
# else 0.
func _tab_step(event: InputEvent) -> int:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo:
		if key.physical_keycode == KEY_Q:
			return -1
		if key.physical_keycode == KEY_E:
			return 1
	if _stick.pressed(event, &"ui_left"):
		return -1
	if _stick.pressed(event, &"ui_right"):
		return 1
	return MenuStyle.shoulder_step(event)


# −1 / +1 when [param event] asks to scroll the cards up / down, else 0.
func _scroll_step(event: InputEvent) -> int:
	if _stick.pressed(event, &"ui_up"):
		return -1
	if _stick.pressed(event, &"ui_down"):
		return 1
	return 0


func _card(entry: JournalEntry) -> Control:
	var panel := PanelContainer.new()
	panel.name = String(entry.id)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.22, 0.27, 0.21)  # opaque: the world must not show through
	style.set_corner_radius_all(10)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override(&"panel", style)
	panel.custom_minimum_size.x = CARD_WIDTH
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 4)
	panel.add_child(column)
	var portrait := TextureRect.new()
	portrait.name = "Portrait"
	portrait.custom_minimum_size = Vector2.ONE * PORTRAIT
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	column.add_child(portrait)
	var name := MenuStyle.label("", 22, "Name")
	column.add_child(name)
	var hearts: HeartRow = null
	if entry.source == JournalEntry.Source.FAUNA:
		hearts = HeartRow.new()
		hearts.name = "Hearts"
		column.add_child(hearts)
	var biomes := _small(14, "Biomes")
	biomes.modulate = Color(0.85, 0.92, 0.75)
	column.add_child(biomes)
	var blurb := _small(14, "Blurb")
	column.add_child(blurb)
	_cards[entry.id] = {
		"portrait": portrait, "name": name, "biomes": biomes, "blurb": blurb, "hearts": hearts
	}
	return panel


func _small(size: int, node_name: String) -> Label:
	var label := MenuStyle.label("", size, node_name)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = CARD_WIDTH - 20.0
	return label


func _biome_names(entry: JournalEntry) -> PackedStringArray:
	var names := PackedStringArray()
	var table := _biome_table()
	if table == null:
		return names
	for id in entry.biome_ids(table):
		for biome in table.biomes:
			if biome.id == id:
				names.append(biome.display_name)
	return names


func _journal() -> AnimalJournal:
	if world == null or world.encounters == null:
		return null
	return world.encounters.journal


# How much the species of [param entry] trusts the fox (0…1).
func _trust(entry: JournalEntry) -> float:
	if world == null or world.friends == null:
		return 0.0
	var species := entry.animal as FaunaSpecies
	return world.friends.friendship.trust(species.id) / Friendship.MAX_TRUST


func _biome_table() -> BiomeTable:
	if world == null or world.streamer == null or world.streamer.terrain == null:
		return null
	return world.streamer.terrain.biomes
