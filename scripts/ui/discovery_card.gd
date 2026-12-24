class_name DiscoveryCard
extends CanvasLayer
## The new-animal card: when [code]EventBus.animal_discovered[/code] fires, a card slides in from
## the right edge with the animal turning in a [PortraitStudio], its name and "New!", and a soft
## chime; it stays a few seconds and slides away by itself. Discoveries arriving while a card
## is out wait their turn. It never pauses the game, and while the game is paused (a menu, the
## map) it hides and its timing stops. Built in code.
## [br][br]
## A first visit to a biome ([code]EventBus.biome_discovered[/code], Phase 16b) gets the same
## card with a swatch of its ground colours instead of a figure, and "New biome!". So does an
## island treasure found ([code]EventBus.island_discovered[/code], Phase 19): a golden swatch
## and "Island treasure!". And a travel milestone ([code]EventBus.travel_milestone[/code],
## Phase 21): a trail-coloured swatch, "Milestone!" or "Farther than ever!", and the distance.
## A landmark found ([code]EventBus.landmark_discovered[/code], Phase 21): its colour, its name
## and "Landmark!". A landmark hinted at ([code]EventBus.landmark_hinted[/code]): how it was
## hinted ("Seen far away", "Heard in a hamlet", "A strange scent"), its name and where.
## A lookout used ([code]EventBus.lookout_used[/code]): a sky-blue swatch, "Lookout!", and how
## many places it circled on the map. The first find of a kind
## ([code]EventBus.find_collected[/code]): its colour, its name and "New find!". A den made
## home ([code]EventBus.den_chosen[/code]): an earthy swatch, "A home!" (or "A new home!" when
## it moved) and what the den does. A species that trusts the fox more
## ([code]EventBus.friendship_tier_reached[/code], Phase 23): the animal, and "A new friend!"
## or "Getting to know you".

## What a queued card shows.
enum Card { ANIMAL, BIOME, ISLAND, TRAVEL, LANDMARK, HINT, LOOKOUT, FIND, DEN, FRIEND }

## Swatch of an island treasure's card.
const ISLAND_SWATCH: Color = Color(0.95, 0.78, 0.3)
## Swatch of a travel milestone's card.
const TRAVEL_SWATCH: Color = Color(0.72, 0.55, 0.36)
## Swatch of a lookout's card.
const LOOKOUT_SWATCH: Color = Color(0.55, 0.72, 0.88)
## Swatch of a den's card.
const DEN_SWATCH: Color = Color(0.55, 0.36, 0.2)
## How a hint came, by source.
const HINT_HEADERS: Dictionary = {
	&"sight": "Seen far away", &"hamlet": "Heard in a hamlet", &"sniff": "A strange scent"
}

## Timings and look.
@export var settings: DiscoveryCardSettings
## The journal's entries (names and figures).
@export var journal: JournalSettings
## The biomes (names and colours of the biome cards).
@export var terrain: TerrainSettings
## The kinds of finds (names and colours of their cards).
@export var finds: FindSettings

## Card currently out (its entry or biome id), or empty.
var showing: StringName = &""
## Whether the card out is a biome's.
var showing_biome: bool = false
## Whether the card out is an island treasure's.
var showing_island: bool = false

var _queue: Array[StringName] = []
var _cards: Array[Card] = []  # per queued id: what its card shows
var _travel_headers: Array[String] = []  # per queued travel card, in order
var _hint_texts: Array[PackedStringArray] = []  # per queued hint card: header, line
var _lookout_lines: Array[String] = []  # per queued lookout card
var _den_headers: Array[String] = []  # per queued den card
var _friend_tiers: Array[int] = []  # per queued friendship card
var _new: Label
var _hint: Label
var _figure: Control
var _swatch: ColorRect
var _panel: PanelContainer
var _name: Label
var _studio: PortraitStudio
var _chime: AudioStreamPlayer
var _tween: Tween


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS  # to hide while paused; the tween itself stops
	_build()
	_panel.visible = false
	EventBus.animal_discovered.connect(enqueue)
	EventBus.biome_discovered.connect(enqueue_biome)
	EventBus.island_discovered.connect(enqueue_island)
	EventBus.travel_milestone.connect(enqueue_milestone)
	EventBus.landmark_discovered.connect(enqueue_landmark)
	EventBus.landmark_hinted.connect(enqueue_hint)
	EventBus.lookout_used.connect(enqueue_lookout)
	EventBus.find_collected.connect(enqueue_find)
	EventBus.den_chosen.connect(enqueue_den)
	EventBus.friendship_tier_reached.connect(enqueue_friend)


func _process(_delta: float) -> void:
	_panel.visible = showing != &"" and not get_tree().paused


## Shows the card of entry [param id] now, or after the cards already waiting.
func enqueue(id: StringName) -> void:
	if journal.entry(id) == null:
		return
	_queue.append(id)
	_cards.append(Card.ANIMAL)
	if showing == &"":
		_next()


