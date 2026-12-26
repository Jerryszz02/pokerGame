extends RefCounted
## Offline entry, loaded only through an explicit P0 request.
const Policy := preload("res://scripts/ai/master/policy.gd")
const State := preload("res://scripts/ai/master_v2/state.gd")
const Library := preload("res://scripts/ai/master_v2/library.gd")
const Rollout := preload("res://scripts/ai/master_v2/rollout.gd")
const Local := preload("res://scripts/ai/master_v2/local.gd")
const Terminal := preload("res://scripts/ai/master_v2/terminal.gd")
const Ranges := preload("res://scripts/ai/master_v2/ranges.gd")

var mode := "local"
var directory := Library.DEFAULT

func decide(game: PokerRound, seat: int, budget: AiStrategyBudget) -> Dictionary:
	var shard := State.shard(game, seat)
	var data := {} if mode in ["prior", "search", "local_only"] else Library.read(directory, shard)
	if data.has("error"):
		return {"action_type": "fold" if game.get_to_call(seat) else "check", "amount": 0,
			"decision_label": "master unavailable", "analysis": {"reason": data.error, "shard": shard},
			"fallback_strategy": "check_fold"}
	var row := Library.resolve(game, seat, data, mode == "fixed")
	var opts := Policy.options(game)
	var weights := Policy.project(opts, row.weights)
	var local_mode := mode in ["local", "local_only", "passive", "pricing", "guard", "hybrid"]
	var jam: int = opts.slots.find(6)
	# Sparse rows learned too many deep open shoves. Keep these as solver
	# proposals, with the passive move as the fallback pending confirmation.
	var call := game.get_to_call(seat)
	var deep: bool = game.players[seat].stack - call > 1.5 * (game.total_pot() + call)
	if local_mode and deep and jam >= 0:
		weights[opts.slots.find(1)] += weights[jam]
		weights[jam] = 0.0
	var draw := budget.action_rng.randf()
	var meta := {"mode": mode, "source": row.source, "shard": shard, "ess": row.ess,
		"blend": row.blend, "off_tree": row.desc.off_tree, "worlds": 0}
	var choice: Dictionary = opts.actions[Policy.choose(weights, draw)].duplicate()
	choice.decision_label = "M2 base"
	choice.analysis = meta
	var critical: bool = Terminal.closes(game, seat) or row.desc.raises >= 2
	for player in game.players:
		critical = critical or player.status == "all_in"
	var rollout: bool = mode in ["search", "both"] or (mode == "hybrid" and not critical)
	if rollout and budget.max_depth > 0 and budget.max_samples > 1:
		meta.trigger = Rollout.Search.critical(game, row.desc, weights)
		if not meta.trigger.is_empty():
			if budget.checkpoint(choice, 1, 0):
				Rollout.run(game, seat, budget, data, opts, weights, draw, meta, 13 if mode == "hybrid" else budget.max_samples)
			return {}
	if mode in ["local", "local_only", "passive", "pricing", "hybrid"] and budget.max_depth > 0 and budget.max_samples >= 9:
		var closing := Terminal.closes(game, seat)
		meta.trigger = "all_in" if closing else Rollout.Search.critical(game, row.desc, weights)
		if not closing and (mode == "pricing" or meta.trigger.is_empty() or (game.stage == "preflop" and row.desc.raises < 2)):
			return choice
		meta.pending_search = true
		if not budget.checkpoint(choice, 1, 0):
			return {}
		var ranges := Ranges.new(game, seat, budget.stats_by_seat)
		meta.pending_search = false
		if closing:
			Terminal.new().solve(ranges, budget, meta)
		else:
			var solver := Local.new(data, budget)
			solver.passive_tail = mode == "passive"
			solver.solve(ranges, opts, weights, choice, meta)
		return {}
	return choice
