extends "res://scripts/ai/master_v3/opposition.gd"
## Re-evaluate the focal player's first response to a raise. An independent
## sample conditional on the visible line avoids a decision that can see
## which sampled opponent cards or runout led to this branch.
const Prior := preload("res://scripts/ai/master_v3/prior.gd")
const Local := preload("res://scripts/ai/master_v3/paired.gd")
const ROOT_LIMIT := 73
const PER_NODE := 18
const MAX_NODES := 4
const LIMIT := ROOT_LIMIT+2*MAX_NODES*PER_NODE
var closing_only := false
var pilot := {}
var review := {}
var context: Dictionary

class Continuation extends World:
	var actor := -1
	var answered := false
	var nodes: Dictionary

	func load_world(root: PokerRound, opponents: Array, w: Dictionary) -> void:
		super.load_world(root,opponents,w)
		actor = root.current_player_index
		hand_number = root.hand_number
		record_public_history = true
		public_action_history = root.public_action_history.duplicate()

	func respond(w: Dictionary, bias: float, visits: Dictionary) -> bool:
		if current_player_index!=actor or answered:
			return super.respond(w,bias,visits)
		answered = true
		var call := mini(get_to_call(actor),players[actor].stack)
		var closed: bool = call==players[actor].stack
		if not closed:
			closed = true
			for i in players.size():
				if i!=actor and players[i].status=="active":
					closed = false
					break
		if call<=0 or (not closed and (nodes.closing_only or (call<4*big_blind and 5*call<total_pot()+call))):
			return super.respond(w,bias,visits)
		var view := AiTurnWorker.make_snapshot(self,actor)
		var key := ActionTree.info_key(view,actor)
		if not nodes.moves.has(key):
			if nodes.moves.size()>=MAX_NODES:
				return super.respond(w,bias,visits)
			var local := Local.new()
			local.ranges = Prior.new(view,{})
			var rng := RandomNumberGenerator.new()
			rng.seed = ("reply/"+str(nodes.seed)+"/"+key).sha256_text().left(15).hex_to_int()
			var moves := ActionTree.actions(view,[0.0,0.55,1.0])
			var rows := local.batch(view,moves,PER_NODE,rng,nodes.budget)
			if rows.is_empty():
				return false
			nodes.moves[key] = local.ranking(rows)[0].move
		var move: Dictionary = nodes.moves[key]
		return apply_action(move.action_type,move.amount)

func simulation() -> World:
	var result := Continuation.new()
	result.nodes = context
	return result

func batch(g: PokerRound, moves: Array, count: int, rng: RandomNumberGenerator,
		budget: AiStrategyBudget, bias := 0.0) -> Array:
	context = pilot if rng==budget.sample_rng else review
	if context.is_empty():
		context.merge({"seed":rng.seed,"closing_only":closing_only,"budget":budget,"moves":{}})
	return super.batch(g,moves,count,rng,budget,bias)

func reported_worlds() -> int:
	return worlds+PER_NODE*(pilot.get("moves",{}).size()+review.get("moves",{}).size())

func solve(g: PokerRound, budget: AiStrategyBudget, moves: Array) -> void:
	if budget.max_samples<LIMIT:
		return
	work_limit = ROOT_LIMIT
	super.solve(g,budget,moves)
