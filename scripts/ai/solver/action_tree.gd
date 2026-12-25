extends RefCounted
## Public action abstraction and production settlement for local simulations.
const VERSION := "solver-v1"

static func actions(game: PokerRound, fractions: Array = [0.5, 1.0], include_all_in: bool = true) -> Array:
	var seat := game.current_player_index
	var legal := game.get_legal_actions(seat)
	if legal.actions.is_empty():
		return []
	var call := game.get_to_call(seat)
	var result := []
	if call > 0:
		result.append({"action_type": "fold", "amount": 0})
	result.append({"action_type": "call" if call > 0 else "check", "amount": 0})
	var targets := []
	if legal.actions.has("raise"):
		for fraction in fractions:
			var target := game.current_bet + roundi((game.total_pot() + call) * float(fraction))
			target = clampi(target, legal.min_raise_to, legal.max_raise_to)
			if target < legal.max_raise_to and not targets.has(target):
				targets.append(target)
	targets.sort()
	for target in targets:
		result.append({"action_type": "raise", "amount": target})
	if include_all_in and legal.actions.has("all_in") and game.players[seat].stack > call:
		result.append({"action_type": "all_in", "amount": 0})
	return result

static func info_key(game: PokerRound, seat: int) -> String:
	var cards := []
	for card in game.players[seat].hole_cards:
		cards.append(CardUtil.card_key(card))
	cards.sort()
	var fields := [VERSION, seat, cards, CardUtil.labels(game.community_cards), game.stage,
		game.button_index, game.small_blind_player_index, game.big_blind_player_index,
		game.small_blind, game.big_blind, game.current_bet, game.min_raise]
	for player in game.players:
		fields.append([player.stack, player.status, player.total_bet, player.current_bet,
			player.has_acted, player.last_action_bet, player.last_action])
	for event in game.public_action_history:
		fields.append([event.street, event.actor, event.action, event.paid, event.raise_to])
	return str(fields)

static func reach(reaches: Array, seat: int, probability: float) -> Array:
	var next := reaches.duplicate()
	next[seat] *= probability
	return next

static func world(snapshot: PokerRound, holes: Dictionary, runout: Array) -> PokerRound:
	if snapshot.community_cards.size() + runout.size() != 5:
		return null
	# Seat -1 copies no private fields, including the source actor's actual cards.
	var game := AiTurnWorker.make_snapshot(snapshot, -1)
	game.current_player_index = snapshot.current_player_index
	_disable_recording(game)
	var used := game.community_cards + runout
	for i in game.players.size():
		if game.players[i].status in ["active", "all_in"]:
			if holes.get(i, []).size() != 2:
				return null
			game.players[i].hole_cards = CardUtil.clone_cards(holes[i])
			used.append_array(holes[i])
	var seen := {}
	for card in used:
		if not card.rank in CardUtil.RANKS or not card.suit in CardUtil.SUITS:
			return null
		var key := CardUtil.card_key(card)
		if seen.has(key):
			return null
		seen[key] = true
	game.deck.cards = CardUtil.clone_cards(runout)
	game.deck.cards.reverse()
	return game

static func _disable_recording(game: PokerRound) -> void:
	game.record_frames = false
	game.capture_decision_context = false
	game.record_events = false

## Only pass a synthetic world here. Cards are immutable, player dictionaries are not.
static func child(simulation: PokerRound, action: Dictionary) -> PokerRound:
	var game := PokerRound.new()
	_disable_recording(game)
	for player in simulation.players:
		game.players.append(player.duplicate())
	game.community_cards = simulation.community_cards.duplicate()
	game.deck.cards = simulation.deck.cards.duplicate()
	game.public_action_history = simulation.public_action_history.duplicate()
	for field in ["button_index", "small_blind_player_index", "big_blind_player_index",
			"current_player_index", "small_blind", "big_blind", "current_bet",
			"min_raise", "stage", "hand_number"]:
		game.set(field, simulation.get(field))
	if not game.apply_action(action.action_type, action.amount):
		return null
	return game

static func payoffs(root: PokerRound, terminal: PokerRound) -> Array:
	if terminal.stage != TableState.STAGE_HAND_OVER or root.players.size() != terminal.players.size():
		return []
	var values := []
	for i in root.players.size():
		var player: Dictionary = root.players[i]
		values.append(int(terminal.players[i].stack) - int(player.stack) - int(player.total_bet))
	return values
