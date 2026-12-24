class_name FaunaDecision
extends RefCounted
## Pure behaviour choice for fauna: given the current behaviour, whether it has finished, what
## the animal perceives and its [FaunaProfile], returns the behaviour to be in. An unfinished
## moment with the player (social, play, follow) comes first, then threats, then an ongoing or
## new approach, then idle time (wander / graze / rest by weight). Young (Phase 22) then keep
## to their mother instead of idling on their own ([method young_choice]), and a herd on a trip
## to the water goes to drink ([method thirst_choice]). At its sleeping hours an animal sleeps
## ([method sleep_choice]) unless a running player wakes it ([method is_woken]).

const WANDER: StringName = &"Wander"
const GRAZE: StringName = &"Graze"
const REST: StringName = &"Rest"
const FLEE: StringName = &"Flee"
const APPROACH: StringName = &"Approach"
const FOLLOW: StringName = &"Follow"
const SOCIAL: StringName = &"Social"
const PLAY: StringName = &"Play"
const TAG_ALONG: StringName = &"TagAlong"
const DRINK: StringName = &"Drink"
const SLEEP: StringName = &"Sleep"
const COMPANION: StringName = &"Companion"
## Calm choices a trip to the water replaces.
const CALM_CHOICES: Array[StringName] = [WANDER, GRAZE, REST, TAG_ALONG]
## A young one farther than this from its mother goes back to her (m).
const YOUNG_STRAY: float = 4.0
## What a young one does whatever its mother does (moments, threats, curiosity).
const OWN_CHOICES: Array[StringName] = [FLEE, SOCIAL, PLAY, FOLLOW, APPROACH]


## Next behaviour. [param roll] and [param approach_roll] are uniform randoms in [0, 1).
static func decide(
	current: StringName,
	done: bool,
	perception: FaunaPerception,
	profile: FaunaProfile,
	roll: float,
	approach_roll: float
) -> StringName:
	var d := perception.player_distance
	if (current == SOCIAL or current == PLAY or current == FOLLOW) and not done:
		return current  # a moment with the player is never cut short
	if profile.flee_radius > 0.0 and d < profile.flee_radius:
		var startled := d < profile.startle_radius
		if startled or perception.closing_speed > profile.flee_trigger_speed:
			return FLEE
	if current == FLEE and d < profile.safe_distance:
		return FLEE
	if current == APPROACH and not done:
		return APPROACH
	if (
		current != APPROACH
		and done
		and profile.approach_radius > 0.0
		and d < profile.approach_radius
		and d > profile.approach_stop_distance
		and approach_roll < profile.approach_chance
	):
		return APPROACH
	if not done and current != FLEE and current != APPROACH:
		return current
	return idle_choice(profile, roll)


## Idle behaviour for [param roll] by the profile's weights.
static func idle_choice(profile: FaunaProfile, roll: float) -> StringName:
	var w := profile.idle_weights
	var total := w.x + w.y + w.z
	var r := roll * total
	if r < w.x:
		return WANDER
	if r < w.x + w.y:
		return GRAZE
	return REST


## What a young one does instead of [param next] ([method decide]'s choice): flees, meets the
## player or comes closer by itself; otherwise it goes back to its mother when farther than
## [constant YOUNG_STRAY], or grazes or rests when she does, or tags along at her side.
static func young_choice(next: StringName, mother_state: StringName, distance: float) -> StringName:
	if next in OWN_CHOICES:
		return next
	if distance > YOUNG_STRAY:
		return TAG_ALONG
	if mother_state == REST or mother_state == GRAZE:
		return mother_state
	return TAG_ALONG


## [param next], or [constant DRINK] when the animal [param wants] to drink (its herd is on a
## trip to the water) and [param next] is only a calm way to pass the time.
static func thirst_choice(next: StringName, wants: bool) -> StringName:
	return DRINK if wants and next in CALM_CHOICES else next


## What a sleepy animal does instead of [param next]: it goes to sleep rather than pass the
## time or walk over to the player, and one already asleep ([param current]) does not notice a
## quiet player however close. Moments with the player and an ongoing flight go on.
static func sleep_choice(current: StringName, next: StringName) -> StringName:
	if next in CALM_CHOICES or next == APPROACH:
		return SLEEP
	if current == SLEEP and next == FLEE:
		return SLEEP
	return next


## What an animal travelling with the player does: it stays with it, but for a moment of
## greeting or playing ([CompanionLife]) not over yet.
static func companion_choice(current: StringName, done: bool) -> StringName:
	return current if current in [SOCIAL, PLAY] and not done else COMPANION


## Whether the player perceived is loud enough to wake an animal: near and running.
static func is_woken(perception: FaunaPerception, profile: FaunaProfile) -> bool:
	return (
		perception.player_distance < profile.wake_radius
		and perception.player_speed > profile.wake_speed
	)
