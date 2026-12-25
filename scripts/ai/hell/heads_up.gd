extends RefCounted
const ActionTree = preload("res://scripts/ai/solver/action_tree.gd")
const Solver = preload("res://scripts/ai/solver/cfr.gd")
const Subgame = preload("res://scripts/ai/solver/subgame.gd")
const Rollout = preload("res://scripts/ai/hell/rollout.gd")
const ITERATIONS := 24
const RESPONSE_STEPS := 12
const MAX_NODES := 1024
const MEMORY_BYTES := 8 * 1024 * 1024

# Sample BOTH reference ranges and the public runouts without conditioning on
# hero. Freeze that strategy before introducing the actual hand as a probe.
static func draw_public(game: PokerRound, seats: Array, rng: RandomNumberGenerator, boards: int) -> Dictionary:
	var deck := CardUtil.without_known(CardUtil.full_deck(), game.community_cards)
	var ranges := [[], []]
	for side in 2:
		var pressure := 0
		for event in game.public_action_history:
			if event.get("actor") == seats[side] and event.get("increased_current_bet", false):
				pressure += 1
		for i in 2 + side:
			var pair := [Rollout.draw(deck, rng), Rollout.draw(deck, rng)]
			var weight := 1.0
			if pressure > 0:
				var strength := StartingHandTable.class_strength(StartingHandTable.class_key(pair))
				weight = pow(0.35 + strength, mini(pressure, 3))
			ranges[side].append({"cards": pair, "weight": weight})
	var runouts := []
	for i in boards:
		var cards := []
		for j in 5 - game.community_cards.size():
			cards.append(Rollout.draw(deck, rng))
		runouts.append(cards)
	return {"ranges": ranges, "boards": runouts}

static func solve(game: PokerRound, seats: Array, budget: AiStrategyBudget, boards: int) -> Dictionary:
	var public := draw_public(game, seats, budget.sample_rng, boards)
	# With disjoint opposing pairs at least one always survives two hero
	# blockers. Reject a fully blocked board sample before spending any work.
	var own: Array = game.players[seats[0]].hole_cards
	var supported := false
	for runout in public.boards:
		if not runout.has(own[0]) and not runout.has(own[1]):
			supported = true
	if not supported:
		return {"error": "blocked_runout"}
	var river := game.stage == "river"
	# Reserve space for both the input tree and its compiled nodes. Limit
	# long histories by their serialized visible-key size as well as node count.
	var key := ActionTree.info_key(game, seats[0])
	var capacity := mini(MAX_NODES, floori(float(MEMORY_BYTES) / (8192 + key.length() * 4)))
	var options := {"sizes": [0.5], "raises": 2 if river else 1, "shove": river,
		"depth": mini(budget.max_depth, 4 if river else 3), "max_nodes": capacity,
		"estimate": Rollout.estimate.bind(budget.should_stop)}
	var builder := Subgame.new()
	var tree := builder.build(game, seats, public.ranges, public.boards, options, budget.should_stop)
	if tree.is_empty():
		return {"error": builder.stopped}
	var reference := Solver.new(tree, "plus")
	for i in ITERATIONS:
		if budget.should_stop():
			return {"error": "budget"}
		reference.step()
	var fixed := reference.policy()
	var probe := Subgame.new()
	var actual := [{"cards": game.players[seats[0]].hole_cards, "weight": 1.0}]
	options.max_nodes -= builder.nodes
	var subset := probe.build(game, seats, [actual, public.ranges[1]], public.boards, options, budget.should_stop)
	if subset.is_empty():
		return {"error": probe.stopped}
	var response := Solver.new(subset, "plus")
	for i in RESPONSE_STEPS:
		if budget.should_stop() or not response.step_against(0, fixed):
			return {"error": "response"}
	return {"probs": response.policy()[key], "moves": subset.children[0].actions,
		"worlds": tree.children.size() + subset.children.size(), "probes": subset.children.size(),
		"nodes": builder.nodes + probe.nodes, "depth": maxi(builder.depth, probe.depth),
		"cutoffs": builder.cutoffs + probe.cutoffs, "leaves": builder.leaves + probe.leaves}
