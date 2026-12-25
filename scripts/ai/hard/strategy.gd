extends RefCounted
## Offline candidate. A fresh instance and fresh model are used per decision.

const VERSION := "c4"
const Model := preload("res://scripts/ai/hard/table_model.gd")
const Preflop := preload("res://scripts/ai/hard/preflop.gd")
const Rollout := preload("res://scripts/ai/hard/rollout.gd")

# The comparison probes override one flag at a time in a local subclass.
var dynamic_sizes := true
var multistep := true
var enumerate_river := true
var adapt := true
var discount_risk := true
var passive_lines := true

var _moves := []
var _worlds := []
var _reads := {}
var _opponents := []
var _depth := 0
var _roll := 0.0
var _refined := false
var _exact := false

func decide(game: PokerRound, seat: int, budget: AiStrategyBudget) -> Dictionary:
	var style := PersonalityProfiles.normalize_profile(game.players[seat].personality)
	for i in game.players.size():
		if i == seat or game.players[i].status not in ["active", "all_in"]:
			continue
		_opponents.append(i)
		_reads[i] = Model.tendencies(budget.stats_by_seat.get(i, {}) if adapt else {})
	_roll = budget.action_rng.randf()
	if game.stage == "preflop":
		return Preflop.decide(game, seat, style, _reads, _roll)
	if passive_lines:
		for i in _opponents:
			_reads[i].passive = Model.passive_probability(game, i, _reads[i])
	var ranges := Model.build_ranges(game, seat, _opponents, _reads, budget)
	if ranges.is_empty():
		return {}
	_root_moves(game, seat)
	var limit := mini(budget.max_samples, MonteCarlo.MAX_ITERATIONS)
	var order := []
	if enumerate_river and game.stage == "river" and ranges.size() == 1 \
			and game.players[_opponents[0]].status == "all_in" and limit >= ranges[0].combos.size():
		# A random permutation avoids suit/order bias in an interrupted prefix.
		limit = ranges[0].combos.size()
		order = range(limit)
		for i in range(limit - 1, 0, -1):
			var j := budget.sample_rng.randi_range(0, i)
			var tmp: int = order[i]
			order[i] = order[j]
			order[j] = tmp
	var next := mini(limit, 4)
	while not budget.should_stop() and _worlds.size() < limit:
		while _worlds.size() < next:
			if budget.should_stop():
				return {}
			var world: Dictionary
			if order.is_empty():
				var sampled := MonteCarlo.sample_worlds(game.players[seat].hole_cards, game.community_cards,
					ranges, 1, budget.sample_rng)
				if sampled.is_empty():
					return {}
				world = sampled[0]
				world.weight = 1.0
			else:
				var index: int = order[_worlds.size()]
				world = {"board": game.community_cards, "opponents": [ranges[0].combos[index]],
					"weight": ranges[0].weights[index]}
			world.ranks = {}
			world.features = {}
			world.draws = PackedFloat64Array()
			for i in mini(budget.max_depth, Rollout.REPLY_LIMIT) * game.players.size():
				world.draws.append(budget.sample_rng.randf())
			_worlds.append(world)
			for move in _moves:
				if not _score(game, world, move, budget):
					return {}
		_exact = not order.is_empty() and next == limit
		var result := _choose(game, seat, style)
		if not budget.checkpoint(result, next, _depth) or next == limit:
			break
		if dynamic_sizes and not _refined and next >= mini(8, maxi(4, limit / 3)):
			if not _refine(game, seat, budget):
				return {}
		next = mini(limit, next * 2)
	return {}

func _score(game: PokerRound, world: Dictionary, move: Dictionary, budget: AiStrategyBudget) -> bool:
	if budget.should_stop():
		return false
	var value := Rollout.new().score(game, _opponents, world, move, _reads, budget, multistep)
	if value.is_empty():
		return false
	_depth = maxi(_depth, value.depth)
	move.net.append(value.net)
	move.reraised += int(value.reraised)
	move.answered += int(value.answered)
	return true

func _add(action: String, amount: int, risk: int) -> void:
	for move in _moves:
		if move.action_type == action and move.amount == amount:
			return
	_moves.append({"action_type": action, "amount": amount, "risk": risk, "net": PackedFloat64Array(),
		"reraised": 0, "answered": 0, "refined": _refined})

