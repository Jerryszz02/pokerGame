extends RefCounted
## A paired-world estimator for cutoffs and for tables with more than two
## contenders. No game-theoretic guarantee is assumed for these continuations.
const ActionTree = preload("res://scripts/ai/solver/action_tree.gd")

static func draw(deck: Array, rng: RandomNumberGenerator) -> Dictionary:
	var index := rng.randi_range(0, deck.size() - 1)
	var card: Dictionary = deck[index]
	deck[index] = deck.back()
	deck.pop_back()
	return card

static func sample(game: PokerRound, seat: int, rng: RandomNumberGenerator) -> PokerRound:
	var own: Array = game.players[seat].hole_cards
	var deck := CardUtil.without_known(CardUtil.full_deck(), game.community_cards + own)
	var holes := {seat: own}
	for i in game.players.size():
		if i == seat or game.players[i].status not in ["active", "all_in"]:
			continue
		# Rejection sample a mild strength tilt after observed aggression.
		var aggressive := false
		for event in game.public_action_history:
			if event.get("actor") == i and event.get("increased_current_bet", false):
				aggressive = true
		var pair := [draw(deck, rng), draw(deck, rng)]
		if aggressive:
			for attempt in 3:
				if rng.randf() < 0.2 + 0.8 * StartingHandTable.class_strength(StartingHandTable.class_key(pair)):
					break
				deck.append_array(pair)
				pair = [draw(deck, rng), draw(deck, rng)]
		holes[i] = pair
	var board := []
	for i in 5 - game.community_cards.size():
		board.append(draw(deck, rng))
	return ActionTree.world(game, holes, board)

## Only this actor's private hand, its price, and the revealed board inform play.
static func reply(game: PokerRound, mode: int, can_bet: bool) -> Dictionary:
	var seat := game.current_player_index
	var moves := ActionTree.actions(game, [0.5] if can_bet else [], false)
	var owed := game.get_to_call(seat)
	var passive: Dictionary = moves[int(owed > 0)]
	if mode == 0:
		return passive
	var cards: Array = game.players[seat].hole_cards
	var strength := StartingHandTable.class_strength(StartingHandTable.class_key(cards))
	if game.community_cards.size() >= 3:
		var rank: int = HandEvaluator.evaluate(game.community_cards + cards).rank_value
		strength = minf(1.0, 0.12 + rank * 0.23 + strength * 0.25)
	var price := float(owed) / maxf(1.0, game.total_pot() + owed)
	if owed > 0 and strength < price + (0.15 if mode == 1 else 0.0):
		return moves[0]
	if mode == 2 and moves.back().action_type == "raise" and strength > 0.54:
		return moves.back()
	return passive

## Sample one fixed continuation per world. The pressure policy can
## reraise once, then resolve remaining bets by price without branching.
## The heads-up leaf estimator retains its original passive tail.
static func finish(root: PokerRound, game: PokerRound, seat: int, mode: int, limit: int,
		stop: Callable = Callable(), continue_policy: bool = false) -> Dictionary:
	var count := 0
	var raises := 0
	var cutoff := false
	while game.stage != "hand_over":
		if count >= 64 or (stop.is_valid() and stop.call()):
			return {}
		cutoff = cutoff or count >= limit
		var policy := mode if not cutoff or continue_policy else 0
		var move := reply(game, policy, raises < (2 if continue_policy else 1) and not cutoff)
		if move.action_type == "raise":
			raises += 1
		if not game.apply_action(move.action_type, move.amount):
			return {}
		count += 1
	return {"value": ActionTree.payoffs(root, game)[seat], "depth": mini(count, limit), "cutoff": cutoff}

static func estimate(root: PokerRound, game: PokerRound, seat: int, stop: Callable) -> float:
	var total := 0.0
	for mode in 3:
		if stop.call():
			return NAN
		var move := reply(game, mode, true)
		var child := ActionTree.child(game, move)
		if child == null:
			return NAN
		# Fixed leaf policies are evaluated to settlement, with no further search.
		var result := finish(root, child, seat, mini(mode, 1), 24, stop)
		if result.is_empty():
			return NAN
		total += result.value
	return total / 3.0
