extends RefCounted
## Uniform disjoint joint proposals, weighted once per public observation.
const ActionTree := preload("res://scripts/ai/solver/action_tree.gd")
const Model := preload("res://scripts/ai/hard/table_model.gd")
const Draw := preload("res://scripts/ai/hell/rollout.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
var game: PokerRound
var seat: int
var live := []
var trends := {}
var evidence := {}
var deck: Array
var public_deck: Array

func _init(snapshot: PokerRound, actor: int, counts: Dictionary) -> void:
	game = snapshot
	seat = actor
	public_deck = CardUtil.without_known(CardUtil.full_deck(), game.community_cards)
	deck = CardUtil.without_known(public_deck, game.players[seat].hole_cards)
	for i in game.players.size():
		if game.players[i].status in ["active", "all_in"]:
			live.append(i)
			evidence[i] = []
			trends[i] = Model.tendencies(counts.get(i, {}))
	var raises := 0
	var street := ""
	for obs in game.public_action_history:
		if street != obs.street:
			street = obs.street
			raises = 0
		if evidence.has(obs.actor):
			evidence[obs.actor].append([obs, raises])
		raises += int(obs.increased_current_bet)

func likelihood(actor: int, pair: Array) -> float:
	var prior := StartingHandTable.class_strength(StartingHandTable.class_key(pair))
	var value := 1.0
	for item in evidence[actor]:
		var obs: Dictionary = item[0]
		var strength := Model.texture(pair, obs.board_before, prior)
		# Earlier position and aggression behind another raise tighten the range.
		var position := (actor - game.button_index + game.players.size()) % game.players.size()
		var late := position == 0 or position == game.players.size() - 1
		var price := float(obs.paid) / maxi(1, obs.pot_before)
		var factor := Model.likelihood(obs, strength + (0.035 if late else -0.025), trends[actor])
		if obs.increased_current_bet:
			factor = pow(factor, 1.0 + 0.30 * mini(item[1], 3) + 0.45 * minf(price, 3.0))
		value *= factor
	return maxf(value, 1e-15)

func propose(rng: RandomNumberGenerator, public_only: bool) -> Dictionary:
	var rest := public_deck.duplicate() if public_only else deck.duplicate()
	var holes := {}
	var weight := 1.0
	for i in live:
		if i == seat and not public_only:
			holes[i] = game.players[i].hole_cards
		else:
			holes[i] = [Draw.draw(rest, rng), Draw.draw(rest, rng)]
			weight *= likelihood(i, holes[i])
	var runout := []
	for i in 5 - game.community_cards.size():
		runout.append(Draw.draw(rest, rng))
	return {"holes": holes, "runout": runout, "weight": weight}

# Finite-importance resampling for open play. No likelihood is applied twice.
func sample(budget: AiStrategyBudget, public_only: bool) -> PokerRound:
	var proposals := []
	var weights := []
	for i in 6:
		if budget.should_stop():
			return null
		var p := propose(budget.sample_rng, public_only)
		proposals.append(p)
		weights.append(p.weight)
	var pick: Dictionary = proposals[Policy.choose(Policy.normalize(weights), budget.sample_rng.randf())]
	return ActionTree.world(game, pick.holes, pick.runout)
