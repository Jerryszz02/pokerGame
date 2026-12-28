extends "res://scripts/ai/master_v3/anchored.gd"
## Offline replay only. No shared experimental flags or learned tables.
const VERSION := "m3-mixed"
const SAMPLES := 73
const DEPTH := 4
const Solver := preload("res://scripts/ai/master_v3/opposition.gd")
const Ranges := preload("res://scripts/ai/master_v3/prior.gd")

func decide(g: PokerRound, s: int, budget: AiStrategyBudget) -> Dictionary:
	if g.stage=="preflop":
		return super.decide(g,s,budget)
	var options := Policy.options(g)
	var p := Policy.project(options,Policy.prior(g,s))
	var base: Dictionary = options.actions[Policy.choose(p,budget.action_rng.randf())].duplicate()
	base.decision_label = "M3 prior"
	if budget.max_depth<1:
		return base
	if not budget.checkpoint(base,1,0):
		return {}
	var solver := Solver.new()
	solver.ranges = Ranges.new(g,{})
	solver.solve(g,budget,Search.ActionTree.actions(g,[0.0,0.55,1.0]))
	return {}
