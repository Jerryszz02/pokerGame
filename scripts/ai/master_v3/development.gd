extends "res://scripts/ai/master_v3/retained.gd"
## A fresh instance takes a copy of explicit ablation flags. No opponent,
## scenario or stream identifiers are passed into a policy.
const Commit := preload("res://scripts/ai/master_v3/commitment.gd")
const Prior := preload("res://scripts/ai/master_v3/prior.gd")
const Entry := preload("res://scripts/ai/master_v3/entry.gd")
const Paired := preload("res://scripts/ai/master_v3/paired.gd")
const Opposition := preload("res://scripts/ai/master_v3/opposition.gd")
const FreeFlop := preload("res://scripts/ai/master_v3/free_flop.gd")
const Joint := preload("res://scripts/ai/master_v3/joint.gd")
const Recourse := preload("res://scripts/ai/master_v3/recourse.gd")
const Independent := preload("res://scripts/ai/master_v3/independent_seats.gd")
const Sizing := preload("res://scripts/ai/master_v3/sizing.gd")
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
	if g.stage=="preflop" and (flags.has("commit") or flags.get("pairs")=="full" or flags.has("recourse") or flags.has("pre_seats")):
		var base := Entry.opening(g,s,budget.action_rng.randf(),"original")
		if not budget.checkpoint(base,1,0):
			return {}
		var solver: Search = Search.new()
		if flags.has("recourse"):
			solver.work_limit = Recourse.ROOT_LIMIT
		if flags.has("commit"):
			var guarded := Commit.new()
			guarded.initialize(g,base.analysis,flags.commit=="guard")
			solver = guarded
		run_search(g,budget,solver,false)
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
		if mixed and not flags.has("seats"):
			var scenarios := Opposition.new()
			if flags.has("recourse"):
				var replies := Recourse.new()
				replies.closing_only = flags.recourse=="closed"
				scenarios = replies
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
		run_search(g,budget,solver,mixed and flags.post!="reply")
		return {}
	return super.decide(g,s,budget)

func run_search(g: PokerRound, budget: AiStrategyBudget, solver: Search, varied: bool) -> void:
	var key := "pre_seats" if g.stage=="preflop" else "seats"
	if flags.has(key):
		solver.ranges = Independent.new(g,budget.sample_rng.seed,flags[key]=="shared")
	elif flags.has("pairs"):
		var joint := Joint.new(g,{})
		joint.projection = flags.pairs
		var shifts := Opposition.SHIFTS if varied else [[0.0,0.0]]
		if not joint.prepare(g,budget,shifts):
			return
		solver.ranges = joint
	else:
		solver.ranges = Prior.new(g,{})
	var menu := [0.0,0.55,1.0]
	if g.stage!="preflop" and flags.has("sizes"):
		menu = Sizing.menu(g,flags.sizes)
	solver.solve(g,budget,Search.ActionTree.actions(g,menu))
