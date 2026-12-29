extends "res://scripts/ai/master_v3/opposition.gd"
## The opponent model receives sampled private cards. Only the traverser's
## own replies use its policy. Counters live for one root search.
const Map := preload("res://scripts/ai/master_v4/blueprint.gd")
var library: Map
var follow := false
var root: Dictionary
var menu: Array
var calls := {"replies":0,"learned":0}

class Continuation extends World:
	var library: Map
	var use_table: bool
	var owner: int
	var counts: Dictionary

	func load_world(g: PokerRound, opponents: Array, w: Dictionary) -> void:
		super.load_world(g,opponents,w)
		owner = g.current_player_index
		record_public_history = true
		public_action_history = g.public_action_history.duplicate()

	func respond(w: Dictionary, bias: float, visits: Dictionary) -> bool:
		if current_player_index!=owner:
			return super.respond(w,bias,visits)
		var view := AiTurnWorker.make_snapshot(self,owner)
		var opts := Map.options(view)
		var dist := library.distribution(view,opts,use_table)
		counts.replies += 1
		counts.learned += int(dist.weight>0)
		var key := community_cards.size()*10+owner
		var turn := int(visits.get(key,0))
		visits[key] = turn+1
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(["owner",w.seed,key,turn])
		var move: Dictionary = opts.actions[Map.Policy.choose(dist.p,rng.randf())]
		return apply_action(move.action_type,move.amount)

func simulation() -> World:
	var w := Continuation.new()
	w.library = library
	w.use_table = follow
	w.counts = calls
	return w

func ranking(rows: Array) -> Array:
	super.ranking(rows)
	for row in rows:
		# A fixed, uncertainty-scaled preference for well-supported actions.
		# Same coefficient and same nonlearning prior in every ablation.
		var j := menu.find(row.move)
		row.score += 0.35*minf(2.0,row.se+0.25)*root.p[j]
	rows.sort_custom(func(a,b):return a.score>b.score)
	return rows

func publish(rows: Array, budget: AiStrategyBudget, checked: bool) -> bool:
	var pick: Dictionary = rows[0].move.duplicate()
	pick.decision_label = "M4 search"
	var dist := root.duplicate()
	dist.worlds = reported_worlds()
	dist.verified = checked
	dist.replies = calls.replies
	dist.learned = calls.learned
	dist.final = []
	for move in menu:
		dist.final.append(float(move==rows[0].move))
	pick.analysis = dist
	return budget.checkpoint(pick,reported_worlds()+1,streets)
