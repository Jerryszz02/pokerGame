extends RefCounted
## Offline entry, loaded only through an explicit P0 request.
const Policy := preload("res://scripts/ai/master/policy.gd")
const State := preload("res://scripts/ai/master_v2/state.gd")

func decide(game: PokerRound, seat: int, budget: AiStrategyBudget) -> Dictionary:
	var opts := Policy.options(game)
	var weights := Policy.project(opts, Policy.prior(game, seat))
	var choice: Dictionary = opts.actions[Policy.choose(weights, budget.action_rng.randf())].duplicate()
	choice.decision_label = "M2 prior"
	choice.analysis = {"mode": "prior", "source": "prior", "shard": State.shard(game, seat)}
	return choice
