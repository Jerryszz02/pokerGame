extends RefCounted
## Look up showdown equity, then price this exact wager. The sampled table
## never supplies a fixed action for all bets beyond the last price bucket.
const ActionTree = preload("res://scripts/ai/solver/action_tree.gd")
const PATH := "res://scripts/ai/hell/preflop.json"
const DIGEST := "33e078de73af24fb7c0f5555e0618a41382299bf42e2e3e552e134c6c49971ad"
# Extra equity required to realize a hand before showdown, by effective BB.
const DEPTH := [10, 50, 100, 200]
const PREMIUM := {10: 0.015, 50: 0.055, 100: 0.07, 200: 0.085}

static func lookup(game: PokerRound, seat: int, path: String = PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text.sha256_text() != DIGEST:
		return {}
	var data: Dictionary = JSON.parse_string(text)
	var cards: Array = game.players[seat].hole_cards
	var key := StartingHandTable.class_key(cards)
	var ctx := StartingHandTable.context_from_game(game, seat)
	var raises := int(ctx.raises_before)
	var risk := _price(game, seat)
	var rows := _blend(DEPTH, ctx.effective_stack_bb)
	var premium := 0.0
	for stack in rows:
		premium += PREMIUM[stack] * rows[stack]
	var opponents := float(ctx.live_players - 1) if raises == 0 else float(risk.contenders)
	var lo := floori(opponents)
	var hi := ceili(opponents)
	var range_index := mini(raises, 2)
	var strength := lerpf(data.rows[key][lo - 1][range_index], data.rows[key][hi - 1][range_index],
		opponents - lo) / 10000.0
	var share := 1.0 / (1.0 + opponents)
	var edge: float = (strength - share) / share
	var position := float(ctx.relative_position) - 0.5
	var committed: bool = risk.cost >= game.players[seat].stack or not game._opponent_can_bet(seat)
	var continuation := 1.0
	var aggression := 0.0
	if raises == 0:
		# An unraised pot is priced against the players behind, not just blinds.
		var floor_edge := -0.12 - 0.4 * position if ctx.is_heads_up else 0.05 - 0.36 * position
		if not ctx.is_heads_up and ctx.is_blind:
			floor_edge -= 0.15
		continuation = _sigmoid(10.0 * (edge - floor_edge))
		aggression = _sigmoid(9.0 * (edge - floor_edge - 0.09))
	else:
		var odds: float = float(risk.cost) / (risk.pot + risk.expected_calls)
		var adjustment := premium - 0.05 * position
		if ctx.closing_action:
			adjustment -= 0.025
		var required: float = odds if committed else odds + maxf(0.0, adjustment) * minf(1.0, 3.0 * share)
		# A cold player facing multiple raises cannot assume all the remaining
		# players will contribute the price of a call to the current pot.
		if raises >= 2 and not ctx.closing_action and not committed:
			required += 0.025
		continuation = _sigmoid((strength - required) / 0.022)
		var threshold := 0.23 + 0.08 * mini(3, raises - 1)
		aggression = _sigmoid(11.0 * (edge - threshold))
	# Deep pots need more than a marginal edge to risk the entire stack.
	var moves := ActionTree.actions(game, [0.65 if raises == 0 else 0.55], true)
	var passive := int(risk.cost > 0)
	moves.resize(mini(moves.size(), passive + 2))
	if passive == 0:
		continuation = 1.0
	if moves.size() == passive + 1:
		aggression = 0.0
	elif moves.back().action_type == "all_in" and ctx.effective_stack_bb > 20:
		aggression *= _sigmoid(12.0 * (edge - 0.32))
	var probs := [1.0 - continuation] if passive else []
	probs.append(continuation * (1.0 - aggression))
	if moves.size() > passive + 1:
		probs.append(continuation * aggression)
	return {"moves": moves, "probs": probs, "rows": rows, "version": data.version,
		"tier": StartingHandTable.class_tier(key), "equity": strength, "price": risk,
		"raises": raises, "opponents": ctx.live_players - 1, "position": ctx.relative_position}

static func _price(game: PokerRound, seat: int) -> Dictionary:
	var cost := mini(game.get_to_call(seat), int(game.players[seat].stack))
	var cap := int(game.players[seat].total_bet) + cost
	var pot := cost
	var contenders := 0.0
	var expected_calls := 0.0
	for i in game.players.size():
		var player: Dictionary = game.players[i]
		pot += mini(cap, player.total_bet)
		if i == seat or player.status in ["folded", "out"]:
			continue
		var outstanding := clampi(cap - player.total_bet, 0, player.stack)
		if outstanding == 0:
			contenders += 1.0
		else:
			# Keep the supported pot separate from the estimated additional money.
			var chance := 0.45 if player.has_acted else 0.25
			contenders += chance
			expected_calls += chance * outstanding
	return {"pot": maxi(pot, 1), "cost": cost, "contenders": clampf(contenders, 1.0, 5.0),
		"expected_calls": expected_calls}

static func _sigmoid(x: float) -> float:
	return 1.0 / (1.0 + exp(-clampf(x, -30.0, 30.0)))

static func _blend(grid: Array, value: float) -> Dictionary:
	if value <= grid[0]:
		return {grid[0]: 1.0}
	for i in range(1, grid.size()):
		if value == grid[i]:
			return {grid[i]: 1.0}
		if value < grid[i]:
			var fraction: float = (value - grid[i - 1]) / (grid[i] - grid[i - 1])
			return {grid[i - 1]: 1.0 - fraction, grid[i]: fraction}
	return {grid.back(): 1.0}
