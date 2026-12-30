extends RefCounted
const Sampler := preload("res://tools/master/v5/sampler.gd")
const Ledger := preload("res://tools/master/v5/ledger.gd")
const A := Sampler.A
const P := Sampler.P
var sampler := Sampler.new()
var strategy := {}
var store: RefCounted
var path := false
var failed := ""
var rows := {}
var terminals := 0
var nodes := 0
var root_key := ""
var hero := -1
var bb := 0
var audit := false
var examples := {}

func run(n: int, depth: int, model: String, index: int, stratum := "", fraction := 1.0) -> Dictionary:
	var tag := "%s/%s/%d/%d/%d" % [A.VERSION,model,n,depth,index]
	var g := sampler.deal(n,depth,tag,index,stratum)
	sampler.chance_weight /= fraction
	rows = {}
	examples = {}
	root_key = ""
	nodes = 0
	terminals = 0
	hero = sampler.hero
	bb = depth
	var ev := walk(g,1.0,1.0,1.0)
	return {"id":index,"deal":sampler.deal_key,"first":root_key,"rows":rows,"ev":ev*sampler.chance_weight,
		"nodes":nodes,"terminals":terminals,"audit":examples,"error":failed}

func advance(g: PokerRound, move: Array, own: float, others: float, q: float) -> float:
	if not g.apply_action(move[0],move[1]):
		failed = "illegal move"
		return 0
	return walk(g,own,others,q)

func walk(g, own: float, others: float, q: float) -> float:
	if g.stage == "hand_over":
		terminals += 1
		var total := 0
		for p in g.players:
			total += p.stack
		if total != bb*g.big_blind*g.players.size():
			failed = "chip conservation"
		return float(g.players[hero].stack)/g.big_blind-bb
	nodes += 1
	var moves := A.menu(g)
	var key: String = A.keys(g,moves,g.texture_cache)[0]
	var p: PackedFloat64Array
	if store:
		p = store.strategy(key,moves.size())
	else:
		p = strategy[key] if strategy.has(key) else P.uniform(moves.size())
	if p.size() != moves.size() or q <= 0:
		failed = "invalid menu or reach"
		return 0
	if g.current_player_index != hero:
		var draw := sampler.opponent(p,moves,g.public_action_history.size())
		var j: int = draw[0]
		return p[j]/draw[1]*advance(g,moves[j],own,others*p[j],q*draw[1])
	if root_key == "":
		root_key = key
		sampler.posterior.clear()
	if audit:
		examples[key] = [A.Cards.canonical(g.players[hero].hole_cards,g.community_cards),
			g.public_action_history.duplicate(),g.get_to_call(hero),g.total_pot(),g.players[hero].stack]
	var values := PackedFloat64Array()
	values.resize(p.size())
	var ev := 0.0
	if path:
		var proposal := P.explore(p)
		var j := P.pick(proposal,sampler.action_rng)
		values[j] = advance(g,moves[j],own*p[j],others,q*proposal[j])/proposal[j]
		ev = values[j]*p[j]
	else:
		for j in p.size():
			var child = g if j == p.size()-1 else g.fork()
			values[j] = advance(child,moves[j],own*p[j],others,q)
			ev += p[j]*values[j]
	var mass := Ledger.weights(sampler.chance_weight,own,others,q)
	Ledger.add_root(rows,key,Ledger.delta(p,values,mass))
	if not is_finite(ev):
		failed = "non-finite value"
	return ev
