extends "res://scripts/ai/master_v3/pinned.gd"
## Development ablation. Use the original public eligibility test so that
## a higher search horizon cannot move a closed call or an opening policy.
const Continuation := preload("res://scripts/ai/master_v3/continuation.gd")

func decide(g: PokerRound, s: int, budget: AiStrategyBudget) -> Dictionary:
	if budget.max_depth<2 or not Continuation.needs_turn(g,s):
		return super.decide(g,s,budget)
	var options := Policy.options(g)
	var p := Policy.project(options,Policy.prior(g,s))
	var base: Dictionary = options.actions[Policy.choose(p,budget.action_rng.randf())].duplicate()
	base.decision_label = "M3 prior"
	if not budget.checkpoint(base,1,0):
		return {}
	var solver := Solver.new()
	solver.streets = mini(budget.max_depth,3 if g.stage=="flop" else 2)
	solver.ranges = Ranges.new(g,{})
	solver.solve(g,budget,Search.ActionTree.actions(g,[0.0,0.55,1.0]))
	return {}
