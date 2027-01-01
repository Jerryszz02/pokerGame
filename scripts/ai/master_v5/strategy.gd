extends RefCounted
## A worker installs an immutable experiment immediately before each request.
## No shared hand state, identity, scores or ranges persist across requests.
const Search := preload("res://scripts/ai/master_v5/search.gd")
const Local := preload("res://scripts/ai/master_v5/local.gd")
const Book := Search.Book
const A := Book.A
const P := Book.P
const MODES := ["U","T","S","F","early","no_root","no_follow","no_range","swap_reply","local","local_alt"]
static var work_limit := 8
static var active
static var alternate
static var mode := ""
static var error := ""

static func configure(variant: String, book = null, other = null, samples := 8) -> bool:
	work_limit = samples
	active = null
	alternate = null
	mode = ""
	error = "invalid variant or tables"
	if variant not in MODES:
		return false
	if variant not in ["U","S"]:
		if not book or book.error!="" or book.tables.size()!=10:
			return false
		active = book
	if variant in ["swap_reply","local_alt"]:
		if not other or other.error!="" or other.tables.size()!=10:
			return false
		alternate = other
	mode = variant
	error = ""
	return true

static func choice(moves: Array, p, source: String, stats: Dictionary, state: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.state = state
	var move: Array = moves[P.pick(p,rng)]
	var analysis := {"source":source,"mode":mode,"final":Array(p),"worlds":0}
	analysis.merge(stats,true)
	return {"action_type":move[0],"amount":move[1],"decision_label":"M5 "+source,"analysis":analysis}

func decide(g: PokerRound, seat: int, budget) -> Dictionary:
	if seat!=g.current_player_index or mode=="" or error!="":
		return {}
	var started := Time.get_ticks_usec()
	var moves := A.menu(g)
	var root := Book.uniform(moves.size())
	if active!=null and mode!="no_root":
		root = active.lookup(g,moves,{})
		if root.is_empty():
			error = active.error
			return {}
	var state: int = budget.action_rng.state
	budget.action_rng.randi()
	var first := choice(moves,root.p,root.source,{"status":"omitted" if mode in ["U","T"] else "pending"},state)
	if mode in ["U","T"]:
		return first
	if not budget.checkpoint(first,1,0):
		return {}
	var solver = Local.new() if mode in ["local","local_alt"] else Search.new()
	if solver is Local:
		solver.leaf_book = alternate if mode=="local_alt" else active
	solver.seed_tag = str(budget.sample_rng.randi())+"/"+str(budget.sample_rng.randi())
	solver.allow_exact = budget.max_samples>=991
	solver.range_book = null if mode=="no_range" else active
	solver.actor_book = null if mode=="no_follow" else active
	solver.reply_book = alternate if mode=="swap_reply" else active
	if budget._time_ms>=0:
		solver.deadline = started+maxi(0,budget._time_ms-5)*1000
	var callback := func(p,stats):
		stats.status = "searched"
		stats.root = Array(root.p)
		return budget.checkpoint(choice(moves,p,root.source,stats,state),1+stats.worlds,1)
	solver.solve(g,moves,root.p,mini(work_limit,int((budget.max_samples-1)/2)),callback)
	if solver.error!="":
		error = solver.error
	return {}
