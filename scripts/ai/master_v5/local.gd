extends "res://scripts/ai/master_v5/search.gd"
## Experimental depth-limited subgame. Jointly sample every seat, with a
## corrected proposal for the particular root holding being queried.
var regrets := {}
var average := {}
var updating := -1
var horizon := 2
var chance := 1.0
var leaf_book
var random := RandomNumberGenerator.new()
var actual := ""
var focus := ""

static func local_key(h: PokerRound, moves: Array, cache: Dictionary) -> String:
	var pair := []
	for c in h.players[h.current_player_index].hole_cards:
		pair.append(CardUtil.card_key(c))
	pair.sort()
	return A.keys(h,moves,cache)[0]+"@"+"".join(pair)

func traverse(h, depth: int, own: float, others: float, proposal: float, tag: String) -> float:
	if expired():
		return NAN
	if h.stage=="hand_over":
		return float(h.players[updating].stack)/h.big_blind
	var moves := A.menu(h)
	var key := local_key(h,moves,h.texture_cache)
	var book = actor_book if depth<horizon else leaf_book
	var mix: Dictionary = Book.uniform(moves.size()) if book==null else book.lookup(h,moves,h.texture_cache)
	if mix.is_empty():
		error = book.error
		return NAN
	var p: PackedFloat64Array = mix.p
	if depth<horizon and regrets.has(key):
		var positive := false
		for x in regrets[key]:
			positive = positive or x>0
		if positive:
			p = P.match_regrets(regrets[key])
	var rng := stream(tag+"/"+str(depth)+"/"+str(h.current_player_index))
	if depth>=horizon or h.current_player_index!=updating:
		var q := P.explore(p) if depth<horizon else p
		var j := P.pick(q,rng)
		if not h.apply_action(moves[j][0],moves[j][1]):
			error = "bad local sampled move"
			return NAN
		return p[j]/q[j]*traverse(h,depth+1,own,others*p[j],proposal*q[j],tag)
	var values := PackedFloat64Array()
	var ev := 0.0
	for i in p.size():
		var child = h.fork()
		if not child.apply_action(moves[i][0],moves[i][1]):
			error = "bad local child"
			return NAN
		var v := traverse(child,depth+1,own*p[i],others,proposal,tag)
		if not is_finite(v):
			return NAN
		ev += p[i]*v
		values.append(v)
	if not regrets.has(key):
		var empty := PackedFloat64Array()
		empty.resize(p.size())
		regrets[key] = empty
		average[key] = empty.duplicate()
	for i in p.size():
		regrets[key][i] += chance*others*(values[i]-ev)/proposal
		average[key][i] += chance*own*p[i]/proposal
	return ev

func solve(g: PokerRound, moves: Array, p, cap: int, on_batch: Callable) -> void:
	hero = g.current_player_index
	focus = local_key(g,moves,{})
	var seats := [hero]
	for seat in g.players.size():
		if seat!=hero and g.players[seat].status=="active":
			seats.append(seat)
	var unknown := 52-g.community_cards.size()
	var combos := unknown*(unknown-1)/2.0
	var goal := 8
	var total := 0
	random = stream(seed_tag+"/local")
	while goal<=cap and not expired():
		while total<2*goal:
			updating = seats[total%seats.size()]
			var fixed := hero if random.randi_range(0,1)==0 else -1
			var candidate := posterior.draw(g,random,range_book,fixed)
			if candidate.is_empty():
				error = posterior.error
				return
			var h = candidate[0]
			h.memoize = true
			var hit := local_key(h,moves,h.texture_cache)==focus
			chance = candidate[1]/(0.5+0.5*combos*int(hit))
			# When fixed, World excludes the known seat's action likelihood.
			# Re-evaluate joint history so both routes use the same target.
			if fixed>=0 and range_book!=null and not g.public_action_history.is_empty():
				var hands := []
				for seat in h.players:
					hands.append(seat.hole_cards)
				var joint := posterior.history(g,hands,h.deck.cards,range_book,-1)
				if joint.is_empty():
					error = posterior.error
					return
				chance = joint[1]/(0.5+0.5*combos)
			var v := traverse(h,0,1,1,1,seed_tag+"/local/"+str(total))
			if not is_finite(v):
				return
			total += 1
		if average.has(focus) and not expired():
			var final := P.match_regrets(average[focus])
			if not on_batch.call(final,{"worlds":total,"local_sets":regrets.size(),"initial":Array(p)}):
				return
		goal *= 2
