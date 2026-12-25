extends RefCounted
## Use a common sampled world and response model for all root actions.
## Finish every leaf through PokerRound, including folds and split pots.
const ActionTree := preload("res://scripts/ai/solver/action_tree.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
const Buckets := preload("res://scripts/ai/master/buckets.gd")

var use_pool := true
var depth := 0
var cuts := 0
var worlds := 0

static func critical(game: PokerRound, desc: Dictionary, weights: Array) -> String:
	if desc.off_tree:
		return "off_tree"
	if desc.raises >= 2:
		return "reraise"
	for p in game.players:
		if p.status == TableState.STATUS_ALL_IN:
			return "side_pot"
	if game.total_pot() >= game.big_blind * 12:
		return "large_pot"
	var ranked := weights.duplicate()
	ranked.sort()
	return "close" if ranked.size() > 1 and ranked[-1] - ranked[-2] < 0.12 else ""

static func refine(game: PokerRound, actions: Array, weights: Array) -> void:
	var seat := game.current_player_index
	var price := game.get_to_call(seat)
	var spr := float(game.players[seat].stack - price) / maxi(1, game.total_pot() + price)
	var size := clampf(sqrt(1.0 + 2.0 * maxf(0.0, spr)) * 0.5 - 0.5, 0.4, 1.35)
	for option in ActionTree.actions(game, [size]):
		if option.action_type == "raise" and not actions.has(option):
			actions.append(option)
			weights.append(0.0)

static func sample(game: PokerRound, seat: int, rng: RandomNumberGenerator) -> PokerRound:
	var cards: Array = game.players[seat].hole_cards
	var deck := CardUtil.without_known(CardUtil.full_deck(), cards + game.community_cards)
	var holes := {seat: cards}
	var live := []
	for i in game.players.size():
		if i != seat and game.players[i].status in ["active", "all_in"]:
			live.append(i)
	# Propose disjoint pairs, prefer hands consistent with public aggression,
	# and return all unused cards before dealing to the next seat.
	for actor in live:
		var evidence := []
		for event in game.public_action_history:
			if event.actor == actor and event.increased_current_bet:
				evidence.append(event)
		var proposals := 1 if evidence.is_empty() else 5
		var mass := []
		for i in proposals:
			_draw(deck, i * 2, rng)
			_draw(deck, i * 2 + 1, rng)
			var possible := deck.slice(2 * i, 2 * i + 2)
			var weight := 1.0
			for event in evidence:
				var strength := Policy.hand_strength(possible, event.board_before)
				var size := float(event.paid) / maxi(1, event.pot_before)
				weight *= 0.10 + pow(strength, 1.5 + minf(size, 2.0))
			mass.append(weight)
		var k := 2 * Policy.choose(Policy.normalize(mass), rng.randf())
		holes[actor] = deck.slice(k, k + 2)
		deck.remove_at(k + 1)
		deck.remove_at(k)
	var required := 5 - game.community_cards.size()
	for i in required:
		_draw(deck, i, rng)
	return ActionTree.world(game, holes, deck.slice(0, required))

static func _draw(deck: Array, i: int, rng: RandomNumberGenerator) -> void:
	var j := rng.randi_range(i, deck.size() - 1)
	var card: Dictionary = deck[j]
	deck[j] = deck[i]
	deck[i] = card

func batch(game: PokerRound, seat: int, actions: Array, rows: Dictionary, budget: AiStrategyBudget) -> Array:
	var root := sample(game, seat, budget.sample_rng)
	if root == null:
		return []
	var draws := []
	var limit := mini(budget.max_depth, 12)
	for i in limit:
		draws.append(budget.sample_rng.randf())
	var values := []
	var model: int = [0, -1, 1][worlds % 3]
	for action in actions:
		if budget.should_stop():
			return []
		var node := ActionTree.child(root, action)
		if node == null:
			return []
		var steps := 1
		while node.stage != "hand_over" and steps < limit:
			if budget.should_stop():
				return []
			var actor := node.current_player_index
			var next := _response(node, actor, rows, draws[steps], model if actor != seat else 0)
			if not node.apply_action(next.action_type, next.amount):
				return []
			steps += 1
		depth = maxi(depth, steps)
		if node.stage != "hand_over":
			cuts += 1
			if not checkdown(node, budget):
				return []
		var payoff := ActionTree.payoffs(root, node)
		if payoff.size() != game.players.size() or payoff.reduce(func(a, b): return a + b, 0) != 0:
			return []
		values.append(payoff[seat])
	worlds += 1
	return values

static func checkdown(node: PokerRound, budget: AiStrategyBudget) -> bool:
	while node.stage != "hand_over":
		if budget.should_stop():
			return false
		if not node.apply_action("call" if node.get_to_call(node.current_player_index) else "check"):
			return false
	return true

func _response(game: PokerRound, seat: int, rows: Dictionary, draw: float, model: int) -> Dictionary:
	var options := Policy.options(game)
	var row := Policy.resolve(game, seat, rows, Buckets.describe(game, seat), use_pool)
	var weights := Policy.project(options, row.weights)
	if model != 0:
		for i in weights.size():
			var tilt := signi(int(options.slots[i]) - 1)
			weights[i] = (weights[i] + 0.01) * pow(2.5, model * tilt)
		Policy.normalize(weights)
	return options.actions[Policy.choose(weights, draw)]

# Compare each action with the passive action on the very same worlds.
# High-variance thin raises need more support than a cheap call.
static func blend(base: Array, totals: Array, squares: Array, worlds_seen: int, pot: int) -> Array:
	var improved := []
	var scores := []
	var scale := maxi(1, pot)
	for i in totals.size():
		var avg := float(totals[i]) / worlds_seen
		var variance := maxf(0.0, squares[i] / worlds_seen - avg * avg)
		var uncertainty := sqrt(variance / maxi(1, worlds_seen - 1))
		scores.append(avg - 0.6 * uncertainty)
	var best := float(scores.max())
	for i in scores.size():
		# A small positive floor keeps off-grid actions available to the search.
		improved.append((0.02 + sqrt(base[i])) * exp((scores[i] - best) / (scale * 0.12)))
	Policy.normalize(improved)
	var fraction := float(worlds_seen) / (worlds_seen + 2)
	for i in improved.size():
		improved[i] = lerpf(base[i], improved[i], fraction)
	return improved
