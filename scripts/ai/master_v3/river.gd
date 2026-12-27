extends "res://scripts/ai/master_v3/search.gd"
## Integrate the first river reply conditional on the sampled holding.
## Later re-raises still use a common continuation draw in each world.
func batch(g: PokerRound, moves: Array, count: int, rng: RandomNumberGenerator,
		budget: AiStrategyBudget, bias := 0.0) -> Array:
	if g.stage != "river":
		return super.batch(g,moves,count,rng,budget,bias)
	var rows := []
	for a in moves:
		rows.append({"move":a,"net":[],"sum":0.0,"risk":float(cost(g,a))/g.big_blind})
	for i in count:
		var w := World.sample(g,rng,ranges)
		for r in rows:
			if budget.should_stop():
				return []
			var v := integrate(g,w,r.move,budget)
			if not is_finite(v):
				if not budget.should_stop():
					push_error("Invalid river reply")
				return []
			r.net.append(v)
			r.sum += v
	worlds += count
	return rows

func integrate(g: PokerRound, w: Dictionary, move: Dictionary, budget: AiStrategyBudget) -> float:
	var after := World.new()
	after.load_world(g,w.seats,w)
	var hero := g.current_player_index
	if not after.apply_action(move.action_type,move.amount):
		return NAN
	if after.stage == "hand_over":
		return float(after.players[hero].stack-g.players[hero].stack)/g.big_blind
	var s := after.current_player_index
	var power := World.strength(after.players[s].hole_cards,after.community_cards)
	var p := World.probabilities(after,s,power,0.0,w.reads.get(s,{}))
	var call := after.get_to_call(s)
	var legal := after.get_legal_actions(s)
	var replies := [[p[0],"fold",0],[p[1],"call" if call else "check",0]]
	for mix in [[0.45,0.45],[0.55,0.95]]:
		var amount := maxi(legal.min_raise_to,after.current_bet+roundi(mix[1]*(after.total_pot()+call)))
		if amount>=legal.max_raise_to:
			replies.append([p[2]*mix[0],"all_in",0])
		else:
			replies.append([p[2]*mix[0],"raise",amount])
	var ev := 0.0
	for branch in replies:
		if branch[0]>0.0:
			ev += branch[0]*World.new().value(g,w,move,1,0.0,budget,[[s,branch[1],branch[2]]])
	return ev
