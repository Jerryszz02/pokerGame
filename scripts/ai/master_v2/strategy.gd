extends RefCounted
## Offline entry, loaded only through an explicit P0 request.
const Policy := preload("res://scripts/ai/master/policy.gd")
const State := preload("res://scripts/ai/master_v2/state.gd")
const Library := preload("res://scripts/ai/master_v2/library.gd")

const Rollout := preload("res://scripts/ai/master_v2/rollout.gd")

var mode := "table"
var directory := Library.DEFAULT

func decide(game: PokerRound, seat: int, budget: AiStrategyBudget) -> Dictionary:
	var shard := State.shard(game, seat)
	var data := {} if mode in ["prior", "search"] else Library.read(directory, shard)
	if data.has("error"):
		return {"action_type": "fold" if game.get_to_call(seat) else "check", "amount": 0,
			"decision_label": "master unavailable", "analysis": {"reason": data.error, "shard": shard},
			"fallback_strategy": "check_fold"}
	var row := Library.resolve(game, seat, data, mode == "fixed")
	var opts := Policy.options(game)
	var weights := Policy.project(opts, row.weights)
	var draw := budget.action_rng.randf()
	var meta := {"mode": mode, "source": row.source, "shard": shard, "ess": row.ess,
		"blend": row.blend, "off_tree": row.desc.off_tree, "worlds": 0}
	var choice: Dictionary = opts.actions[Policy.choose(weights, draw)].duplicate()
	choice.decision_label = "M2 base"
	choice.analysis = meta
	if mode in ["search", "both"] and budget.max_depth > 0 and budget.max_samples > 1:
		meta.trigger = Rollout.Search.critical(game, row.desc, weights)
		if not meta.trigger.is_empty():
			if budget.checkpoint(choice, 1, 0):
				Rollout.run(game, seat, budget, data, opts, weights, draw, meta)
			return {}
	return choice
