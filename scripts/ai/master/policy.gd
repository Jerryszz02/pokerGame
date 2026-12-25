extends RefCounted
## Keep the fixed slot order separate from the legal action order. D owns
## rounding, clipping, removing all-in calls and canonical raise amounts.
const Table := preload("res://scripts/ai/master/table.gd")
const ActionTree := preload("res://scripts/ai/solver/action_tree.gd")
const Buckets := preload("res://scripts/ai/master/buckets.gd")

static func options(game: PokerRound) -> Dictionary:
	var actions := ActionTree.actions(game, Buckets.FRACTIONS)
	var slots := []
	var groups := []
	for action in actions:
		match action.action_type:
			"fold": groups.append([0])
			"check", "call": groups.append([1])
			"all_in": groups.append([Buckets.JAM])
			"raise": groups.append([])
	if game.get_legal_actions(game.current_player_index).actions.has("raise"):
		for i in Buckets.FRACTIONS.size():
			var one := ActionTree.actions(game, [Buckets.FRACTIONS[i]])
			var raised: Dictionary = one.back()
			if one.size() >= 2 and one[-2].action_type == "raise":
				raised = one[-2]
			var index := actions.find(raised)
			if index >= 0 and raised.action_type in ["raise", "all_in"]:
				groups[index].append(i + 2)
	for group in groups:
		slots.append(group[0])
	return {"actions": actions, "groups": groups, "slots": slots}

static func project(options_: Dictionary, policy: Array) -> Array:
	var weights := []
	for group in options_.groups:
		var weight := 0.0
		for slot in group:
			weight += policy[slot]
		weights.append(weight)
	return normalize(weights)

static func normalize(weights: Array) -> Array:
	var total := 0.0
	for weight in weights:
		total += weight
	for i in weights.size():
		weights[i] = weights[i] / total if total > 0 else 1.0 / weights.size()
	return weights

static func choose(weights: Array, draw: float) -> int:
	var last := 0
	for i in weights.size():
		if weights[i] > 0:
			last = i
		draw -= weights[i]
		if draw < 0:
			return i
	return last

## A secondary row is less specific. Shrink it towards the same deterministic
## prior used on misses, and keep it separate from primary coverage.
static func resolve(game: PokerRound, seat: int, rows: Dictionary, desc: Dictionary,
		use_pool: bool = true) -> Dictionary:
	var exact := Table.lookup(rows, desc.keys)
	var weights := prior(game, seat)
	if not exact.is_empty():
		# A primary row may have just two visits. Keep a contextual anchor
		# for large commitments, especially at high stack-to-pot ratios.
		for i in weights.size():
			weights[i] = lerpf(weights[i], exact[i], 0.30)
		return {"weights": weights, "source": "primary"}
	if not use_pool:
		return {"weights": weights, "source": "prior"}
	var coarse := Table.lookup(rows, {Buckets.pool_key(desc.key): 1.0})
	if coarse.is_empty():
		return {"weights": weights, "source": "prior"}
	for i in weights.size():
		weights[i] = lerpf(weights[i], coarse[i], 0.10)
	return {"weights": weights, "source": "pool"}

static func prior(game: PokerRound, seat: int) -> Array:
	if game.stage == "preflop":
		var hole: Array = game.players[seat].hole_cards
		var context := StartingHandTable.context_from_game(game, seat)
		var frequencies := StartingHandTable.action_frequencies(hole, context)
		var opening: bool = context.raises_before == 0
		var enter := float(frequencies.open_frequency if opening else frequencies.continue_frequency)
		var aggressive := enter * 0.65 if opening else float(frequencies.reraise_frequency)
		if not game.get_to_call(seat):
			enter = 1.0
		var short: bool = context.effective_stack_bb <= 12
		var shove := aggressive * (0.40 if short else 0.005)
		var bet := aggressive - shove
		return [1.0 - enter, enter - aggressive, 0.08 * bet, 0.50 * bet, 0.38 * bet, 0.04 * bet, shove]
	var strength := hand_strength(game.players[seat].hole_cards, game.community_cards)
	var price := mini(game.players[seat].stack, game.get_to_call(seat))
	var odds := float(price) / maxi(1, game.total_pot() + price)
	var pressure := clampf((strength - odds - 0.2) * 2.0, 0.0, 1.0)
	var fold := clampf((odds + 0.28 - strength) * 2.8, 0.02, 0.96) if price > 0 else 0.0
	var bet := (1.0 - fold) * (0.04 + 0.64 * pressure)
	return [fold, 1.0 - fold - bet, bet * 0.32, bet * 0.43, bet * 0.17, bet * 0.06, bet * 0.02]

static func hand_strength(hole: Array, board: Array) -> float:
	if board.is_empty():
		return StartingHandTable.class_strength(StartingHandTable.class_key(hole))
	var hand := HandEvaluator.evaluate(hole + board)
	return clampf(0.08 + 0.16 * hand.rank_value + 0.016 * hand.tiebreakers[0], 0.05, 0.98)
