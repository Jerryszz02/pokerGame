extends "res://scripts/ai/master_v3/search.gd"
## A pilot screens the complete grid. Independent verification must also
## support large commitments. Keep the pilot as a second estimate so a
## small check batch cannot erase all information about the alternatives.

func ranking(rows: Array) -> Array:
	rank_rows(rows)
	for r in rows:
		if r.move.action_type == "call":
			var ss := 0.0
			for value in r.net:
				ss += (value-r.ev)*(value-r.ev)
			var n: int = r.net.size()
			r.se = sqrt(ss/(n*maxi(n-1,1)))
			# Calling cannot recover chips after a fold. Demand a small
			# uncertainty reserve when the price dominates the decision.
			r.score -= 0.32 * minf(1.0,r.risk/10.0) * r.se
	rows.sort_custom(func(a,b): return a.score > b.score)
	return rows

func combine(first: Array, review: Array) -> Array:
	var combined := []
	for row in review:
		for pilot in first:
			if row.move != pilot.move:
				continue
			var copy: Dictionary = row.duplicate(true)
			copy.net.append_array(pilot.net)
			copy.sum += pilot.sum
			combined.append(copy)
	ranking(combined)
	for r in combined:
		if r.move.action_type in ["raise","all_in","call"]:
			for check in review:
				if r.move==check.move:
					r.score = minf(r.score,check.score+0.35*check.se)
	combined.sort_custom(func(a,b): return a.score>b.score)
	return combined

func solve(g: PokerRound, budget: AiStrategyBudget, moves: Array) -> void:
	if budget.max_samples < 19 or not verify:
		super.solve(g,budget,moves)
		return
	var limit := (mini(work_limit,budget.max_samples) if work_limit>0 else budget.max_samples)-1
	var pilot := limit/3
	var first := batch(g,moves,pilot,budget.sample_rng,budget)
	if first.is_empty() or not publish(ranking(first),budget,false):
		return
	var shortlist := []
	for r in first:
		if shortlist.size()<2 or r.move.action_type in ["fold","check","call"]:
			shortlist.append(r.move)
	var rng := RandomNumberGenerator.new()
	rng.seed = ("independent/"+str(budget.sample_rng.seed)).sha256_text().left(15).hex_to_int()
	var second := batch(g,shortlist,pilot,rng,budget)
	if second.is_empty():
		return
	ranking(second)
	var pooled := combine(first,second)
	if not publish(pooled,budget,true):
		return
	var gap: float = pooled[0].score-pooled[1].score
	var hard: bool = first[0].move != second[0].move or gap<maxf(0.5,pooled[0].se+pooled[1].se)
	for r in pooled:
		hard = hard or r.risk>=20 or r.risk*g.big_blind>=1.5*g.total_pot()
	if not hard:
		return
	var extra := batch(g,shortlist,limit-worlds,rng,budget)
	if extra.is_empty():
		return
	for r in second:
		for added in extra:
			if added.move == r.move:
				r.net.append_array(added.net)
				r.sum += added.sum
	publish(combine(first,ranking(second)),budget,true)
