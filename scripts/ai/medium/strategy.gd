extends RefCounted
## Offline medium candidate. The request owns both random streams and the work limit.
const VERSION := "b2"
const SAMPLES := 200
const BATCH := 20
const HISTORY := 10
const CLOSE_BB := 0.20

const PREVIEW := 4
const RETURN_US := 5000

# This posterior is built once, then sampled read-only for a single decision.
# Keep all of OpponentRange's updates and normalization in their original order.
# Only the final cumulative distribution is ever used by MonteCarlo.
class DecisionRange extends OpponentRange:
	# For a fixed public board, rank-equivalent holdings only differ in
	# made-hand strength when a flush can be made. At most one suit can
	# reach five. Record exactly which ranks of the holding belong to it.
	# Draw potential remains combo-specific in the parent.
	func _combo_strength(combo: Array, board: Array) -> float:
		if board.is_empty():
			return super._combo_strength(combo, board)
		var n := board.size()
		if not _feature_cache.has(n):
			var counts := {}
			var suited := ""
			for card in board:
				counts[card.suit] = counts.get(card.suit, 0) + 1
				if counts[card.suit] >= 3:
					suited = card.suit
			_feature_cache[n] = {"suit": suited, "count": counts.get(suited, 0), "made": {}}
		# The offline snapshot builds each board_before from the same
		# current-board prefix, so its length identifies it for this job.
		var row: Dictionary = _feature_cache[n]
		var first := int(combo[0].suit == row.suit)
		var second := int(combo[1].suit == row.suit)
		var mask := first * 2 + second if row.count + first + second >= 5 else 0
		var key: int = (combo[0].rank * 16 + combo[1].rank) * 4 + mask
		if not row.made.has(key):
			row.made[key] = super._combo_strength(combo, board)
		return row.made[key]

	func _rebuild_distribution() -> void:
		pass

	func freeze() -> void:
		super._rebuild_distribution()

	func _rebuild_distribution_if_needed() -> void:
		# No class-prior changes after freeze. Avoid serializing the same 169
		# weights on every draw (and every collision retry).
		pass

# Per-instance profiling, kept out of the returned decision and replay traces.
var ranges_us := 0
var sampling_us := 0
var scoring_us := 0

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
	var start := Time.get_ticks_usec()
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
		var posterior := DecisionRange.new(hero, board, combos, features)
		for observation in recent:
			if budget.should_stop():
				return {}
			posterior.update_from_observation(observation, other)
		posterior.freeze()
		ranges.append(posterior)
	ranges_us = Time.get_ticks_usec() - start

	var count := 0
	var scores := []
	var equity := 0.0
	var limit := mini(budget.max_samples, ActionEV.MAX_WORLDS)
	var timed := budget._time_ms >= 0
	var deadline := budget._started + budget._time_ms * 1000
	var last_batch_us := 0
	var initial_state := budget.action_rng.state
	while count < limit and not budget.should_stop():
		var began := Time.get_ticks_usec()
		if timed and count > 0 and began + RETURN_US + last_batch_us * 5 / 4 >= deadline:
			break
		var size := mini(BATCH, limit - count)
		var worlds := MonteCarlo.sample_worlds(hero, board, ranges, size, budget.sample_rng)
		sampling_us += Time.get_ticks_usec() - began
		# Never let ActionEV replace an empty supplied batch with its own draw.
		if worlds.size() != size:
			if count == 0:
				return _fallback(game, seat, "incomplete_batch")
			break
		if budget.should_stop():
			break
		# A timed prefix uses the exact same worlds and response rolls as
		# the full first batch. Restore both streams before expanding it.
		if timed and count == 0 and size > PREVIEW:
			var state := budget.sample_rng.state
			var preview := _evaluate(game, seat, style, worlds.slice(0, PREVIEW), budget)
			if preview.world_count != PREVIEW or preview.candidates.is_empty() or budget.should_stop():
				break
			if not _save(game, style, budget, initial_state, PREVIEW, preview.equity, recent.size(), preview.candidates):
				break
			if Time.get_ticks_usec() + RETURN_US + scoring_us * size / PREVIEW >= deadline:
				break
			budget.sample_rng.state = state
		var batch := _evaluate(game, seat, style, worlds, budget)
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
		if not _save(game, style, budget, initial_state, count, equity, recent.size(), scores):
			break
		last_batch_us = Time.get_ticks_usec() - began
	return {}

func _evaluate(game: PokerRound, seat: int, style: Dictionary, worlds: Array, budget: AiStrategyBudget) -> Dictionary:
	var start := Time.get_ticks_usec()
	var result := ActionEV.evaluate(game, seat, style, {
		"worlds": worlds, "world_count": worlds.size(), "rng": budget.sample_rng})
	scoring_us += Time.get_ticks_usec() - start
	return result

func _save(game: PokerRound, style: Dictionary, budget: AiStrategyBudget, initial_state: int,
		count: int, equity: float, history: int, scores: Array) -> bool:
	# Replay the same preference draw at every complete checkpoint.
	budget.action_rng.state = initial_state
	var chosen := select_close(game, scores, style, budget.action_rng, CLOSE_BB)
	var choice := {"action_type": chosen.action_type, "amount": chosen.amount,
		"decision_label": AiDecision._candidate_label(chosen),
		"analysis": {"action_ev": {"world_count": count, "equity": equity,
			"history_used": history, "candidates": scores, "assumptions": ActionEV.ASSUMPTIONS}}}
	return budget.checkpoint(choice, count, 1)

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
