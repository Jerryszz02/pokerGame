extends "res://scripts/ai/master_v3/retained.gd"
## A fresh instance takes a copy of explicit ablation flags. No opponent,
## scenario or stream identifiers are passed into a policy.
const Commit := preload("res://scripts/ai/master_v3/commitment.gd")
const Prior := preload("res://scripts/ai/master_v3/prior.gd")
const Entry := preload("res://scripts/ai/master_v3/entry.gd")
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
	return super.decide(g,s,budget)
