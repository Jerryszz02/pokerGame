extends SceneTree
## Rebuild the small offline policy from paired production rollouts.
const ActionTree = preload("res://scripts/ai/solver/action_tree.gd")
const Rollout = preload("res://scripts/ai/hell/rollout.gd")
const COUNT := 32
const PATH := "res://scripts/ai/hell/preflop.json"
var rng := RandomNumberGenerator.new()
var tiers := {}

func _initialize() -> void:
	rng.seed = 180591
	for key in StartingHandTable.all_class_keys():
		var tier := StartingHandTable.class_tier(key)
		if not tiers.has(tier):
			tiers[tier] = []
		tiers[tier].append_array(StartingHandTable.class_combos(key))
	var rows := {}
	for position in 4:
		for stack in [50, 100]:
			for price in [1, 2, 4, 8]:
				var game := spot(position, stack, price)
				var row := []
				for tier in range(1, 10):
					row.append(mix(game, tier))
				rows["%d/%d/%d" % [position, stack, price]] = row
		print("position ", position, " complete")
	var payload := JSON.stringify({"version": "d1", "rows": rows}) + "\n"
	if "--write" in OS.get_cmdline_user_args():
		var file := FileAccess.open(PATH, FileAccess.WRITE)
		file.store_string(payload)
		file.close()
	print("preflop ", payload.sha256_text())
	quit(int(FileAccess.get_file_as_string(PATH) != payload))

# 0 HU button, 1 HU BB, 2 four-handed blinds, 3 four-handed button.
func spot(position: int, stack: int, price: int) -> PokerRound:
	var game := PokerRound.new()
	game.shuffle_rng.seed = 791
	game.start_new_match(1 if position < 2 else 3, "simple", {"initial_stack": stack * 20}, "train")
	var seat: int = game.button_index if position in [0, 3] else game.big_blind_player_index
	var previous := (seat + game.players.size() - 1) % game.players.size()
	# For a three-bet, the target opens, then faces a raise from its predecessor.
	var opened := false
	while game.current_player_index != seat or game.current_bet != price * 20:
		var actor := game.current_player_index
		var ok: bool
		if actor == seat and price == 8 and not opened:
			opened = true
			ok = game.apply_action("raise", 50)
		elif actor == previous and price > 1 and (price != 8 or opened):
			ok = game.apply_action("raise", price * 20)
		else:
			ok = game.apply_action("call" if game.get_to_call(actor) else "check")
		if not ok or game.stage != "preflop":
			push_error("Invalid training position")
			quit(1)
			return null
	return AiTurnWorker.make_snapshot(game, seat)

func mix(game: PokerRound, tier: int) -> Array:
	var seat := game.current_player_index
	var moves := ActionTree.actions(game, [0.75], false)
	var totals := [0.0, 0.0, 0.0]
	var offset := 3 - moves.size()
	var context := StartingHandTable.context_from_game(game, seat)
	var opening := game.current_bet == game.big_blind
	var raise_p := 0.0
	var fold_p := 0.0
	for sample in COUNT:
		game.players[seat].hole_cards = tiers[tier][rng.randi_range(0, tiers[tier].size() - 1)]
		var prior := StartingHandTable.action_frequencies(game.players[seat].hole_cards, context)
		raise_p += (prior.open_frequency * 0.65 if opening else prior.reraise_frequency) / COUNT
		fold_p += (prior.open_fold_frequency if opening else prior.fold_frequency) / COUNT
		var world := Rollout.sample(game, seat, rng)
		for i in moves.size():
			var child := ActionTree.child(world, moves[i])
			var result := Rollout.finish(game, child, seat, sample % 3, game.players.size() + 1)
			totals[i + offset] += result.value / (game.big_blind * float(COUNT))
	# Shrink noisy estimates toward the tier prior. No fictitious chip awards.
	if offset == 1:
		fold_p = 0.0
	var base := [fold_p, 1.0 - fold_p - raise_p, raise_p]
	var peak: float = totals.slice(offset).max()
	var sum := 0.0
	for i in range(offset, 3):
		totals[i] = exp((totals[i] - peak) / 1.5)
		sum += totals[i]
	var row := []
	for i in 2:
		row.append(roundi(10000.0 * (0.5 * base[i] + 0.5 * totals[i] / sum)))
	row.append(10000 - row[0] - row[1])
	return row
