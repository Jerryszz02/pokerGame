extends "res://scripts/ai/master_v3/paired.gd"
## Penalize fragile re-raises. The opening strategy supplies a prior only
## for unseen outcomes, never another seat's private information.
var continue_prior := 1.0
var attack_prior := 1.0
var cap_bb := 1.0
var reserve := true

func initialize(g: PokerRound, opening: Dictionary, guarded: bool) -> void:
	continue_prior = opening.play
	attack_prior = opening.raise_chance
	cap_bb = maxf(1.0, float(g.players[g.current_player_index].stack)/g.big_blind)
	reserve = guarded

func ranking(rows: Array) -> Array:
	super.ranking(rows)
	if not reserve:
		return rows
	var call_cost := 0.0
	for r in rows:
		if r.move.action_type=="call":
			call_cost = r.risk
	for r in rows:
		if r.move.action_type not in ["raise","all_in"]:
			continue
		var extra := maxf(0.0,r.risk-call_cost)
		# Treat the effective sample size as bounded when there is model
		# uncertainty. More worlds cannot eliminate a biased response model.
		var risk_fraction := minf(1.0,extra/cap_bb)
		var doubt := 1.0 - sqrt(continue_prior*attack_prior)
		var reserve_bb := extra*doubt*(0.035+0.115*risk_fraction)
		r.score -= reserve_bb
	rows.sort_custom(func(a,b): return a.score>b.score)
	return rows
