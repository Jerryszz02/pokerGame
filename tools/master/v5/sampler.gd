extends RefCounted
const Round := preload("res://scripts/ai/master_v5/round.gd")
const A := preload("res://scripts/ai/master_v5/abstraction.gd")
const P := preload("res://scripts/ai/master_v5/probability.gd")
const Cards := A.Cards
var pairs := Cards.holdings()
var routes := {}
var cdf := PackedFloat64Array()
var names := []
var bias := false
var posterior := {}
var chance_weight := 1.0
var hero := -1
var deal_key := ""
var action_rng := RandomNumberGenerator.new()

# Routes within a holding/position stratum name the sole min-raiser by
# preflop action index, -1 for folds, -2 for unrestricted play.
func freeze(distribution: Dictionary, prefix: bool) -> void:
	routes = distribution
	bias = prefix
	names.clear()
	cdf.clear()
	var total := 0.0
	for name in routes:
		for route in routes[name]:
			total += routes[name][route]
		names.append(name)
		cdf.append(total)

static func stream(tag: String) -> int:
	return tag.sha256_text().left(15).hex_to_int()

func deal(n: int, bb: int, tag: String, index: int, stratum := "") -> PokerRound:
	var rng := RandomNumberGenerator.new()
	rng.seed = stream("cards/"+tag)
	action_rng.seed = stream("actions/"+tag)
	var button := int(index/n) % n
	var pos := index % n
	posterior = {}
	chance_weight = 1.0
	var forced := stratum
	if not names.is_empty():
		pos = rng.randi_range(0,n-1)
	if forced == "" and not names.is_empty() and rng.randi_range(0,3) != 0:
		var u := (rng.randi()+0.5)/4294967296.0
		var idx := cdf.bsearch(u)
		if idx < names.size():
			forced = names[idx]
	var cards := CardUtil.full_deck()
	var special := []
	if forced != "":
		pos = int(forced.get_slice(":",0))
		var combos: Array = pairs[forced.get_slice(":",1)]
		special = combos[rng.randi_range(0,combos.size()-1)]
		cards = CardUtil.without_known(cards,special)
	var g := Round.new()
	g.memoize = true
	g.deck.cards = cards
	g.deck.rng.seed = stream("deck/"+tag)
	g.deck.shuffle()
	hero = (pos+button)%n
	var hands := []
	var stacks := []
	for i in n:
		hands.append(special if i == hero and forced != "" else g.deck.draw(2))
		stacks.append(20*bb)
	g.begin(stacks,button,hands,cards)
	var hand := Cards.category(hands[hero])
	deal_key = str(pos)+":"+hand
	var natural := float(pairs[hand].size())/(n*1326)
	if stratum != "":
		# Caller supplies the frozen block allocation fraction separately.
		chance_weight = natural
	elif not names.is_empty():
		posterior[-2] = natural*(1.0-0.75*cdf[-1])
		var targets: Dictionary = routes.get(deal_key,{})
		for route in targets:
			posterior[int(route)] = posterior.get(int(route),0.0)+0.75*targets[route]
		condition(natural)
		if not bias:
			posterior.clear()
	return g

func condition(natural: float) -> void:
	var total := 0.0
	for x in posterior.values():
		total += x
	chance_weight = natural/total
	for key in posterior:
		posterior[key] /= total

func opponent(p, moves: Array, index: int) -> Array:
	var base := P.explore(p)
	if posterior.is_empty():
		var draw := P.pick(base,action_rng)
		return [draw,base[draw]]
	var q := PackedFloat64Array()
	q.resize(p.size())
	var targets := {}
	for route in posterior:
		var preferred := -1
		if route != -2:
			for j in moves.size():
				if moves[j][2] == ("m" if route == index else "f"):
					preferred = j
		targets[route] = preferred
		for j in p.size():
			q[j] += posterior[route]*component(base[j],preferred,j)
	var choice := P.pick(q,action_rng)
	var next := {}
	for route in posterior:
		var preferred: int = targets[route]
		var dest: int = route if preferred == choice else -2
		next[dest] = next.get(dest,0.0)+posterior[route]*component(base[choice],preferred,choice)/q[choice]
	posterior = next
	return [choice,q[choice]]

static func component(q: float, preferred: int, j: int) -> float:
	return q if preferred < 0 else 0.5*(q+float(preferred == j))
