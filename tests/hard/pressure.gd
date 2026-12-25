extends SceneTree
## Public-prefix regression and fresh, paired continuations. Do not interpret
## the checkdown model as a tournament or a population prior.
const Hard := preload("res://scripts/ai/hard/strategy.gd")
const Checks := preload("res://tests/hard/checks.gd")
var errors := 0

func _init() -> void:
	var game := Checks.table([2000, 2000, 2000, 2000, 2000, 2000])
	for amount in [50, 130, 340, 890, 2000]:
		if not game.apply_action("raise", amount):
			errors += 1
	var seat := game.current_player_index
	game.players[seat].hole_cards = StartingHandTable.class_combos("JJ")[0]
	var priced := Checks.decision(game)
	if priced.analysis.aggressors != 5 or priced.analysis.exposure != 1.0 or priced.analysis.invested != float(game.players[seat].current_bet) / 2000:
		errors += 1
	holdout(game, "crowded")
	game.players[seat].hole_cards = StartingHandTable.class_combos("72o")[0]
	if Checks.decision(game).analysis.play > 0.05:
		errors += 1
	var deep := Checks.table([4000, 4000, 4000, 4000])
	if not deep.apply_action("raise", 60) or not deep.apply_action("raise", 220) or not deep.apply_action("call"):
		errors += 1
	deep.players[deep.current_player_index].hole_cards = StartingHandTable.class_combos("QQ")[0]
	var direct := Checks.decision(deep)
	if direct.analysis.cold_calls != 1 or direct.analysis.aggressors != 2 or direct.analysis.exposure >= 0.1:
		errors += 1
	var neutral := Hard.Model.tendencies({})
	var caller_p := Hard.Model.passive_probability(deep, deep.public_action_history.back().actor, neutral)
	var aggressor_p := Hard.Model.passive_probability(deep, deep.public_action_history.front().actor, neutral)
	var untouched := Hard.Model.passive_probability(deep, deep.current_player_index, neutral)
	if caller_p <= untouched or untouched <= 0 or aggressor_p != 0:
		errors += 1
	holdout(deep, "cold-call")
	var short := Checks.table([2000, 2000, 85])
	if not short.apply_action("raise", 70) or not short.apply_action("call") or not short.apply_action("all_in"):
		errors += 1
	var short_move := Checks.decision(short)
	if not short_move.analysis.short_raise or short_move.analysis.raise_chance != 0:
		errors += 1
	if not errors:
		print("PASS hard pressure")
	quit(int(errors > 0))

func holdout(game: PokerRound, label: String) -> void:
	var seat := game.current_player_index
	var visible := AiTurnWorker.make_snapshot(game, seat)
	var opponents := []
	var reads := {}
	for i in game.players.size():
		if i != seat:
			opponents.append(i)
			reads[i] = Hard.Model.tendencies({})
	var budget := Checks.budget_for(visible)
	var ranges := Hard.Model.build_ranges(visible, seat, opponents, reads, budget)
	var legal := game.get_legal_actions(seat)
	var actions := [["fold", 0], ["call", 0]]
	if legal.actions.has("raise"):
		actions.append(["raise", clampi(3 * game.current_bet, legal.min_raise_to, legal.max_raise_to)])
		actions.append(["all_in", 0])
	for seed_id in [735801, 959817]:
		budget.sample_rng.seed = seed_id
		var worlds := MonteCarlo.sample_worlds(visible.players[seat].hole_cards, [], ranges, 128, budget.sample_rng)
		var net := {}
		for move in actions:
			net[move[0]] = 0.0
		for world in worlds:
			for move in actions:
				var game_copy := Hard.Rollout.new()
				world.ranks = {}
				game_copy.load_world(visible, opponents, world)
				var start: int = game_copy.players[seat].stack
				if not game_copy.apply_action(move[0], move[1]):
					errors += 1
					return
				# All players finish outstanding bets, then check through.
				while game_copy.stage != "hand_over":
					var call := game_copy.get_to_call(game_copy.current_player_index) > 0
					if not game_copy.apply_action("call" if call else "check"):
						errors += 1
						return
				net[move[0]] += (game_copy.players[seat].stack - start) / float(game.big_blind * worlds.size())
		if worlds.size() != 128:
			errors += 1
		print(label, " seed=", seed_id, " net BB after decision ", net)
