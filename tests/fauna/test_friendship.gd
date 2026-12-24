## Tests for friendship (Phase 23): greeting and playing earn a species' trust up to a daily
## cap, it never goes down, each tier is reached once, it is saved (v6 games start without it),
## the tracker follows the event bus, new tiers get a card and the hearts fill in order.
extends GdUnitTestSuite

const SETTINGS: FriendshipSettings = preload("res://data/fauna/friendship.tres")
const JOURNAL: JournalSettings = preload("res://data/journal/journal.tres")
const CARD: DiscoveryCardSettings = preload("res://data/ui/discovery_card.tres")
const DAY: float = 1440.0

var _minutes: float


func before_test() -> void:
	_minutes = GameState.game_minutes


func after_test() -> void:
	GameState.game_minutes = _minutes


# Greets [param id] until the day's trust is earned.
func _full_day(friendship: Friendship, id: StringName, day: int) -> void:
	while friendship.greeted(id, day * DAY + 600.0) > 0.0:
		pass


func test_the_settings_are_valid() -> void:
	assert_array(SETTINGS.get_validation_errors()).is_empty()
	var wrong: FriendshipSettings = SETTINGS.duplicate()
	wrong.familiar_at = wrong.friend_at
	assert_array(wrong.get_validation_errors()).is_not_empty()


func test_greeting_and_playing_earn_trust_for_that_species() -> void:
	var friendship := Friendship.new(SETTINGS)
	assert_float(friendship.greeted(&"deer", 0.0)).is_equal(SETTINGS.greet_points)
	assert_float(friendship.played(&"deer", 0.0)).is_equal(SETTINGS.play_points)
	assert_float(friendship.trust(&"deer")).is_equal(SETTINGS.greet_points + SETTINGS.play_points)
	assert_float(friendship.trust(&"horse")).is_equal(0.0)
	assert_float(friendship.greeted(&"", 0.0)).is_equal(0.0)  # an agent without a species


func test_a_day_earns_only_so_much_and_the_next_day_goes_on() -> void:
	var friendship := Friendship.new(SETTINGS)
	_full_day(friendship, &"deer", 0)
	assert_float(friendship.trust(&"deer")).is_equal(SETTINGS.daily_cap)
	assert_float(friendship.played(&"deer", DAY - 1.0)).is_equal(0.0)
	assert_float(friendship.greeted(&"horse", DAY - 1.0)).is_greater(0.0)  # each its own cap
	assert_float(friendship.greeted(&"deer", DAY)).is_greater(0.0)


func test_a_friend_takes_three_days_and_each_tier_comes_once() -> void:
	var friendship := Friendship.new(SETTINGS)
	var reached: Array[int] = []
	friendship.tier_reached.connect(func(_id: StringName, tier: int) -> void: reached.append(tier))
	assert_int(friendship.tier(&"deer")).is_equal(Friendship.Tier.STRANGER)
	_full_day(friendship, &"deer", 0)
	assert_int(friendship.tier(&"deer")).is_equal(Friendship.Tier.FAMILIAR)
	_full_day(friendship, &"deer", 1)
	assert_int(friendship.tier(&"deer")).is_equal(Friendship.Tier.FAMILIAR)
	_full_day(friendship, &"deer", 2)
	assert_int(friendship.tier(&"deer")).is_equal(Friendship.Tier.FRIEND)
	for day in range(3, 12):
		_full_day(friendship, &"deer", day)
	assert_float(friendship.trust(&"deer")).is_equal(Friendship.MAX_TRUST)
	assert_array(reached).contains_exactly([Friendship.Tier.FAMILIAR, Friendship.Tier.FRIEND])


func test_it_round_trips_through_json_with_the_days_cap() -> void:
	var friendship := Friendship.new(SETTINGS)
	_full_day(friendship, &"deer", 4)
	var save := SaveData.new()
	save.friendship = friendship.to_dict()
	var text := JSON.stringify(save.to_dict())
	var back := SaveData.from_dict(SaveMigrations.migrate(JSON.parse_string(text)))
	var restored := Friendship.new(SETTINGS)
	var reached: Array[int] = []
	restored.tier_reached.connect(func(_id: StringName, tier: int) -> void: reached.append(tier))
	restored.from_dict(back.friendship)
	assert_float(restored.trust(&"deer")).is_equal(SETTINGS.daily_cap)
	assert_array(reached).is_empty()  # loading announces nothing
	assert_float(restored.greeted(&"deer", 5.0 * DAY - 1.0)).is_equal(0.0)  # no cap by reloading