func _root_moves(game: PokerRound, seat: int) -> void:
	var risk := Model.contestable(game, seat)
	var legal := game.get_legal_actions(seat)
	if risk.cost > 0:
		_add("fold", 0, 0)
		_add("call", 0, risk.cost)
	else:
		_add("check", 0, 0)
	if not legal.actions.has("all_in") or game.players[seat].stack <= risk.cost:
		return
	if legal.actions.has("raise"):
		for fraction in [0.30, 0.65, 1.0, 1.5]:
			var target := maxi(legal.min_raise_to, game.current_bet + roundi(fraction * (risk.pot + risk.cost)))
			if target < mini(risk.cap, legal.max_raise_to):
				_add("raise", target, target - game.players[seat].current_bet)
	_add("all_in", 0, risk.cap - game.players[seat].current_bet)

func _refine(game: PokerRound, seat: int, budget: AiStrategyBudget) -> bool:
	_refined = true
	var best := -1
	var old_size := _moves.size()
	for i in old_size:
		if _moves[i].action_type in ["raise", "all_in"] and (best < 0 or _moves[i].score > _moves[best].score):
			best = i
	if best < 0:
		return true
	var lower: int = game.get_legal_actions(seat).min_raise_to
	var paid: int = game.players[seat].current_bet
	for neighbor in [best - 1, best + 1]:
		if neighbor >= old_size:
			continue
		var target := maxi(lower, paid + roundi(0.5 * (_moves[neighbor].risk + _moves[best].risk)))
		if target < Model.contestable(game, seat).cap:
			_add("raise", target, target - paid)
	# Every added size also needs the coarse batch, including its response draws.
	for i in range(old_size, _moves.size()):
		for world in _worlds:
			if not _score(game, world, _moves[i], budget):
				return false
	return true

## Paired differences cancel shared runout variance. Weighted prefixes use
## a ratio-estimator standard error. A completed enumeration has no sampling error.
func _estimate(move: Dictionary, reference: Dictionary) -> Dictionary:
	var mass := 0.0
	var total := 0.0
	var net: PackedFloat64Array = move.net
	for i in _worlds.size():
		var w: float = _worlds[i].weight
		mass += w
		total += w * (net[i] - (0.0 if reference.is_empty() else reference.net[i]))
	var mean := total / mass
	var variance := 0.0
	if not _exact:
		for i in _worlds.size():
			var sample: float = net[i] - (0.0 if reference.is_empty() else reference.net[i])
			var residual: float = _worlds[i].weight * (sample - mean)
			variance += residual * residual
	var n := _worlds.size()
	return {"mean": mean, "se": sqrt(variance * n / maxi(1, n - 1)) / mass}

func _choose(game: PokerRound, seat: int, style: Dictionary) -> Dictionary:
	var passive: Dictionary = _moves[0]
	for move in _moves:
		var estimate := _estimate(move, {})
		move.ev = estimate.mean
		move.se = estimate.se
		move.score = move.ev
		if move.action_type == "call" and move.ev > passive.ev:
			passive = move
	var best := {}
	var rows := []
	var n := _worlds.size()
	for move in _moves:
		var pair := _estimate(move, passive)
		if move.action_type in ["raise", "all_in"]:
			# Guard against both high-variance wins and no calls at all in a tiny batch.
			var exposure := maxi(0, move.risk - passive.risk)
			if discount_risk:
				move.score -= (1.12 - 0.52 * style.aggression) * pair.se + 0.65 * exposure / n
			if best.is_empty() or move.score > best.score:
				best = move
		rows.append({"action": move.action_type, "amount": move.amount, "risk": move.risk,
			"ev": move.ev, "se": move.se, "delta": pair.mean, "paired_se": pair.se, "score": move.score,
			"refined": move.refined, "reraises_faced": move.reraised, "answered": move.answered})
	# Only one aggressive representative participates, regardless of grid density.
	var selected := passive
	var chance := 0.0
	if not best.is_empty():
		var band := maxf(1.0, 0.05 * game.total_pot())
		var edge: float = best.score - passive.ev
		chance = clampf(0.32 * style.aggression + style.bluff_rate + 0.6 * edge / band, 0, 1)
		if _roll < chance:
			selected = best
	return {"action_type": selected.action_type, "amount": selected.amount, "decision_label": "同牌收益",
		"analysis": {"candidates": rows, "reference": passive.action_type, "roll": _roll,
			"aggressive_probability": chance, "enumerated": _exact, "reads": _reads,
			"all_in_call": selected.action_type == "call" and selected.risk == game.players[seat].stack,
			"shove": selected.action_type == "all_in"}}
