extends RefCounted
## One decision only. Counts are supplied by the table owner, never accumulated here.

const PRIORS := {"vpip": 0.36, "fold_to_raise": 0.45, "call": 0.38,
	"reraise": 0.12, "continuation_bet": 0.55}

static func tendencies(counts: Dictionary) -> Dictionary:
	var shifts := {}
	for key in PRIORS:
		var pair: Dictionary = counts.get(key, {})
		var n := int(pair.get("opportunities", 0))
		var hits := int(pair.get("hits", 0))
		# Twenty prior opportunities and a cap even after a very long session.
		shifts[key] = clampf((hits - n * float(PRIORS[key])) / (20.0 + n), -0.25, 0.25)
	return {
		"width": shifts.vpip,
		"pressure": clampf(0.48 * shifts.fold_to_raise - 0.32 * shifts.call, -0.14, 0.14),
		"aggression": clampf(0.48 * shifts.reraise + 0.24 * shifts.continuation_bet, -0.12, 0.12)
	}

# A seat may call through several streets even when the ordinary response
# model predicts a fold. Update the odds of this passive line only with
# visible action. A raise makes a pure check/call line implausible.
static func passive_probability(game: PokerRound, seat: int, trend: Dictionary) -> float:
	var odds := 0.12 - 0.35 * float(trend.pressure)
	for obs in game.public_action_history:
		if obs.actor != seat:
			continue
		if obs.get("increased_current_bet", false):
			return 0.0
		if obs.action == "check":
			odds *= 1.15
		elif obs.paid > 0:
			odds *= 1.7
	return minf(0.75, odds / (1.0 + odds))

static func contestable(game: PokerRound, seat: int) -> Dictionary:
	var actor: Dictionary = game.players[seat]
	var cost := mini(game.get_to_call(seat), actor.stack)
	var pot := 0
	var cover := 0
	for i in game.players.size():
		var p: Dictionary = game.players[i]
		pot += mini(p.total_bet, actor.total_bet + cost)
		if i != seat and p.status in ["active", "all_in"]:
			cover = maxi(cover, p.stack + p.current_bet)
	return {"cost": cost, "pot": pot, "price": float(cost) / maxi(1, pot + cost),
		"cap": mini(actor.stack + actor.current_bet, cover)}

## Fast likelihood feature, evaluated only on the board visible at the action.
## Showdown and response hand ranks are evaluated separately by HandEvaluator.
static func texture(cards: Array, board: Array, prior: float) -> float:
	if board.is_empty():
		return prior
	var ranks := {}
	var suits := {}
	var high := 0
	for card in board:
		high = maxi(high, card.rank)
	for card in board + cards:
		ranks[card.rank] = int(ranks.get(card.rank, 0)) + 1
		suits[card.suit] = int(suits.get(card.suit, 0)) + 1
	var score := 0.12 + prior * 0.24
	var pairs := 0
	for card in cards:
		if ranks[card.rank] >= 3:
			score = 0.94
		elif ranks[card.rank] == 2:
			pairs += 1
			score = maxf(score, 0.41 + 0.012 * card.rank + (0.15 if card.rank >= high else 0.0))
		var flush: int = suits[card.suit]
		if flush >= 5:
			score = maxf(score, 0.94)
		elif flush == 4 and board.size() < 5:
			score = maxf(score, 0.56)
	if pairs == 2 and cards[0].rank != cards[1].rank:
		score = maxf(score, 0.83)
	if ranks.has(14):
		ranks[1] = 1
	var run := 0
	for r in range(1, 15):
		run = run + 1 if ranks.has(r) else 0
		if run >= 5:
			score = maxf(score, 0.9)
		elif run == 4 and board.size() < 5:
			score = maxf(score, 0.50)
	return score

class HoldingRange:
	var combos := []
	var weights := PackedFloat64Array()
	var cumulative := PackedFloat64Array()
	var total := 0.0

	func append(combo: Array, weight: float) -> void:
		total += weight
		combos.append(combo)
		weights.append(weight)
		cumulative.append(total)

	func sample_combo(rng: RandomNumberGenerator) -> Array:
		return combos[mini(cumulative.bsearch(rng.randf() * total), combos.size() - 1)]

static func likelihood(obs: Dictionary, strength: float, tendency: Dictionary) -> float:
	if obs.action == "check":
		return 1.08 - 0.30 * strength
	var paid := float(obs.get("paid", 0))
	var price := paid / maxf(1, paid + obs.get("pot_before", 0))
	if obs.get("increased_current_bet", false):
		var threshold: float = 0.46 + 0.30 * price - 0.36 * tendency.width - tendency.aggression
		# Keep a bluff tail even facing a large raise.
		return 0.08 + 0.92 / (1.0 + exp(10.0 * (threshold - strength)))
	return 0.15 + 0.85 / (1.0 + exp(8.0 * (0.23 + price * 0.60 - 0.35 * tendency.width - strength)))

static func build_ranges(game: PokerRound, seat: int, opponents: Array, reads: Dictionary,
		budget: AiStrategyBudget) -> Array:
	var unseen := CardUtil.without_known(CardUtil.full_deck(), game.players[seat].hole_cards + game.community_cards)
	var ranges := []
	var histories := {}
	for i in opponents:
		ranges.append(HoldingRange.new())
		histories[i] = []
	for obs in game.public_action_history:
		if histories.has(obs.get("actor")):
			histories[obs.actor].append(obs)
	for a in unseen.size():
		if budget.should_stop():
			return []
		for b in range(a + 1, unseen.size()):
			var cards := [unseen[a], unseen[b]]
			var prior := StartingHandTable.class_strength(StartingHandTable.class_key(cards))
			var features := {0: prior}
			for j in opponents.size():
				var i: int = opponents[j]
				var weight := 1.0
				for obs in histories[i]:
					var n: int = obs.board_before.size()
					if not features.has(n):
						features[n] = texture(cards, obs.board_before, prior)
					weight *= likelihood(obs, features[n], reads[i])
				ranges[j].append(cards, maxf(1e-12, weight))
	return ranges
