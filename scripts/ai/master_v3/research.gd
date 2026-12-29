extends "res://scripts/ai/master_v3/strategy.gd"
## Offline harness installs only this strategy's own ablations and local
## blueprint. No seat ids, opponent configurations or deal identity.
const Prior := preload("res://scripts/ai/master_v3/prior.gd")
const Posterior := preload("res://scripts/ai/master_v3/posterior.gd")
const Blueprint := preload("res://scripts/ai/master_v3/blueprint.gd")
static var options := {}
static var library: Blueprint
static var loaded := ""

static func configure(settings: Dictionary) -> bool:
	options = settings.duplicate()
	var path: String = options.get("table","")
	if not path.is_empty() and loaded != path:
		var candidate := Blueprint.new()
		if not candidate.load_table(path):
			return false
		library = candidate
		loaded = path
	return true

func decide(g: PokerRound, s: int, budget: AiStrategyBudget) -> Dictionary:
	var history: String = options.get("history","prior")
	var counts := budget.stats_by_seat if history == "table" else {}
	var model: Prior
	if history == "prior":
		model = Prior.new(g,{})
	elif history != "none":
		model = Posterior.new(g,counts)
	var draw := budget.action_rng.randf()
	var base: Dictionary
	var trained: bool = not options.get("table","").is_empty()
	if g.stage == "preflop":
		var reads := {}
		if options.get("position",false):
			for j in g.players.size():
				if j != s and g.players[j].status in ["active","all_in"]:
					reads[j] = Prior.Model.tendencies(counts.get(j,{}))
		base = Pre.decide(g,s,PersonalityProfiles.normalize_profile(g.players[s].personality),reads,draw)
	else:
		var opts := Policy.options(g)
		base = opts.actions[Policy.choose(Policy.project(opts,Policy.prior(g,s)),draw)].duplicate()
		base.decision_label = "M3 base"
	var supported: bool = trained and g.players.size() == 4 and g.players[s].stack+g.players[s].total_bet == 50*g.big_blind
	if supported:
		var opts := Blueprint.State.options(g)
		var p := library.distribution(g,s,opts,base)
		base = opts.actions[Policy.choose(p,budget.action_rng.randf())].duplicate()
		base.decision_label = "M3 learned"
	var call := g.get_to_call(s)
	if not options.get("search",true) or budget.max_depth == 0:
		return base
	if g.stage == "preflop" and call < 6*g.big_blind and call < g.players[s].stack:
		return base
	if not budget.checkpoint(base,1,0):
		return {}
	var solver: Search = preload("res://scripts/ai/master_v3/paired.gd").new() if options.get("pooled",false) else Search.new()
	if supported and options.get("respond_from_table",false):
		var learned := preload("res://scripts/ai/master_v3/learned_search.gd").new()
		learned.table = library
		solver = learned
	if options.get("integrate",false) and g.stage == "river":
		solver = preload("res://scripts/ai/master_v3/river.gd").new()
	if options.get("allocation",false):
		solver.work_limit = preload("res://scripts/ai/master_v3/allocation.gd").limit(g,s,budget.max_samples)
	solver.ranges = model
	solver.verify = options.get("verify",true)
	var advanced: bool = options.get("deep",false)
	if options.get("late_only",false):
		advanced = advanced and g.active_player_count()==2 and g.stage in ["turn","river"]
	solver.streets = mini(4,budget.max_depth) if advanced else 1
	if options.get("realize",false) and preload("res://scripts/ai/master_v3/continuation.gd").needs_turn(g,s):
		solver.streets = mini(2,budget.max_depth)
	var sizes := [0.0,0.35,0.55,0.72,1.0,1.45] if advanced else [0.0,0.55,1.0]
	solver.solve(g,budget,Search.ActionTree.actions(g,sizes))
	return {}
