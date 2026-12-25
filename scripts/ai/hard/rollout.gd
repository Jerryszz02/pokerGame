extends PokerRound
## Replay one candidate in a sampled world. All alternatives in that world have
## identical cards, response draws and showdown ranks. No real deck is copied.

const REPLY_LIMIT := 12
const Model := preload("res://scripts/ai/hard/table_model.gd")

var _ranks: Dictionary

func best_hand_for(player_index: int) -> Dictionary:
	# PokerRound calls this only at showdown. Cache by seat within this world.
	if not _ranks.has(player_index):
		_ranks[player_index] = HandEvaluator.evaluate(players[player_index].hole_cards + community_cards)
	return _ranks[player_index]

func load_world(root: PokerRound, opponents: Array, world: Dictionary) -> void:
	record_events = false
	record_frames = false
	capture_decision_context = false
	record_public_history = false
	for p in root.players:
		players.append(p.duplicate())
	for j in opponents.size():
		players[opponents[j]].hole_cards = world.opponents[j]
	button_index = root.button_index
	small_blind_player_index = root.small_blind_player_index
	big_blind_player_index = root.big_blind_player_index
	small_blind = root.small_blind
	big_blind = root.big_blind
	current_bet = root.current_bet
	min_raise = root.min_raise
	current_player_index = root.current_player_index
	stage = root.stage
	community_cards = root.community_cards.duplicate()
	deck.cards = world.board.slice(community_cards.size())
	deck.cards.reverse()
	_ranks = world.ranks

## Only an actor's own simulated holding and the currently visible board inform
## its response. Never use the sampled runout or another player's strength.
func _strength(actor: int, cache: Dictionary) -> float:
	var key := 10 * community_cards.size() + actor
	if cache.has(key):
		return cache[key]
	var cards: Array = players[actor].hole_cards
	var rank := HandEvaluator.evaluate(cards + community_cards)
	var feature := Model.texture(cards, community_cards, StartingHandTable.class_strength(StartingHandTable.class_key(cards)))
	var made: float = [0.12, 0.35, 0.55, 0.74, 0.84, 0.90, 0.96, 0.99, 1.0][rank.rank_value]
	var strength := 0.60 * feature + 0.40 * made
	if community_cards.size() == 5 and HandEvaluator.compare_results(rank, HandEvaluator.evaluate(community_cards)) == 0:
		strength = 0.22
	cache[key] = strength
	return strength

func _respond(actor: int, reads: Dictionary, draw: float, cache: Dictionary, allow_raise: bool) -> String:
	var risk := Model.contestable(self, actor)
	var legal := get_legal_actions(actor)
	var strength := _strength(actor, cache)
	var tendency: Dictionary = reads.get(actor, {})
	var pressure := float(tendency.get("pressure", 0.0))
	var aggression := float(tendency.get("aggression", 0.0))
	var threshold: float = 0.18 + 0.96 * risk.price + pressure + 0.03 * (active_player_count() - 2)
	var stay := 1.0 if risk.cost == 0 else 1.0 / (1.0 + exp(13.0 * (threshold - strength)))
	var raise_rate := 0.035 + aggression + 0.65 * clampf((strength - 0.59) * 3, 0, 1)
	if risk.cost == 0:
		raise_rate += 0.15
	if allow_raise and draw < stay * clampf(raise_rate, 0, 0.9) and legal.actions.has("all_in") and players[actor].stack > risk.cost:
		var target := maxi(legal.min_raise_to, current_bet + roundi(0.72 * (total_pot() + risk.cost)))
		if target >= legal.max_raise_to:
			return "all_in" if apply_action("all_in") else ""
		return "raise" if apply_action("raise", target) else ""
	var move := "check" if risk.cost == 0 else ("call" if draw < stay else "fold")
	return move if apply_action(move) else ""

func score(root: PokerRound, opponents: Array, world: Dictionary, move: Dictionary,
		reads: Dictionary, budget: AiStrategyBudget, multistep: bool) -> Dictionary:
	load_world(root, opponents, world)
	var hero := current_player_index
	var start: int = players[hero].stack
	if not apply_action(move.action_type, move.amount):
		return {}
	var depth := 0
	var reraised := false
	var hero_bet: bool = move.action_type in ["raise", "all_in"]
	var answered := false
	# Depth counts strategic replies following the root. At the horizon,
	# close open bets by calling and run out checks through the rules engine.
	while stage != "hand_over" and players[hero].status != "folded":
		if budget.should_stop():
			return {}
		var actor := current_player_index
		if depth < mini(budget.max_depth, REPLY_LIMIT) and (multistep or stage == root.stage):
			var draw: float = world.draws[depth * players.size() + actor]
			var street := stage
			# The first uniform for each seat also chooses a persistent
			# response model for this world, shared across all root moves.
			# Rescale the remaining interval so the ordinary model still gets
			# a uniform draw conditional on having been selected.
			var passive := float(reads.get(actor, {}).get("passive", 0.0))
			var response := ""
			if world.draws[actor] < passive:
				response = "call" if get_to_call(actor) > 0 else "check"
				if not apply_action(response):
					return {}
			else:
				if depth == 0:
					draw = (draw - passive) / (1.0 - passive)
				response = _respond(actor, reads, draw, world.features, multistep)
			if response.is_empty():
				return {}
			if actor == hero:
				if reraised:
					answered = true
				hero_bet = response in ["raise", "all_in"]
			elif hero_bet and response in ["raise", "all_in"]:
				reraised = true
			if stage != street:
				hero_bet = false
			depth += 1
		elif not apply_action("call" if get_to_call(actor) > 0 else "check"):
			return {}
	return {"net": players[hero].stack - start, "depth": depth, "reraised": reraised, "answered": answered}