func test_a_malformed_save_is_harmless() -> void:
	var friendship := Friendship.new(SETTINGS)
	friendship.from_dict({"trust": {"deer": 900.0, "horse": "lots", "wolf": -4}, "today": 3})
	assert_float(friendship.trust(&"deer")).is_equal(Friendship.MAX_TRUST)
	assert_float(friendship.trust(&"horse")).is_equal(0.0)
	assert_float(friendship.trust(&"wolf")).is_equal(0.0)


func test_a_v6_game_starts_among_strangers() -> void:
	var old := SaveData.new().to_dict()
	old.erase("friendship")
	old["version"] = 6
	old["den"] = {"key": "1,2"}
	var migrated := SaveMigrations.migrate(old)
	assert_int(int(migrated["version"])).is_equal(SaveData.VERSION)
	var save := SaveData.from_dict(migrated)
	assert_dict(save.friendship).is_empty()
	assert_dict(save.den).is_equal({"key": "1,2"})


func test_the_tracker_follows_the_bus_and_announces_tiers() -> void:
	var tracker: FriendshipTracker = auto_free(FriendshipTracker.new())
	tracker.settings = SETTINGS
	add_child(tracker)
	var told: Array = []
	var listen := func(id: StringName, tier: int) -> void: told.append([id, tier])
	EventBus.friendship_tier_reached.connect(listen)
	GameState.game_minutes = 600.0
	EventBus.animal_greeted.emit(&"alpaca")
	EventBus.animal_played.emit(&"alpaca")
	assert_float(tracker.friendship.trust(&"alpaca")).is_equal(13.0)
	EventBus.animal_greeted.emit(&"alpaca")
	EventBus.animal_played.emit(&"alpaca")
	EventBus.friendship_tier_reached.disconnect(listen)
	assert_array(told).contains_exactly([[&"alpaca", Friendship.Tier.FAMILIAR]])
	tracker.process_mode = Node.PROCESS_MODE_DISABLED  # the main menu's world
	EventBus.animal_greeted.emit(&"horse")
	assert_float(tracker.friendship.trust(&"horse")).is_equal(0.0)


func test_a_new_tier_gets_a_card_with_the_animal() -> void:
	var card: DiscoveryCard = auto_free(DiscoveryCard.new())
	card.settings = CARD
	card.journal = JOURNAL
	add_child(card)
	EventBus.friendship_tier_reached.emit(&"deer", Friendship.Tier.FRIEND)
	EventBus.friendship_tier_reached.emit(&"horse", Friendship.Tier.FAMILIAR)
	EventBus.friendship_tier_reached.emit(&"dragon", Friendship.Tier.FRIEND)  # ignored
	await get_tree().process_frame
	assert_str(card.shown_name()).is_equal("Deer")
	assert_str((card.find_child("New", true, false) as Label).text).is_equal("A new friend!")
	(
		assert_bool((card.find_child("Portrait", true, false) as Control).is_visible_in_tree())
		. is_true()
	)
	assert_int(card.waiting()).is_equal(1)


func test_every_wild_species_of_the_journal_can_be_found_by_its_id() -> void:
	for entry in JOURNAL.entries:
		if entry.source == JournalEntry.Source.FAUNA:
			var id := (entry.animal as FaunaSpecies).id
			assert_object(JOURNAL.species_entry(id)).is_same(entry)


func test_the_hearts_fill_from_left_to_right() -> void:
	var row: HeartRow = auto_free(HeartRow.new())
	row.value = 0.5
	assert_float(row.fill(0)).is_equal(1.0)
	assert_float(row.fill(2)).is_equal_approx(0.5, 1e-5)
	assert_float(row.fill(3)).is_equal(0.0)
	row.value = 7.0
	assert_float(row.value).is_equal(1.0)
	for point in HeartRow.heart_points(18.0):
		assert_bool(Rect2(-0.01, -0.01, 18.02, 18.02).has_point(point)).is_true()
