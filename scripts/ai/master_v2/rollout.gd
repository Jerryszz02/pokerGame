extends RefCounted
## Phase 3 benchmark search. The same optional library feeds every seat.
const Library := preload("res://scripts/ai/master_v2/library.gd")
const ActionTree := preload("res://scripts/ai/solver/action_tree.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
const Search := preload("res://scripts/ai/master/search.gd")

static func response(node: PokerRound, data: Dictionary, draw: float) -> Dictionary:
	var row := Library.resolve(node, node.current_player_index, data)
	var opts := Policy.options(node)
	return opts.actions[Policy.choose(Policy.project(opts, row.weights), draw)]

static func run(game: PokerRound, seat: int, budget: AiStrategyBudget, data: Dictionary,
		opts: Dictionary, weights: Array, draw: float, meta: Dictionary, cap: int) -> void:
	var totals := []
	totals.resize(weights.size())
	totals.fill(0.0)
	var squares := totals.duplicate()
	var depth := 0
	meta.solver = "rollout"
	for count in range(1, mini(budget.max_samples, cap)):
		if budget.should_stop():
			return
		var root := Search.sample(game, seat, budget.sample_rng)
		var draws := []
		for i in budget.max_depth:
			draws.append(budget.sample_rng.randf())
		var outcomes := []
		for move in opts.actions:
			if budget.should_stop():
				return
			var node := ActionTree.child(root, move)
			var steps := 1
			while node.stage != "hand_over" and steps < budget.max_depth:
				if budget.should_stop():
					return
				var reply := response(node, data, draws[steps])
				if not node.apply_action(reply.action_type, reply.amount):
					push_error("Illegal simulation")
					return
				steps += 1
			depth = maxi(depth, steps)
			if not Search.checkdown(node, budget):
				return
			outcomes.append(ActionTree.payoffs(root, node)[seat])
		for i in outcomes.size():
			var delta: float = outcomes[i] - outcomes[opts.slots.find(1)]
			totals[i] += delta
			squares[i] += delta * delta
		var refined := Search.blend(weights, totals, squares, count, game.total_pot())
		var result: Dictionary = opts.actions[Policy.choose(refined, draw)].duplicate()
		result.decision_label = "M2 rollout"
		meta.worlds = count
		result.analysis = meta
		if not budget.checkpoint(result, count + 1, depth):
			return
