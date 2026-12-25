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

## A quick estimate can use the very same legal probe deals before the
## reference tree is complete. Keep the public sample unmodified.
static func probe_worlds(game: PokerRound, seats: Array, public: Dictionary) -> Array:
	var worlds := []
	for opponent in public.ranges[1]:
		var holes := {seats[0]: game.players[seats[0]].hole_cards, seats[1]: opponent.cards}
		for board in public.boards:
			var world := ActionTree.world(game, holes, board)
			if world != null:
				worlds.append(world)
	return worlds

static func solve(game: PokerRound, seats: Array, budget: AiStrategyBudget, public: Dictionary) -> Dictionary:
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
	var probs: Array = response.policy()[key]
	var stress := {}
	if river:
		stress = jam_payoffs(game, seats, subset, fixed)
	return {"probs": probs, "moves": subset.children[0].actions, "stress": stress,
		"worlds": tree.children.size() + subset.children.size(), "probes": subset.children.size(),
		"nodes": builder.nodes + probe.nodes, "depth": maxi(builder.depth, probe.depth),
		"cutoffs": builder.cutoffs + probe.cutoffs, "leaves": builder.leaves + probe.leaves}

## The sampled equilibrium can assign nearly zero probability to calling a
## large bluff. Test its value against extra calls on the *same* probe deals.
## Only river overbets have two terminal replies and a checkdown benchmark.
static func jam_payoffs(game: PokerRound, seats: Array, probe: Dictionary, fixed: Dictionary) -> Dictionary:
	var seat: int = seats[0]
	var other: int = seats[1]
	var owed := game.get_to_call(seat)
	var extra := mini(int(game.players[seat].stack) - owed, game.players[other].stack)
	if extra <= game.total_pot() + owed or probe.children[0].actions.back().action_type != "all_in":
		return {}
	var passive := int(owed > 0)
	var total := 0.0
	var squares := 0.0
	var calls := 0.0
	var gain := 0.0
	var called_gain := 0.0
	for i in probe.children.size():
		var branch: Dictionary = probe.children[i]
		var reply: Dictionary = branch.children.back()
		var check: Dictionary = branch.children[passive]
		if not check.has("value"):
			check = check.children[0]
		if not check.has("value") or not reply.has("key") or reply.actions.size() != 2:
			return {}
		var w := float(probe.weights[i])
		var p := float(fixed[reply.key][1])
		var folded := float(reply.children[0].value)
		var called := float(reply.children[1].value)
		total += w
		squares += w * w
		calls += w * p
		gain += w * (lerpf(folded, called, p) - check.value)
		called_gain += w * (called - check.value)
	return {"total": total, "squares": squares, "calls": calls, "gain": gain, "called_gain": called_gain}

## Pool complete batches. Move only the unsupported shove mass to check/call.
## Preserve the exact draw-to-action mapping for all other choices.
static func stress_jam(moments: Dictionary, probs: Array, passive: int, draw: float) -> Dictionary:
	if moments.is_empty():
		return {}
	var total := float(moments.total)
	var effective: float = total * total / moments.squares
	# A call rate at this level would still miss all n trials 5% of the
	# time. It sets a sensitivity scale, not a confidence bound on real play.
	var missing := 1.0 - pow(0.05, 1.0 / effective)
	var stressed := lerpf(moments.gain, moments.called_gain, missing) / total
	if stressed < 0.0:
		var mass := float(probs.back())
		var start := 0.0 if passive == 0 else float(probs[0])
		if draw >= 1.0 - mass:
			draw = start + 0.5 * (probs[passive] + mass)
		elif draw >= start + probs[passive]:
			draw += mass
		probs[passive] += mass
		probs[probs.size() - 1] = 0.0
	return {"predicted_call": moments.calls / total, "additional_mix": missing,
		"raw_gain": moments.gain / total, "stressed_gain": stressed, "effective": effective, "draw": draw}
