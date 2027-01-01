extends RefCounted
## Public-history Monte Carlo search. Selection and verification use
## independent worlds, shared by every legal root action in each half.
const World := preload("res://scripts/ai/master_v5/world.gd")
const Book := World.Book
const A := Book.A
const P := Book.P
var posterior := World.new()
var range_book
var actor_book
var reply_book
var error := ""
var weighted := 0.0
var squares := 0.0
var deadline := -1
var allow_exact := false
var seed_tag := ""
var hero := -1
var replies := 0

func expired() -> bool:
	return deadline>=0 and Time.get_ticks_usec()>=deadline

static func stream(tag: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = tag.sha256_text().left(15).hex_to_int()
	return rng

func payoff(g, move: Array, tag: String) -> float:
	var h = g.fork()
	var stack: int = h.players[hero].stack
	var counts := {}
	if not h.apply_action(move[0],move[1]):
		error = "invalid root"
		return NAN
	while h.stage!="hand_over":
		if expired():
			return NAN
		var seat: int = h.current_player_index
		var moves := A.menu(h)
		var book = actor_book if seat == hero else reply_book
		var mix: Dictionary = Book.uniform(moves.size()) if book==null else book.lookup(h,moves,h.texture_cache)
		if mix.is_empty():
			error = book.error
			return NAN
		var k: String = str(seat)+"/"+h.stage
		var count: int = counts.get(k,0)
		counts[k] = count+1
		var rng := stream(tag+"/"+k+"/"+str(count))
		var next: Array = moves[P.pick(mix.p,rng)]
		if not h.apply_action(next[0],next[1]):
			error = "invalid continuation"
			return NAN
		replies += 1
	return float(h.players[hero].stack-stack)/h.big_blind

func worlds(g: PokerRound, count: int, tag: String) -> Array:
	var candidates := []
	var cumulative := PackedFloat64Array()
	var sum := 0.0
	var rng := stream("worlds/"+tag)
	for i in count:
		if expired():
			return []
		var item := posterior.draw(g,rng,range_book,hero)
		if item.is_empty():
			error = posterior.error
			return []
		var w: float = item[1]
		if w<=0 or not is_finite(w):
			error = "bad history mass"
			return []
		candidates.append(item[0])
		sum += w
		weighted += w
		squares += w*w
		cumulative.append(sum)
	# Stratified inverse CDF. When the posterior is uniform every sampled
	# world is used exactly once. Never optimize inside a hidden world.
	var out := []
	var select := stream("resample/"+tag)
	for i in count:
		var u := (i+select.randi()/4294967296.0)*sum/count
		var idx := mini(cumulative.bsearch(u,false),count-1)
		out.append(candidates[idx])
	return out

func estimate(g: PokerRound, moves: Array, count: int, tag: String) -> PackedFloat64Array:
	var values := PackedFloat64Array()
	values.resize(moves.size())
	var sims := worlds(g,count,tag)
	if sims.is_empty():
		return PackedFloat64Array()
	for i in count:
		var h = sims[i]
		h.memoize = true
		for j in moves.size():
			if expired():
				return PackedFloat64Array()
			var value := payoff(h,moves[j],tag+"/"+str(i))
			if not is_finite(value):
				return PackedFloat64Array()
			values[j] += value/count
	return values

static func integrate(p, values) -> float:
	var v := 0.0
	for j in p.size():
		v += p[j]*values[j]
	return v

# Heads-up river calls with no live raise. Every compatible opponent
# holding can be priced exactly. Commit only after the last pair.
func exact_call(g: PokerRound, moves: Array, on_batch: Callable) -> bool:
	if g.stage!="river" or g.players.size()!=2 or moves.size()!=2 or moves[1][0]!="call":
		return false
	var cards := CardUtil.without_known(CardUtil.full_deck(),g.community_cards+g.players[hero].hole_cards)
	var sums := [0.0,0.0]
	var mass := 0.0
	var sq := 0.0
	var count := 0
	for i in cards.size():
		for j in i:
			if expired():
				return true
			var hands := [[],[]]
			hands[hero] = g.players[hero].hole_cards
			hands[1-hero] = [cards[i],cards[j]]
			var result := [World.copy_public(g,hands,[]),1.0]
			if range_book!=null and not g.public_action_history.is_empty():
				result = posterior.history(g,hands,[],range_book,hero)
				if result.is_empty():
					error = posterior.error
					return true
			var w: float = result[1]
			mass += w
			sq += w*w
			count += 1
			for k in 2:
				var value := payoff(result[0],moves[k],"exact")
				if not is_finite(value):
					return true
				sums[k] += w*value
	if count!=990 or mass<=0:
		error = "incomplete river enumeration"
		return true
	var mix := P.uniform(2)
	if sums[0]!=sums[1]:
		mix[0] = float(sums[0]>sums[1])
		mix[1] = 1.0-mix[0]
	if not expired():
		on_batch.call(mix,{"worlds":count,"exact":true,"ess":mass*mass/sq,
			"values":[sums[0]/mass,sums[1]/mass]})
	return true

func solve(g: PokerRound, moves: Array, p, cap: int, on_batch: Callable) -> void:
	hero = g.current_player_index
	if allow_exact and exact_call(g,moves,on_batch):
		return
	var total := 0
	var goal := 8
	var choose := PackedFloat64Array()
	var check := PackedFloat64Array()
	choose.resize(moves.size())
	check.resize(moves.size())
	while goal<=cap and not expired():
		var n := goal-total
		var prefix := seed_tag+"/"+str(goal)
		var a := estimate(g,moves,n,prefix+"/choose")
		if a.is_empty() or expired():
			return
		var b := estimate(g,moves,n,prefix+"/check")
		if b.is_empty() or expired():
			return
		for j in moves.size():
			choose[j] = (choose[j]*total+a[j]*n)/goal
			check[j] = (check[j]*total+b[j]*n)/goal
		var pick := 0
		for j in range(1,moves.size()):
			if choose[j]>choose[pick]:
				pick = j
		var gain := check[pick]-integrate(p,check)
		var result := PackedFloat64Array(p)
		if gain>0:
			result.fill(0.0)
			result[pick] = 1.0
		var stats := {"worlds":goal*2,"select":Array(choose),"check":Array(check),
			"gain":gain,"ess":weighted*weighted/squares,"responses":replies,
			"parent":posterior.parent,"fallback":posterior.fallback,
			"interpolated":posterior.interpolated,"extrapolated":posterior.extrapolated,
			"unsupported":posterior.unsupported}
		if not on_batch.call(result,stats):
			return
		total = goal
		goal *= 2