## Shows the card of biome [param id] now, or after the cards already waiting.
func enqueue_biome(id: StringName) -> void:
	if _biome(id) == null:
		return
	_queue.append(id)
	_cards.append(Card.BIOME)
	if showing == &"":
		_next()


## Shows the card of an island treasure of [param kind] ([enum IslandPlan.Treasure]) now, or
## after the cards already waiting.
func enqueue_island(kind: int) -> void:
	if kind < 0 or kind >= IslandPlan.NAMES.size():
		return
	_queue.append(StringName(str(kind)))
	_cards.append(Card.ISLAND)
	if showing == &"":
		_next()


## Shows the card of a travel milestone ([param kind]: [constant TravelLog.TRAVELLED] or
## [constant TravelLog.FARTHEST], [param km] its distance) now, or after the cards waiting.
func enqueue_milestone(kind: StringName, km: float) -> void:
	var distance := TravelPage.distance_text(km * 1000.0)
	if kind == TravelLog.TRAVELLED:
		_queue.append(StringName("%s travelled" % distance))
		_travel_headers.append("Milestone!")
	elif kind == TravelLog.FARTHEST:
		_queue.append(StringName("%s from home" % distance))
		_travel_headers.append("Farther than ever!")
	else:
		return
	_cards.append(Card.TRAVEL)
	if showing == &"":
		_next()


## Shows the card of a landmark of kind [param kind_id] now, or after the cards waiting.
func enqueue_landmark(kind_id: StringName) -> void:
	if _landmark_kind(kind_id) == null:
		return
	_queue.append(kind_id)
	_cards.append(Card.LANDMARK)
	if showing == &"":
		_next()


## Shows the card of a hint at a landmark of kind [param kind_id] ([param source]: sight,
## hamlet or sniff; [param direction] a compass point) now, or after the cards waiting.
func enqueue_hint(kind_id: StringName, source: StringName, direction: String) -> void:
	if _landmark_kind(kind_id) == null or not HINT_HEADERS.has(source):
		return
	_queue.append(kind_id)
	_cards.append(Card.HINT)
	_hint_texts.append(
		PackedStringArray([HINT_HEADERS[source], "To the %s · circled on your map" % direction])
	)
	if showing == &"":
		_next()


## Shows the card of a lookout used ([param key]) that circled [param hinted] landmarks now,
## or after the cards waiting.
func enqueue_lookout(key: String, hinted: int) -> void:
	_queue.append(StringName("lookout %s" % key))
	_cards.append(Card.LOOKOUT)
	if hinted <= 0:
		_lookout_lines.append("The land around is on your map")
	elif hinted == 1:
		_lookout_lines.append("1 place circled on your map")
	else:
		_lookout_lines.append("%d places circled on your map" % hinted)
	if showing == &"":
		_next()


## Shows the card of a find of kind [param kind_id] now, or after the cards waiting — only the
## [param first] of its kind.
func enqueue_find(kind_id: StringName, first: bool) -> void:
	if not first or _find_kind(kind_id) == null:
		return
	_queue.append(kind_id)
	_cards.append(Card.FIND)
	if showing == &"":
		_next()


## Shows the card of the den [param key] made home ([param moved] from another) now, or after
## the cards waiting.
func enqueue_den(key: String, moved: bool) -> void:
	_queue.append(StringName("den %s" % key))
	_cards.append(Card.DEN)
	_den_headers.append("A new home!" if moved else "A home!")
	if showing == &"":
		_next()


## Shows the card of species [param species_id] reaching [param tier] ([enum Friendship.Tier])
## now, or after the cards waiting.
func enqueue_friend(species_id: StringName, tier: int) -> void:
	var entry := journal.species_entry(species_id)
	if entry == null or tier <= Friendship.Tier.STRANGER:
		return
	_queue.append(entry.id)
	_cards.append(Card.FRIEND)
	_friend_tiers.append(tier)
	if showing == &"":
		_next()


## Entries waiting for their card.
func waiting() -> int:
	return _queue.size()


## Text of the name on the card.
func shown_name() -> String:
	return _name.text


