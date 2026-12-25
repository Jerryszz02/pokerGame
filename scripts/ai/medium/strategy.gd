extends RefCounted
## Offline medium candidate. The request owns both random streams and the work limit.
const VERSION := "b1"
const SAMPLES := 200
const BATCH := 20
const HISTORY := 10
const CLOSE_BB := 0.20

func decide(game: PokerRound, seat: int, budget: AiStrategyBudget) -> Dictionary:
	var style: Dictionary = game.players[seat].personality
	if style.is_empty():
		style = AiDecision.profile_for_difficulty("medium")
	else:
		style = PersonalityProfiles.apply_difficulty(style, "medium")
	if game.stage == TableState.STAGE_PREFLOP:
		return _preflop(game, seat, style, budget.action_rng)
	if budget.max_depth < 1:
		return _fallback(game, seat, "depth_budget")
	return _postflop(game, seat, style, budget, HISTORY)

func _preflop(game: PokerRound, seat: int, style: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var legal := game.get_legal_actions(seat)
	var context := StartingHandTable.context_from_game(game, seat, style)
	var freq := StartingHandTable.action_frequencies(game.players[seat].hole_cards, context)
	var raised: bool = context.raises_before > 0
	var premium: bool = freq["class"] in ["AA", "KK"]
	var enter: float
	var attack: float
	var target: int
	if raised:
		# Continue includes re-raises. A big commitment or repeated raises
		# reduce speculative calls even when the nominal price in BB is small.
		var risk := minf(1.0, float(context.facing_bb) / context.effective_stack_bb)
		var pressure := minf(0.45, 0.12 * (context.raises_before - 1) + 0.35 * risk)
		enter = clampf(freq.continue_frequency + style.call_tolerance - 0.04 - pressure * (1.0 - freq.strength), 0.0, 1.0)
		if premium:
			enter = 1.0
		attack = minf(enter, freq.reraise_frequency)
		target = roundi(game.current_bet * (2.4 if context.raises_before >= 2 else 3.0))
	else:
		var limp := clampf(0.12 + 0.25 * style.looseness - 0.20 * style.aggression, 0.0, 0.4)
		enter = 1.0 if premium else freq.open_frequency + (1.0 - freq.open_frequency) * limp
		attack = freq.open_frequency * clampf(0.20 + 0.85 * style.aggression + 0.15 * freq.strength, 0.20, 0.98)
		target = roundi(game.big_blind * (2.0 if context.effective_stack_bb <= 15.0 else 2.5))
	var roll := rng.randf()
	var action := "check" if legal.actions.has("check") else "fold"
	var amount := 0
	if roll < enter and legal.actions.has("call"):
		action = "call"
	if roll < attack:
		if legal.actions.has("raise"):
			amount = clampi(target, legal.min_raise_to, legal.max_raise_to)
			action = "raise"
			if amount == legal.max_raise_to:
				action = "all_in"
				amount = 0
		elif legal.actions.has("all_in") and legal.max_raise_to > game.current_bet:
			action = "all_in"
	var labels := {"check": "免费看牌", "call": "范围跟注", "fold": "范围弃牌",
		"raise": "范围再加注" if raised else "范围开池", "all_in": "范围全下"}
	return {"action_type": action, "amount": amount, "decision_label": labels[action],
		"analysis": {"preflop": {"class": freq["class"], "context": context,
			"entry_frequency": enter, "raise_frequency": attack}}}

func _postflop(game: PokerRound, seat: int, style: Dictionary, budget: AiStrategyBudget, history_limit: int) -> Dictionary:
	var hero: Array = game.players[seat].hole_cards
	var board := game.community_cards
	var recent := game.public_action_history.slice(-history_limit)
	var combos := StartingHandTable.build_combo_table()
	var features := {}
	var ranges := []
	# Match ActionEV's clockwise opponent slots, including all-in contenders.
	for offset in range(1, game.players.size()):
		var other := (seat + offset) % game.players.size()
		if game.players[other].status in [TableState.STATUS_FOLDED, TableState.STATUS_OUT]:
			continue
		if budget.should_stop():
			return {}
		var posterior := OpponentRange.new(hero, board, combos, features)
		for observation in recent:
			if budget.should_stop():
				return {}
			posterior.update_from_observation(observation, other)
		ranges.append(posterior)

	var count := 0
	var scores := []
	var equity := 0.0
	var limit := mini(budget.max_samples, ActionEV.MAX_WORLDS)
	var initial_state := budget.action_rng.state
	while count < limit and not budget.should_stop():
		var size := mini(BATCH, limit - count)
		var worlds := MonteCarlo.sample_worlds(hero, board, ranges, size, budget.sample_rng)
		# Never let ActionEV replace an empty supplied batch with its own draw.
		if worlds.size() != size:
			if count == 0:
				return _fallback(game, seat, "incomplete_batch")
			break
		if budget.should_stop():
			break
		var batch := ActionEV.evaluate(game, seat, style, {
			"worlds": worlds, "world_count": size, "rng": budget.sample_rng})
		if batch.world_count != size or batch.candidates.is_empty() or budget.should_stop():
			break
		if count == 0:
			scores = batch.candidates.duplicate(true)
		var fraction := float(size) / (count + size)
		equity = lerpf(equity, batch.equity, fraction)
		# Same legal table and candidate order for every batch.
		for i in scores.size():
			for key in ["ev", "ev_bb", "fold_rate"]:
				if scores[i].has(key):
					scores[i][key] = lerpf(scores[i][key], batch.candidates[i][key], fraction)
		count += size
		# Replay one preference draw at every checkpoint. More samples must
		# only change the estimates, never advance a second action lottery.
		budget.action_rng.state = initial_state
		var chosen := select_close(game, scores, style, budget.action_rng, CLOSE_BB)
		var choice := {"action_type": chosen.action_type, "amount": chosen.amount,
			"decision_label": AiDecision._candidate_label(chosen),
			"analysis": {"action_ev": {"world_count": count, "equity": equity,
				"history_used": recent.size(), "candidates": scores, "assumptions": ActionEV.ASSUMPTIONS}}}
		if not budget.checkpoint(choice, count, 1):
			break
	return {}

static func select_close(game: PokerRound, scores: Array, style: Dictionary, rng: RandomNumberGenerator, margin_bb: float) -> Dictionary:
	var best := -INF
	for score in scores:
		best = maxf(best, score.ev_bb)
	var close := []
	for score in scores:
		if score.ev_bb >= best - margin_bb:
			close.append(score)
	# Keep the original category weighting so extra raise sizes do not
	# multiply aggression. The medium chooser has its own 0.392 BB ceiling.
	return AiDecision._choose_candidate(game, close, style, rng)

func _fallback(game: PokerRound, seat: int, reason: String) -> Dictionary:
	var choice := AiDecision._conservative_fallback(game.get_legal_actions(seat))
	choice["fallback_strategy"] = "check_fold"
	choice["analysis"] = {"reason": reason}
	return choice
