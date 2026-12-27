extends RefCounted
const Search := preload("res://scripts/ai/master_v3/search.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
const Pre := preload("res://scripts/ai/hard/preflop.gd")
var verify := true
var deep := false
var search := true

func decide(g: PokerRound, s: int, budget: AiStrategyBudget) -> Dictionary:
	var draw := budget.action_rng.randf()
	var base: Dictionary
	if g.stage == "preflop":
		base = Pre.decide(g,s,PersonalityProfiles.normalize_profile(g.players[s].personality),{},draw)
	else:
		var opts := Policy.options(g)
		base = opts.actions[Policy.choose(Policy.project(opts,Policy.prior(g,s)),draw)].duplicate()
		base.decision_label = "M3 prior"
	if not search or budget.max_depth < 1:
		return base
	if not budget.checkpoint(base,1,0):
		return {}
	var solver := Search.new()
	solver.verify = verify
	solver.streets = mini(4,budget.max_depth) if deep else 1
	var sizes := [0.0,0.35,0.72,1.0,1.45] if deep else [0.0,0.55,1.0]
	solver.solve(g,budget,Search.ActionTree.actions(g,sizes))
	return {}