func _next() -> void:
	if _queue.is_empty():
		showing = &""
		showing_biome = false
		showing_island = false
		_studio.show_entry(null)
		return
	showing = _queue.pop_front()
	var card: Card = _cards.pop_front()
	showing_biome = card == Card.BIOME
	showing_island = card == Card.ISLAND
	_figure.visible = card == Card.ANIMAL or card == Card.FRIEND
	_swatch.visible = not _figure.visible
	_new.text = [
		"New!",
		"New biome!",
		"Island treasure!",
		"",
		"Landmark!",
		"",
		"Lookout!",
		"New find!",
		"",
		""
	][card]
	_hint.text = [
		"Added to your journal",
		"Added to your atlas",
		"Marked on your map",
		"Added to your travel log",
		"Marked on your map",
		"",
		"",
		"Added to your finds",
		"Rest here to save · your finds wait here",
		"See your journal",
	][card]
	if card == Card.DEN:
		_new.text = _den_headers.pop_front()
		_name.text = "Your den"
		_swatch.color = DEN_SWATCH
		_studio.show_entry(null)
	elif card == Card.FIND:
		var kind := _find_kind(showing)
		_name.text = kind.display_name
		_swatch.color = kind.color
		_studio.show_entry(null)
	elif card == Card.LOOKOUT:
		_hint.text = _lookout_lines.pop_front()
		_name.text = "A view from the top"
		_swatch.color = LOOKOUT_SWATCH
		_studio.show_entry(null)
	elif card == Card.HINT:
		var texts: PackedStringArray = _hint_texts.pop_front()
		_new.text = texts[0]
		_hint.text = texts[1]
		var hinted := _landmark_kind(showing)
		_name.text = hinted.display_name
		_swatch.color = hinted.color.darkened(0.35)
		_studio.show_entry(null)
	elif card == Card.LANDMARK:
		var kind := _landmark_kind(showing)
		_name.text = kind.display_name
		_swatch.color = kind.color
		_studio.show_entry(null)
	elif card == Card.TRAVEL:
		_new.text = _travel_headers.pop_front()
		_name.text = String(showing)
		_swatch.color = TRAVEL_SWATCH
		_studio.show_entry(null)
	elif showing_island:
		_name.text = IslandPlan.NAMES[int(String(showing))]
		_swatch.color = ISLAND_SWATCH
		_studio.show_entry(null)
	elif showing_biome:
		var biome := _biome(showing)
		_name.text = biome.display_name
		_swatch.color = biome.ground_color_a
		_studio.show_entry(null)
	else:
		if card == Card.FRIEND:
			var friend: bool = _friend_tiers.pop_front() == Friendship.Tier.FRIEND
			_new.text = "A new friend!" if friend else "Getting to know you"
		var entry := journal.entry(showing)
		_name.text = entry.display_name
		_studio.show_entry(entry)
	_chime.play()
	var hidden_x := _panel.size.x + settings.margin.x + 8.0
	_panel.position.x = _shown_x() + hidden_x
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	_tween.set_pause_mode(Tween.TWEEN_PAUSE_STOP)  # waits while the game is paused
	_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_panel, ^"position:x", _shown_x(), settings.slide_in)
	_tween.tween_interval(settings.hold)
	_tween.set_ease(Tween.EASE_IN)
	_tween.tween_property(_panel, ^"position:x", _shown_x() + hidden_x, settings.slide_out)
	_tween.tween_callback(_next)


func _find_kind(id: StringName) -> FindKind:
	return finds.find_kind(id) if finds != null else null


func _landmark_kind(id: StringName) -> LandmarkKind:
	if terrain == null or terrain.landmarks == null:
		return null
	return terrain.landmarks.find_kind(id)


func _biome(id: StringName) -> BiomeDefinition:
	if terrain == null or terrain.biomes == null:
		return null
	for biome in terrain.biomes.biomes:
		if biome.id == id:
			return biome
	return null


func _shown_x() -> float:
	var width := get_viewport().get_visible_rect().size.x if is_inside_tree() else 1920.0
	return width - _panel.size.x - settings.margin.x


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.name = "Card"
	var style := StyleBoxFlat.new()
	style.bg_color = MenuStyle.PANEL
	style.set_corner_radius_all(14)
	style.set_content_margin_all(14)
	_panel.add_theme_stylebox_override(&"panel", style)
	_panel.position.y = settings.margin.y
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 14)
	_panel.add_child(row)
	var backdrop := PanelContainer.new()  # opaque, so the world never shows through the figure
	var round := StyleBoxFlat.new()
	round.bg_color = Color(0.22, 0.27, 0.21)
	round.set_corner_radius_all(10)
	backdrop.add_theme_stylebox_override(&"panel", round)
	row.add_child(backdrop)
	_figure = backdrop
	_swatch = ColorRect.new()  # a biome's card shows its ground colour instead
	_swatch.name = "Swatch"
	_swatch.custom_minimum_size = Vector2.ONE * settings.portrait_size
	_swatch.visible = false
	row.add_child(_swatch)
	var frame := SubViewportContainer.new()
	frame.name = "Portrait"
	frame.stretch = true
	frame.custom_minimum_size = Vector2.ONE * settings.portrait_size
	backdrop.add_child(frame)
	_studio = PortraitStudio.new()
	_studio.size = Vector2i.ONE * settings.portrait_size
	_studio.spin = settings.spin
	frame.add_child(_studio)
	var text := VBoxContainer.new()
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(text)
	_new = MenuStyle.label("New!", 18, "New")
	_new.add_theme_color_override(&"font_color", Color(1.0, 0.85, 0.4))
	_new.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	text.add_child(_new)
	_name = MenuStyle.label("", 30, "Name")
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	text.add_child(_name)
	_hint = MenuStyle.label("Added to your journal", 15, "Hint")
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	text.add_child(_hint)
	_chime = AudioStreamPlayer.new()
	_chime.stream = SynthSounds.chime()
	_chime.bus = &"SFX"
	_chime.volume_db = settings.chime_volume_db
	add_child(_chime)
