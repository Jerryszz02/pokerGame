extends RefCounted
## Offline P0 candidate. Each invocation owns its solver and sample stream.
const ActionTree = preload("res://scripts/ai/solver/action_tree.gd")
const Preflop = preload("res://scripts/ai/hell/preflop.gd")
const HeadsUp = preload("res://scripts/ai/hell/heads_up.gd")
const Rollout = preload("res://scripts/ai/hell/rollout.gd")
const VERSION := "d3"
const MAX_WORLDS := 64

func decide(game: PokerRound, seat: int, budget: AiStrategyBudget) -> Dictionary:
	# The training grid has no side-pot rows. Price those hands directly.
	if game.stage == "preflop" and not _multiway_all_in(game):
		var row := Preflop.lookup(game, seat)
		if row.is_empty():
			return safe(game, seat, "invalid_table")
		return choose(row.moves, row.probs, budget, {"mode": "table", "rows": row.rows,
			"tier": row.tier, "table_version": row.version, "equity": row.equity,
			"price": row.price, "raises": row.raises, "opponents": row.opponents, "position": row.position})
	if budget.max_depth < 1:
		return safe(game, seat, "depth_limit")
	var seats := [seat]
	for i in game.players.size():
		if i != seat and game.players[i].status in ["active", "all_in"]:
			seats.append(i)
	if use_solver() and seats.size() == 2 and budget.max_samples >= 9 and budget.max_depth >= 2:
		_heads_up(game, seats, budget)
	else:
		rollouts(game, seat, budget, "small_budget" if seats.size() == 2 and use_solver() else "")
	return {}

func use_solver() -> bool:
	return true

static func _multiway_all_in(game: PokerRound) -> bool:
	if game.active_player_count() < 3:
		return false
	for player in game.players:
		if player.status == "all_in":
			return true
	return false

func _heads_up(game: PokerRound, seats: Array, budget: AiStrategyBudget) -> void:
	var completed := 0
	var batches := 0
	var probes := 0
	var nodes := 0
	var leaves := 0
	var cutoffs := 0
	var totals := []
	var moments := {}
	var cap := mini(MAX_WORLDS, budget.max_samples)
	while cap - completed >= 9 and not budget.should_stop():
		var boards := 2 if game.stage != "river" and cap - completed >= 18 and (batches > 0 or cap < 27) else 1
		var public := HeadsUp.draw_public(game, seats, budget.sample_rng, boards)
		var worlds := HeadsUp.probe_worlds(game, seats, public)
		if worlds.is_empty():
			if completed == 0:
				rollouts(game, seats[0], budget, "blocked_runout")
			return
		# Keep the same action draw for provisional and solved frequencies.
		# The provisional worlds are a subset of the solve, counted only once.
		var draw := budget.action_rng.randf()
		if completed == 0:
			rollouts(game, seats[0], budget, "pending_solve", worlds, draw)
			if budget.should_stop():
				return
		var batch := HeadsUp.solve(game, seats, budget, public)
		if batch.has("error"):
			return
		if totals.is_empty():
			totals.resize(batch.moves.size())
			totals.fill(0.0)
		batches += 1
		completed += batch.worlds
		probes += batch.probes
		nodes += batch.nodes
		leaves += batch.leaves
		cutoffs += batch.cutoffs
		var probs := []
		for i in totals.size():
			totals[i] += batch.probs[i] * batch.probes
			probs.append(totals[i] / probes)
		for key in batch.stress:
			moments[key] = moments.get(key, 0.0) + batch.stress[key]
		var passive := int(game.get_to_call(seats[0]) > 0)
		var stress := HeadsUp.stress_jam(moments, probs, passive, draw)
		draw = stress.get("draw", draw)
		var choice := choose(batch.moves, probs, budget, {"mode": "range_cfr_plus", "stress": stress,
			"batches": batches, "iterations": batches * HeadsUp.ITERATIONS,
			"response_steps": batches * HeadsUp.RESPONSE_STEPS, "probe_worlds": probes,
			"nodes": nodes, "cutoffs": cutoffs, "leaves": leaves,
			"cutoff_rate": float(cutoffs) / leaves, "solver_version": ActionTree.VERSION}, draw)
		if not budget.checkpoint(choice, completed, batch.depth):
			return

func rollouts(game: PokerRound, seat: int, budget: AiStrategyBudget, reason: String,
		probes: Array = [], draw: float = -1.0) -> void:
	var pending := not probes.is_empty()
	var moves := ActionTree.actions(game, [0.5] if pending else [0.5, 1.0], pending and game.stage == "river")
	var totals := []
	totals.resize(moves.size())
	totals.fill(0.0)
	var cutoffs := 0
	var deepest := 1
	var limit := mini(6, budget.max_depth) - 1
	var count := probes.size() if pending else mini(MAX_WORLDS, budget.max_samples)
	for k in count:
		if budget.should_stop():
			return
		var world: PokerRound = probes[k] if pending else Rollout.sample(game, seat, budget.sample_rng)
		for i in moves.size():
			if world == null or budget.should_stop():
				return
			var child := ActionTree.child(world, moves[i])
			if child == null:
				return
			var result := Rollout.finish(game, child, seat, k % 3, limit, budget.should_stop)
			if result.is_empty():
				return
			totals[i] += result.value
			cutoffs += int(result.cutoff)
			deepest = maxi(deepest, 1 + result.depth)
		var probs := []
		var peak: float = totals.max()
		var sum := 0.0
		for value in totals:
			var mass := exp((value - peak) / ((k + 1) * maxf(1.0, 0.08 * game.total_pot())))
			probs.append(mass)
			sum += mass
		for i in probs.size():
			probs[i] /= sum
		var choice := choose(moves, probs, budget, {"mode": "paired_rollout", "reason": reason,
			"cutoff_rate": float(cutoffs) / ((k + 1) * moves.size()), "cutoffs": cutoffs}, draw)
		if not reason.is_empty():
			choice.fallback_strategy = "hell_rollout"
		if not budget.checkpoint(choice, k + 1, deepest):
			return

static func choose(moves: Array, probs: Array, budget: AiStrategyBudget, analysis: Dictionary,
		draw: float = -1.0) -> Dictionary:
	if draw < 0.0:
		draw = budget.action_rng.randf()
	var index := 0
	while index + 1 < probs.size() and draw >= probs[index]:
		draw -= probs[index]
		index += 1
	var choice: Dictionary = moves[index].duplicate()
	analysis.actions = moves
	analysis.frequencies = probs
	choice.analysis = analysis
	choice.decision_label = "地狱候选 " + analysis.mode
	return choice

static func safe(game: PokerRound, seat: int, reason: String) -> Dictionary:
	return {"action_type": "check" if game.get_to_call(seat) == 0 else "fold",
		"amount": 0, "decision_label": "安全回退", "fallback_strategy": "check_fold",
		"analysis": {"mode": "safe", "reason": reason}}
