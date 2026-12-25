extends SceneTree
## Exercise the real postflop work on isolated visible snapshots. Never include
## these per-phase clocks in fixed-work replay records.
const Policy := preload("res://scripts/ai/medium/strategy.gd")

func _init() -> void:
	for n in [2, 4, 6]:
		for street in ["flop", "turn", "river"]:
			for short in [false, true]:
				if short and n == 2:
					continue
				if not measure(n, street, short):
					quit(1)
					return
	print("PASS medium timing")
	quit()

func measure(n: int, street: String, short: bool) -> bool:
	var game := PokerRound.new()
	game.shuffle_rng.seed = 5000 + n
	for i in n:
		# The big blind is all-in before the first voluntary action.
		game.initial_stack = game.big_blind if short and i == 2 else 1000
		game.players.append(game._make_player(i, str(i), false, "medium", {}))
	game.start_next_hand()
	while game.stage != street:
		var action := "call" if game.get_to_call(game.current_player_index) else "check"
		if not game.apply_action(action):
			return false
	if not game.apply_action("raise", 60):
		return false
	var seat := game.current_player_index
	var visible := AiTurnWorker.make_snapshot(game, seat)
	var spec := {"time_ms": 300, "stats": {}, "max_samples": Policy.SAMPLES, "max_depth": 1,
		"sample_seed": 913, "action_seed": 70}
	var policy := Policy.new()
	var budget := AiStrategyBudget.new(visible.get_legal_actions(seat), spec, null)
	policy.decide(visible, seat, budget)
	print(JSON.stringify({"n": n, "street": street, "short": short, "samples": budget._samples,
		"ranges_us": policy.ranges_us, "sampling_us": policy.sampling_us, "scoring_us": policy.scoring_us,
		"total_us": Time.get_ticks_usec() - budget._started}))
	return true
