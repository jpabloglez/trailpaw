class_name FriendshipEffects
extends RefCounted
## What trust changes in how an animal reacts to the fox (Phase 23): a familiar species flees
## later; a friend does not flee from the fox at all, and even a shy one may walk over to look.
## Pure: [FaunaProfile]s are shared by many species, so it always gives a copy.


## The reactions of an animal with [param profile] whose species reached [param tier]:
## [param profile] itself for a stranger, else an adapted copy.
static func adapted(
	profile: FaunaProfile, tier: Friendship.Tier, settings: FriendshipSettings
) -> FaunaProfile:
	if profile == null or tier == Friendship.Tier.STRANGER:
		return profile
	var out := profile.duplicate() as FaunaProfile
	var scale := settings.familiar_flee_scale if tier == Friendship.Tier.FAMILIAR else 0.0
	out.flee_radius *= scale
	out.startle_radius *= scale
	out.safe_distance *= scale
	if tier == Friendship.Tier.FRIEND:
		out.approach_stop_distance = minf(out.approach_stop_distance, settings.friend_approach_stop)
		if out.approach_radius <= 0.0:
			out.approach_radius = settings.friend_approach_radius
			out.approach_chance = settings.friend_approach_chance
	return out
