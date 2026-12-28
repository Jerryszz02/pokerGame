extends "res://scripts/ai/master_v3/search.gd"
## Optional table continuation for the original four-seat training domain.
const Blueprint := preload("res://scripts/ai/master_v3/blueprint.gd")
var table: Blueprint

class LearnedWorld extends World:
	var library: Blueprint

	func load_world(root: PokerRound, opponents: Array, w: Dictionary) -> void:
		super.load_world(root,opponents,w)
		record_public_history = true
		public_action_history = root.public_action_history.duplicate()

	func respond(w: Dictionary, bias: float, visits: Dictionary) -> bool:
		var s := current_player_index
		var view := AiTurnWorker.make_snapshot(self,s)
		var opts := Blueprint.State.options(view)
		var p := library.responses(view,s,opts)
		var key := community_cards.size()*10+s
		var turn := int(visits.get(key,0))
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(["table",w.seed,key,turn])
		var j := Blueprint.Policy.choose(p,rng.randf())
		if j == opts.actions.size():
			return super.respond(w,bias,visits)
		visits[key] = turn+1
		var move: Dictionary = opts.actions[j]
		return apply_action(move.action_type,move.amount)

func batch(g: PokerRound, moves: Array, count: int, rng: RandomNumberGenerator,
		budget: AiStrategyBudget, bias := 0.0) -> Array:
	var rows := []
	for a in moves:
		rows.append({"move":a,"net":[],"sum":0.0,"risk":float(cost(g,a))/g.big_blind})
	for i in count:
		if budget.should_stop():
			return []
		var w := World.sample(g,rng,ranges)
		for row in rows:
			var simulation := LearnedWorld.new()
			simulation.library = table
			var v := simulation.value(g,w,row.move,streets,bias,budget)
			if not is_finite(v):
				if not budget.should_stop():
					push_error("Invalid learned response")
				return []
			row.net.append(v)
			row.sum += v
	worlds += count
	return rows
