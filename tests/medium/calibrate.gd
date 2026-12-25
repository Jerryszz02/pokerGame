extends SceneTree
## Change one knob at a time. Reference values are independent samples of
## the same response model, not a statement of true expected winnings.
const Policy := preload("res://scripts/ai/medium/strategy.gd")
const TRIALS := 4
const MARGINS := [0.0, 0.20, 0.39]

class ShortHistory extends Policy:
	func decide(game: PokerRound, seat: int, budget: AiStrategyBudget) -> Dictionary:
		return _postflop(game, seat, AiDecision.profile_for_difficulty("medium"), budget, 4)

class LongHistory extends Policy:
	func decide(game: PokerRound, seat: int, budget: AiStrategyBudget) -> Dictionary:
		return _postflop(game, seat, AiDecision.profile_for_difficulty("medium"), budget, 20)

var results := {}
var failed := false

func _init() -> void:
	for seats in [2, 4]:
		for deal in [81031, 81129]:
			for street in ["flop", "turn", "river"]:
				var game := PokerRound.new()
				game.shuffle_rng.seed = deal
				game.start_new_match(seats - 1, "medium", {}, "calibrate")
				while game.stage != street:
					if not game.apply_action("call" if game.get_to_call(game.current_player_index) else "check"):
						quit(1)
						return
				if deal == 81031 and not game.apply_action("raise", 60):
					quit(1)
					return
				_measure(game, deal * 100 + seats * 10 + game.community_cards.size())
				if failed:
					quit(1)
					return
	for key in results:
		var row: Dictionary = results[key]
		var n: int = row.times.size()
		row.times.sort()
		print("%s n=%d maxEV_sd=%.4f ref_gap=%.4f changed=%d/%d mean_ms=%.2f p95_ms=%.2f" % [
			key, n, row.sd * TRIALS / n, row.gap / (16 * n), row.changed, 16 * n,
			row.times.reduce(func(a, b): return a + b) / (1000.0 * n), row.times[ceili(n * 0.95) - 1] / 1000.0])
	print("PASS medium calibration")
	quit()

func _measure(game: PokerRound, seed_id: int) -> void:
	var style := AiDecision.profile_for_difficulty("medium")
	var reference := {}
	for i in 3:
		var sample := _run(game, Policy, seed_id * 100 + 50 + i, 400)
		if failed:
			return
		for score in sample.analysis.action_ev.candidates:
			var key := _key(score)
			reference[key] = reference.get(key, 0.0) + score.ev_bb / 3.0
	var best: float = reference.values().max()
	for config in [[120, Policy, 10], [200, Policy, 10], [320, Policy, 10],
			[200, ShortHistory, 4], [200, LongHistory, 20]]:
		var peaks := []
		for trial in TRIALS:
			var seed_value := seed_id * 100 + trial
			var choice := _run(game, config[1], seed_value, config[0])
			if failed:
				return
			var scores: Array = choice.analysis.action_ev.candidates
			var peak := -INF
			for score in scores:
				peak = maxf(peak, score.ev_bb)
			peaks.append(peak)
			for margin in MARGINS:
				var key := str([config[0], config[2], margin])
				if not results.has(key):
					results[key] = {"times": [], "gap": 0.0, "changed": 0, "sd": 0.0}
				var row: Dictionary = results[key]
				row.times.append(choice.diagnostics.elapsed_us)
				var rng := RandomNumberGenerator.new()
				for draw in 16:
					rng.seed = seed_value * 16 + draw
					var picked := Policy.select_close(game, scores, style, rng, margin)
					row.gap += best - reference[_key(picked)]
					row.changed += int(picked.ev_bb < peak)
				if trial == TRIALS - 1:
					var mean: float = peaks.reduce(func(a, b): return a + b) / TRIALS
					var variance := 0.0
					for value in peaks:
						variance += pow(value - mean, 2) / (TRIALS - 1)
					row.sd += sqrt(variance)

func _key(score: Dictionary) -> String:
	return "%s-%d" % [score.action_type, score.amount]

func _run(game: PokerRound, policy: GDScript, sample_seed: int, size: int) -> Dictionary:
	var request := AiStrategy.candidate("medium", "experiment", policy, sample_seed, 8, size, 1)
	var choice := AiDecision.decide_offline(game, game.current_player_index, request)
	if choice.is_empty() or choice.diagnostics.samples != size or not choice.diagnostics.fallback_strategy.is_empty():
		failed = true
	return choice
