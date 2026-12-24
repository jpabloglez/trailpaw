class_name FaunaSocial
extends Interactable
## What the fox can do with a wild animal, one thing at a time: greet it; then play, if it
## plays; then, if its species is a friend and no other animal travels with the fox, invite it
## to ([CompanionKeeper], Phase 23); and say goodbye to it while it does. Its [FaunaAgent] calls
## [method setup] and then [method tick].

## Greeting (SOCIAL, once); its prompt names the species.
const GREET: InteractionDefinition = preload("res://data/interactions/greet.tres")
## Playing, offered after a greeting to animals that play.
const PLAY: InteractionDefinition = preload("res://data/interactions/play.tres")
## Inviting it to travel with the fox.
const INVITE: InteractionDefinition = preload("res://data/interactions/invite.tres")
## Saying goodbye to a companion (held, and only when nothing else is in reach).
const GOODBYE: InteractionDefinition = preload("res://data/interactions/goodbye.tres")
## Behaviours during which the animal cannot be greeted.
const BUSY: Array[StringName] = [&"Flee", &"Follow", &"Play"]
## Seconds before an animal can be greeted again.
const GREET_COOLDOWN: float = 20.0
## Seconds an invitation stays open.
const INVITE_SECONDS: float = 30.0

var _agent: FaunaAgent
var _greet: InteractionDefinition
var _play: InteractionDefinition
var _invite: InteractionDefinition
var _goodbye: InteractionDefinition
var _cooldown: float = 0.0
var _invite_left: float = 0.0


## Names the species of [param agent] in the prompts and starts with the greeting.
func setup(agent: FaunaAgent) -> void:
	_agent = agent
	_greet = _named(GREET)
	_play = _named(PLAY)
	_invite = _named(INVITE)
	_goodbye = _named(GOODBYE)
	definition = _greet
	started.connect(_on_started)
	consumed.connect(_on_consumed)


## Updates what is on offer; [param delta] seconds passed.
func tick(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	if _agent.companion:
		definition = _goodbye
		available = _agent.state_machine.current_state_name() != FaunaDecision.PLAY
		return
	if definition == _goodbye:  # it just left
		_start_over()
	var state := _agent.state_machine.current_state_name()
	if definition == _invite and state != FaunaDecision.SOCIAL:  # (not halfway through it)
		_invite_left -= delta
		var keeper := _keeper()
		if _invite_left <= 0.0 or keeper == null or not keeper.can_invite(_agent):
			_start_over()
	if definition == _invite:
		available = state != FaunaDecision.FLEE
	else:
		available = _cooldown <= 0.0 and not BUSY.has(state)


func _on_started() -> void:
	_agent.state_machine.transition_to(FaunaDecision.SOCIAL)  # stop and face the moment


func _on_consumed() -> void:
	var id := _agent.fauna.id if _agent.fauna != null else &""
	if definition == _greet:
		EventBus.animal_greeted.emit(id)
		if _agent.fauna != null and _agent.fauna.can_play():
			definition = _play
		else:
			_offer_invite()
	elif definition == _play:
		EventBus.animal_played.emit(id)
		_offer_invite()
		_agent.state_machine.transition_to(FaunaDecision.PLAY)
	elif definition == _invite:
		_keeper().invite(_agent)
	elif definition == _goodbye:
		_keeper().say_goodbye()


# After greeting or playing: an invitation when it would come, else back to the greeting.
func _offer_invite() -> void:
	var keeper := _keeper()
	if keeper != null and keeper.can_invite(_agent):
		definition = _invite
		_invite_left = INVITE_SECONDS
	else:
		_start_over()


func _start_over() -> void:
	definition = _greet
	_cooldown = GREET_COOLDOWN


func _keeper() -> CompanionKeeper:
	return get_tree().get_first_node_in_group(CompanionKeeper.GROUP) as CompanionKeeper


func _named(base: InteractionDefinition) -> InteractionDefinition:
	var animal := _agent.fauna.display_name.to_lower() if _agent.fauna != null else "animal"
	var out := base.duplicate() as InteractionDefinition
	out.prompt = "%s the %s" % [base.prompt, animal]
	if base.hold_to_finish:
		out.prompt += " (hold)"
	return out
