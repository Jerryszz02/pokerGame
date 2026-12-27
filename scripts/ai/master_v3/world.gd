extends "res://scripts/ai/hard/rollout.gd"
## The only path from a proposed action to its chip payoff. No street is
## truncated while a bet is open. Later streets check down at the horizon.
const ActionTree := preload("res://scripts/ai/solver/action_tree.gd")
const Draw := preload("res://scripts/ai/hell/rollout.gd")
var replies := 0
var reopened := 0

static func sample(g: PokerRound, rng: RandomNumberGenerator, ranges = null) -> Dictionary:
	var hero := g.current_player_index
	var deck := CardUtil.without_known(CardUtil.full_deck(), g.community_cards + g.players[hero].hole_cards)
	var w := {"opponents":[], "seats":[], "board":g.community_cards.duplicate(),
		"ranks":{}, "features":{}, "draws":{}, "seed":rng.randi(), "reads":{}}
	for s in g.players.size():
		if s != hero and g.players[s].status in ["active","all_in"]:
			w.seats.append(s)
			if ranges == null:
				w.opponents.append([Draw.draw(deck, rng), Draw.draw(deck, rng)])
			else:
				w.opponents.append(ranges.pair(s, deck, rng))
				w.reads[s] = ranges.reads[s]
	while w.board.size() < 5:
		w.board.append(Draw.draw(deck, rng))
	return w

static func strength(cards: Array, board: Array) -> float:
	var prior := StartingHandTable.class_strength(StartingHandTable.class_key(cards))
	if board.is_empty():
		return prior
	var made := HandEvaluator.evaluate(cards + board)
	var feature := Model.texture(cards, board, prior)
	if board.size() == 5 and HandEvaluator.compare_results(made, HandEvaluator.evaluate(board)) == 0:
		return 0.19
	var category: float = [0.12,0.34,0.56,0.76,0.85,0.91,0.97,0.99,1.0][made.rank_value]
	return 0.65 * feature + 0.35 * category

## [fold, passive, raise]. The response depends on this actor's hand only.
static func probabilities(g: PokerRound, s: int, power: float, bias: float, read: Dictionary) -> Array:
	var risk := Model.contestable(g,s)
	var pressure: float = read.get("pressure",0.0)
	var cutoff: float = 0.20 + risk.price * 0.92 + 0.035 * (g.active_player_count() - 2) + pressure
	if g.stage == "preflop":
		cutoff += 0.075 + minf(0.15, 0.04 * log(1.0 + float(risk.cost)/g.big_blind))
	var stay := 1.0 if risk.cost == 0 else 1.0 / (1.0 + exp(13.0 * (cutoff - power - bias)))
	var raise_rate := 0.0
	if g.players[s].stack > risk.cost and g.get_legal_actions(s).actions.has("all_in"):
		var intent := 0.035 + 0.66 * clampf(3.0 * (power - 0.60),0,1)
		intent += 0.14 if risk.cost == 0 else 0.0
		raise_rate = stay * clampf(intent + bias + float(read.get("aggression",0.0)),0.01,0.92)
	return [1.0-stay,stay-raise_rate,raise_rate]

func respond(w: Dictionary, bias: float, visits: Dictionary) -> bool:
	var s := current_player_index
	var key := community_cards.size() * 10 + s
	if not w.features.has(key):
		w.features[key] = strength(players[s].hole_cards,community_cards)
	var probs := probabilities(self,s,w.features[key],bias,w.reads.get(s,{}))
	# Align the same actor's kth response on the same street across roots.
	var turn := int(visits.get(key,0))
	visits[key] = turn + 1
	var index := key + 64 * turn
	if not w.draws.has(index):
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([w.seed,index])
		w.draws[index] = [rng.randf(),rng.randf()]
	var u: float = w.draws[index][0]
	if u < probs[0]:
		return apply_action("fold")
	if u >= probs[0] + probs[1]:
		var legal := get_legal_actions(s)
		var fraction := 0.45 if w.draws[index][1] < 0.45 else 0.95
		var target := maxi(legal.min_raise_to,current_bet + roundi(fraction*(total_pot()+get_to_call(s))))
		reopened += 1
		return apply_action("all_in") if target >= legal.max_raise_to else apply_action("raise",target)
	return apply_action("call" if get_to_call(s) else "check")

func value(g: PokerRound, w: Dictionary, move: Dictionary, streets: int, bias: float,
		budget: AiStrategyBudget = null, script: Array = []) -> float:
	load_world(g,w.seats,w)
	var hero := current_player_index
	var stack: int = players[hero].stack
	var street := stage
	var visits := {}
	if not apply_action(move.action_type,move.amount):
		return NAN
	while stage != "hand_over":
		if budget != null and budget.should_stop():
			return NAN
		if stage != street:
			streets -= 1
			street = stage
		var s := current_player_index
		if replies < script.size():
			var a: Array = script[replies]
			if a[0] != s or not apply_action(a[1],a[2]):
				return NAN
		elif streets > 0:
			if not respond(w,bias,visits):
				return NAN
		elif not apply_action("call" if get_to_call(s) else "check"):
			return NAN
		replies += 1
	return float(players[hero].stack - stack) / g.big_blind
