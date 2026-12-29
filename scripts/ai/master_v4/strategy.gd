extends RefCounted
## Offline workers configure one request at a time. No opponent identities,
## labels, split or counters from other seats are available to the strategy.
const Map := preload("res://scripts/ai/master_v4/blueprint.gd")
const Search := preload("res://scripts/ai/master_v4/search.gd")
const Prior := preload("res://scripts/ai/master_v3/prior.gd")
static var library: Map
static var root_enabled := false
static var follow_enabled := false
static var search_enabled := false

static func install(table: Map, root: bool, follow: bool, search: bool) -> void:
	library = table
	root_enabled = root
	follow_enabled = follow
	search_enabled = search

func decide(g: PokerRound, s: int, budget: AiStrategyBudget) -> Dictionary:
	if library==null:
		return {}
	var opts := Map.options(g)
	var mix := library.distribution(g,opts,root_enabled)
	var i := Map.Policy.choose(mix.p,budget.action_rng.randf())
	var choice: Dictionary = opts.actions[i].duplicate()
	mix.final = mix.p
	mix.slots = opts.slots
	mix.menu = opts.actions.map(func(a):return [a.action_type,a.amount])
	choice.analysis = mix
	choice.decision_label = "M4 average"
	var cheap := g.stage=="preflop" and g.get_to_call(s)<mini(g.players[s].stack,6*g.big_blind)
	if cheap or not search_enabled or budget.max_depth==0:
		return choice
	if not budget.checkpoint(choice,1,0):
		return {}
	var solver := Search.new()
	solver.library = library
	solver.follow = follow_enabled
	solver.root = mix
	solver.menu = opts.actions
	solver.ranges = Prior.new(g,{})
	solver.solve(g,budget,opts.actions)
	return {}
