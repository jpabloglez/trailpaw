## Global signal hub. Systems emit and connect here instead of referencing each other.
##
## Holds signals only and never stores state. Signals are added by the phase that
## introduces them.
## [br][br]
## Autoload name: [code]EventBus[/code]. No [code]class_name[/code]: it would hide the
## autoload singleton.
extends Node

## The floating origin moved: every [code]origin_shiftable[/code] node was shifted by
## [code]-offset[/code] and [code]GameState.origin_chunk[/code] advanced accordingly.
## Listeners holding cached local positions must subtract [param offset] from them.
@warning_ignore("unused_signal")
signal origin_shifted(offset: Vector3)

## The F3 debug overlay was shown or hidden. Debug visualisers (chunk borders, ...) follow it.
@warning_ignore("unused_signal")
signal debug_overlay_toggled(overlay_visible: bool)

## The player entered a new biome (dominant with weight >= the tracker's threshold).
@warning_ignore("unused_signal")
signal biome_entered(biome_id: StringName, display_name: String)

## The player completed an interaction ([param interaction_type] is an
## [enum InteractionDefinition.Type]; [param definition_id] its data id).
@warning_ignore("unused_signal")
signal interaction_performed(interaction_type: int, definition_id: StringName)

## The player greeted a wild animal of species [param species_id].
@warning_ignore("unused_signal")
signal animal_greeted(species_id: StringName)

## The player played with a wild animal of species [param species_id].
@warning_ignore("unused_signal")
signal animal_played(species_id: StringName)

## Species [param species_id] came to trust the fox more (Phase 23): [param tier] is the
## [enum Friendship.Tier] it reached. Sent once per tier.
@warning_ignore("unused_signal")
signal friendship_tier_reached(species_id: StringName, tier: int)

## An animal of species [param species_id] started to travel with the fox (Phase 23).
@warning_ignore("unused_signal")
signal companion_joined(species_id: StringName)

## The fox said goodbye to its companion, of species [param species_id] (Phase 23).
@warning_ignore("unused_signal")
signal companion_left(species_id: StringName)

## The weather changed to [param weather] ([code]&"clear"[/code], [code]&"cloudy"[/code],
## [code]&"rain"[/code]).
@warning_ignore("unused_signal")
signal weather_changed(weather: StringName)

## A need of the player reached its critical threshold (soft consequences start, ADR-003).
@warning_ignore("unused_signal")
signal need_critical(need_id: StringName)

## A critical need of the player recovered above its threshold + recover margin.
@warning_ignore("unused_signal")
signal need_recovered(need_id: StringName)

## The player asked for [param ability] ([code]&"sprint"[/code]) and the low or empty need
## [param need_id] stops it (ADR-012): its meter pulses and a soft sound plays.
@warning_ignore("unused_signal")
signal need_effect_blocked(need_id: StringName, ability: StringName)

## The player opened the map (Phase 12: onboarding).
@warning_ignore("unused_signal")
signal map_opened

## The player met an animal of the journal for the first time (Phase 15).
@warning_ignore("unused_signal")
signal animal_discovered(entry_id: StringName)

## The player entered a biome for the first time, except the very first one where the game
## starts (Phase 16b: the atlas).
@warning_ignore("unused_signal")
signal biome_discovered(biome_id: StringName)

## The player opened the journal (Phase 15: onboarding).
@warning_ignore("unused_signal")
signal journal_opened

## A villager shooed the fox away from [param from] (global) (Phase 16).
@warning_ignore("unused_signal")
signal fox_shooed(from: Vector3)

## The fox came near a hamlet's food for the first time this session (Phase 16: onboarding).
@warning_ignore("unused_signal")
signal hamlet_food_seen

## The fox reached an island treasure (Phase 19): [param key] identifies it
## ([method IslandTreasure.key]), [param kind] is an [enum IslandPlan.Treasure], [param at] its
## absolute position. Sent every time; the journal records the first.
@warning_ignore("unused_signal")
signal island_reached(key: String, kind: int, at: Vector3)

## An island treasure was found for the first time ([param kind]: [enum IslandPlan.Treasure]).
@warning_ignore("unused_signal")
signal island_discovered(kind: int)

## A travel milestone was passed (Phase 21): [param kind] is [constant TravelLog.TRAVELLED]
## (distance travelled) or [constant TravelLog.FARTHEST] (distance from home), [param km] the
## milestone. Sent once per milestone.
@warning_ignore("unused_signal")
signal travel_milestone(kind: StringName, km: float)

## The fox reached a landmark (Phase 21): [param key] identifies it ([method Landmark.key]),
## [param kind_id] is its [member LandmarkKind.id], [param at] its absolute centre. Sent every
## second while close; the journal records the first.
@warning_ignore("unused_signal")
signal landmark_reached(key: String, kind_id: StringName, at: Vector3)

## A landmark was found for the first time ([param kind_id]: its [member LandmarkKind.id]).
@warning_ignore("unused_signal")
signal landmark_discovered(kind_id: StringName)

## A landmark not found yet was hinted at for the first time (Phase 21): [param kind_id] is its
## [member LandmarkKind.id], [param source] how ([code]&"sight"[/code], [code]&"hamlet"[/code] or
## [code]&"sniff"[/code]), [param direction] where from the fox ("north-east").
@warning_ignore("unused_signal")
signal landmark_hinted(kind_id: StringName, source: StringName, direction: String)

## The fox rested on a lookout for the first time (Phase 21): the map's fog cleared round it
## and [param hinted] landmarks were newly circled.
@warning_ignore("unused_signal")
signal lookout_used(key: String, hinted: int)

## The fox is by a lookout's cairn not climbed yet ([param key]); fires once a second there.
@warning_ignore("unused_signal")
signal lookout_nearby(key: String)

## A find of kind [param kind_id] ([member FindKind.id]) was picked up (Phase 21);
## [param first] when it is the first of its kind.
@warning_ignore("unused_signal")
signal find_collected(kind_id: StringName, first: bool)

## The den site [param key] ([method DenSite.key]) became the fox's home (Phase 21);
## [param moved] when the home moved there from another den.
@warning_ignore("unused_signal")
signal den_chosen(key: String, moved: bool)

## The fox is by a den that is not its home ([param key]); fires once a second there.
@warning_ignore("unused_signal")
signal den_nearby(key: String)

## The fox rested a while in its home den ([param key]): time to save the game.
@warning_ignore("unused_signal")
signal den_rested(key: String)
