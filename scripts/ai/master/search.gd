extends RefCounted
## A world is complete only after all root actions have faced all three
## continuation models. Share the same deal and continuation draws throughout.
const ActionTree := preload("res://scripts/ai/solver/action_tree.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
const Table := preload("res://scripts/ai/master/table.gd")
const Buckets := preload("res://scripts/ai/master/buckets.gd")

var depth := 0
var cuts := 0

static func critical(game: PokerRound, desc: Dictionary, weights: Array) -> String:
	if desc.off_tree:
		return "off_tree"
	if desc.raises >= 2:
		return "reraise"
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
	var required := live.size() * 2 + 5 - game.community_cards.size()
	for i in required:
		var j := rng.randi_range(i, deck.size() - 1)
		var swap: Dictionary = deck[j]
		deck[j] = deck[i]
		deck[i] = swap
	for i in live.size():
		holes[live[i]] = deck.slice(2 * i, 2 * i + 2)
	return ActionTree.world(game, holes, deck.slice(2 * live.size(), required))

func batch(game: PokerRound, seat: int, actions: Array, rows: Dictionary, budget: AiStrategyBudget) -> Array:
	var root := sample(game, seat, budget.sample_rng)
	if root == null:
		return []
	var draws := []
	var limit := mini(budget.max_depth, 12)
	for i in limit:
		draws.append(budget.sample_rng.randf())
	var values := []
	for action in actions:
		var ev := 0.0
		for model in [0, -1, 1]:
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
			if node.stage == "hand_over":
				ev += ActionTree.payoffs(root, node)[seat]
			else:
				cuts += 1
				var equity := 0.0
				if node.players[seat].status != "folded":
					equity = pow(Policy.estimate(node, seat), node.active_player_count() - 1)
				ev += equity * node.total_pot() - node.players[seat].total_bet
		values.append(ev / 3.0)
	return values

static func _response(game: PokerRound, seat: int, rows: Dictionary, draw: float, model: int) -> Dictionary:
	var options := Policy.options(game)
	var row := Table.lookup(rows, Buckets.describe(game, seat).keys)
	var weights := Policy.project(options, row if not row.is_empty() else Policy.prior(game, seat))
	if model != 0:
		for i in weights.size():
			var tilt := signi(int(options.slots[i]) - 1)
			weights[i] = (weights[i] + 0.01) * pow(2.5, model * tilt)
		Policy.normalize(weights)
	return options.actions[Policy.choose(weights, draw)]

static func blend(base: Array, totals: Array, worlds: int, pot: int) -> Array:
	var improved := []
	var best := float(totals.max())
	for value in totals:
		improved.append(exp((value - best) / (worlds * maxi(1, pot) * 0.3)))
	Policy.normalize(improved)
	var fraction := minf(0.8, float(worlds) / (worlds + 4))
	for i in improved.size():
		improved[i] = lerpf(base[i], improved[i], fraction)
	return improved
