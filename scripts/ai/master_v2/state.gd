extends RefCounted

const Buckets := preload("res://scripts/ai/master/buckets.gd")
const ActionTree := preload("res://scripts/ai/solver/action_tree.gd")

static func shard(game: PokerRound, seat: int) -> String:
	var player: Dictionary = game.players[seat]
	var depth := float(player.stack + player.total_bet) / game.big_blind
	var bb := 10 if depth <= 30 else (50 if depth <= 75 else (100 if depth <= 150 else 200))
	return "%dp-%dbb" % [game.players.size(), bb]

# Preserve the previous two actions in order. Distinguish pairs on the board
# from pocket pairs and hole cards pairing the board in expensive calls.
static func describe(game: PokerRound, seat: int) -> Dictionary:
	var desc := Buckets.describe(game, seat)
	var tail := ""
	var history := game.public_action_history
	for i in range(maxi(0, history.size() - 2), history.size()):
		var event: Dictionary = history[i]
		tail += "j" if event.all_in else event.action.left(2)
	var category := ""
	if game.get_to_call(seat) >= 6 * game.big_blind:
		var cards: Array = game.players[seat].hole_cards
		category = StartingHandTable.class_key(cards) if game.community_cards.is_empty() else "board"
		for card in cards:
			for public in game.community_cards:
				if card.rank == public.rank:
					category = "hit"
		if not game.community_cards.is_empty() and cards[0].rank == cards[1].rank:
			category = "pair"
	desc.pool = Buckets.pool_key(desc.key) + ":" + category
	desc.key += ":" + tail + ":" + category
	return desc

# Enumerate once. Clipped raise sizes use the first matching abstract slot.
static func options(game: PokerRound) -> Dictionary:
	var actions := ActionTree.actions(game, Buckets.FRACTIONS)
	var slots := []
	var size := 0
	var base := game.total_pot() + game.get_to_call(game.current_player_index)
	for action in actions:
		match action.action_type:
			"fold": slots.append(0)
			"check", "call": slots.append(1)
			"all_in": slots.append(6)
			"raise":
				while size < 3 and size > 0 and game.current_bet + roundi(base * Buckets.FRACTIONS[size]) < action.amount:
					size += 1
				slots.append(2 + size)
				size += 1
	return {"actions": actions, "slots": slots}
