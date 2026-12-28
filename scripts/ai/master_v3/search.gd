extends RefCounted
const World := preload("res://scripts/ai/master_v3/world.gd")
const ActionTree := preload("res://scripts/ai/solver/action_tree.gd")
var verify := true
var streets := 1
var ranges = null
var work_limit := 0
var worlds := 0

static func cost(g: PokerRound, a: Dictionary) -> int:
	var s := g.current_player_index
	var p: Dictionary = g.players[s]
	match a.action_type:
		"call": return mini(g.get_to_call(s),p.stack)
		"raise": return a.amount - p.current_bet
		"all_in": return p.stack
	return 0

func simulation() -> World:
	return World.new()

func reported_worlds() -> int:
	return worlds

func batch(g: PokerRound, moves: Array, count: int, rng: RandomNumberGenerator,
		budget: AiStrategyBudget, bias := 0.0) -> Array:
	var rows := []
	for a in moves:
		rows.append({"move":a,"net":[],"sum":0.0,"risk":float(cost(g,a))/g.big_blind})
	for i in count:
		if budget != null and budget.should_stop():
			return []
		var w := World.sample(g,rng,ranges)
		var style := bias
		if streets > 1 and budget != null:
			style += [-0.075,0.0,0.075][i%3]
		for row in rows:
			var v := simulation().value(g,w,row.move,streets,style,budget)
			if not is_finite(v):
				if budget == null or not budget.should_stop():
					push_error("Invalid response or root")
				return []
			row.sum += v
			row.net.append(v)
	worlds += count
	return rows

static func rank_rows(rows: Array) -> Array:
	var safe := {}
	for row in rows:
		row.ev = row.sum / row.net.size()
		if row.move.action_type in ["call","check","fold"] and (safe.is_empty() or row.ev > safe.ev):
			safe = row
	for row in rows:
		var ss := 0.0
		var n: int = row.net.size()
		for i in n:
			var d: float = row.net[i] - safe.net[i] - (row.ev - safe.ev)
			ss += d*d
		row.se = sqrt(ss / (n * maxi(n-1,1)))
		row.score = row.ev
		if row.move.action_type in ["raise","all_in"]:
			row.score -= 0.85 * row.se + maxf(0.0,row.risk-safe.risk) / n
	rows.sort_custom(func(a,b): return a.score > b.score)
	return rows

func publish(rows: Array, budget: AiStrategyBudget, checked: bool) -> bool:
	var pick: Dictionary = rows[0].move.duplicate()
	pick.decision_label = "M3"
	pick.analysis = {"worlds":reported_worlds(),"verified":checked,"values":[]}
	for r in rows:
		pick.analysis.values.append([r.move,r.ev,r.se,r.score])
	return budget.checkpoint(pick,reported_worlds()+1,streets)

func solve(g: PokerRound, budget: AiStrategyBudget, moves: Array) -> void:
	var limit := (mini(work_limit,budget.max_samples) if work_limit>0 else budget.max_samples) - 1
	if limit < 4:
		return
	var review := RandomNumberGenerator.new()
	review.seed = ("independent/" + str(budget.sample_rng.seed)).sha256_text().left(15).hex_to_int()
	var n := maxi(4,limit/3) if verify else limit
	var first := batch(g,moves,n,budget.sample_rng,budget)
	if first.is_empty():
		return
	rank_rows(first)
	if not publish(first,budget,false) or not verify or limit-n < 2:
		return
	var shortlist := []
	for r in first:
		if shortlist.size() < 2 or r.move.action_type in ["fold","call","check"]:
			shortlist.append(r.move)
	var close: bool = first[0].score - first[1].score < maxf(0.5,first[0].se+first[1].se)
	var m := limit - n if close else mini(limit-n,n)
	var second := batch(g,shortlist,m,review,budget)
	if second.is_empty():
		return
	rank_rows(second)
	if not publish(second,budget,true) or worlds >= limit or second[0].move == first[0].move:
		return
	var extra := batch(g,shortlist,limit-worlds,review,budget)
	if extra.is_empty():
		return
	for a in extra:
		for b in second:
			if b.move == a.move:
				b.net.append_array(a.net)
				b.sum += a.sum
	publish(rank_rows(second),budget,true)
