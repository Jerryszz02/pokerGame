extends RefCounted
const ActionTree = preload("res://scripts/ai/solver/action_tree.gd")
const PATH := "res://scripts/ai/hell/preflop.json"
const DIGEST := "6c8036376985273561033569ca14a320d7edb2d105aea945f90a24d1f28a329a"

static func lookup(game: PokerRound, seat: int, path: String = PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text.sha256_text() != DIGEST:
		return {}
	var data: Dictionary = JSON.parse_string(text)
	var ctx := StartingHandTable.context_from_game(game, seat)
	var position := 0 if ctx.is_button else 1
	if not ctx.is_heads_up:
		position = 2 if ctx.relative_position < 0.5 else 3
	var tier := StartingHandTable.class_tier(StartingHandTable.class_key(game.players[seat].hole_cards))
	var price := float(game.current_bet) / game.big_blind
	var frequencies := [0.0, 0.0, 0.0]
	var weights := {}
	var stacks := _blend([50, 100], ctx.effective_stack_bb)
	var sizes := _blend([1, 2, 4, 8], price)
	for stack in stacks:
		for size in sizes:
			var key := "%d/%d/%d" % [position, stack, size]
			var w: float = stacks[stack] * sizes[size]
			weights[key] = w
			for i in 3:
				frequencies[i] += data.rows[key][tier - 1][i] * w / 10000.0
	# Rebuild against the actual pot and stack. Merge excluded actions with
	# check/call. Only a legal short all-in can substitute for a raise.
	var moves := ActionTree.actions(game, [0.75], true)
	var passive := int(game.get_to_call(seat) > 0)
	var probs := [frequencies[0], frequencies[1]] if passive else [frequencies[0] + frequencies[1]]
	if moves.size() > passive + 1:
		moves.resize(passive + 2)
		probs.append(frequencies[2])
	else:
		probs[passive] += frequencies[2]
	return {"moves": moves, "probs": probs, "rows": weights, "version": data.version, "tier": tier}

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
