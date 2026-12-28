extends "res://scripts/ai/master_v3/retained.gd"
## A fresh instance takes a copy of explicit ablation flags. No opponent,
## scenario or stream identifiers are passed into a policy.
const Commit := preload("res://scripts/ai/master_v3/commitment.gd")
const Prior := preload("res://scripts/ai/master_v3/prior.gd")
const Entry := preload("res://scripts/ai/master_v3/entry.gd")
const Paired := preload("res://scripts/ai/master_v3/paired.gd")
const Opposition := preload("res://scripts/ai/master_v3/opposition.gd")
const FreeFlop := preload("res://scripts/ai/master_v3/free_flop.gd")
static var settings := {}
var flags: Dictionary

static func configure(options: Dictionary) -> void:
	settings = options.duplicate(true)

func _init() -> void:
	super()
	flags = settings.duplicate(true)

func decide(g: PokerRound, s: int, budget: AiStrategyBudget) -> Dictionary:
	if g.stage == "preflop" and g.get_to_call(s) < 6*g.big_blind and g.get_to_call(s) < g.players[s].stack:
		return Entry.opening(g,s,budget.action_rng.randf(),flags.get("entry","original"))
	if g.stage=="preflop" and flags.has("commit"):
		var base := Entry.opening(g,s,budget.action_rng.randf(),"original")
		if not budget.checkpoint(base,1,0):
			return {}
		var solver := Commit.new()
		solver.initialize(g,base.analysis,flags.commit=="guard")
		solver.ranges = Prior.new(g,{})
		solver.solve(g,budget,Search.ActionTree.actions(g,[0.0,0.55,1.0]))
		return {}
	if g.stage != "preflop" and flags.has("post"):
		if flags.post=="late" and g.stage=="flop":
			return super.decide(g,s,budget)
		var opts := Policy.options(g)
		var weights := Policy.project(opts,Policy.prior(g,s))
		var base: Dictionary = opts.actions[Policy.choose(weights,budget.action_rng.randf())].duplicate()
		base.decision_label = "M3 prior"
		if not budget.checkpoint(base,1,0):
			return {}
		var mixed: bool = flags.post=="mixed" or (flags.post in ["late","staged","reply"] and g.stage!="flop")
		var solver: Search
		if mixed:
			var scenarios := Opposition.new()
			scenarios.response_only = flags.post=="reply"
			if flags.has("free") and g.stage=="flop" and g.get_to_call(s)==0:
				if flags.free=="turn":
					scenarios.streets = mini(2,budget.max_depth)
				else:
					var comparison := FreeFlop.new()
					comparison.guard = flags.free
					comparison.block = (budget.max_samples-1)/3
					scenarios = comparison
			solver = scenarios
		else:
			solver = Paired.new()
		solver.ranges = Prior.new(g,{})
		solver.solve(g,budget,Search.ActionTree.actions(g,[0.0,0.55,1.0]))
		return {}
	return super.decide(g,s,budget)
