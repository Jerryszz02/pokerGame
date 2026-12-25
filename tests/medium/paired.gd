extends SceneTree
## Small heads-up development comparison. Each line is one complete seat pair.
## Usage after --: left right balanced|default groups [first_deal_seed]
const Policy := preload("res://scripts/ai/medium/strategy.gd")
const LEVELS := ["simple", "medium", "hard", "b"]

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() not in [4, 5] or args[0] not in LEVELS or args[1] not in LEVELS \
			or args[2] not in ["balanced", "default"] or int(args[3]) < 1:
		quit(1)
		return
	var first := int(args[4]) if args.size() == 5 else 351000
	var total := 0
	var summaries := []
	for side in 2:
		summaries.append({"level": args[side], "actions": 0, "opens": 0, "calls": 0, "folds": 0,
			"raises": 0, "shoves": 0, "raise_to_bb": [], "elapsed_us": 0})
	for deal in range(first, first + int(args[3])):
		var pair := []
		for left_seat in 2:
			var row := _hand(deal, left_seat, args)
			if row.is_empty():
				push_error("Invalid deal %d seat %d" % [deal, left_seat])
				quit(1)
				return
			total += int(row.left_chips)
			for i in row.actions.size():
				var turn: Array = row.actions[i]
				var summary: Dictionary = summaries[0 if turn[0] == left_seat else 1]
				summary.actions += 1
				summary.elapsed_us += turn[7]
				summary.calls += int(turn[2] == "call")
				summary.folds += int(turn[2] == "fold")
				if turn[4]:
					summary.opens += int(i == 0)
					summary.raises += 1
					summary.shoves += int(turn[5])
					summary.raise_to_bb.append(turn[3] / 20.0)
			pair.append(row)
		print(JSON.stringify({"deal": deal, "pair": pair}))
	for summary in summaries:
		print("SUMMARY ", JSON.stringify(summary))
	print("PASS %s hands=%d net=%d BB/100=%.3f" % [str(args), 2 * int(args[3]), total, 100.0 * total / (40 * int(args[3]))])
	quit()

func _hand(deal: int, left: int, args: PackedStringArray) -> Dictionary:
	var game := PokerRound.new()
	game.shuffle_rng.seed = deal
	game.start_new_match(1, "medium", {}, "paired")
	var style_rng := RandomNumberGenerator.new()
	style_rng.seed = 9200000 + deal
	var levels := [args[left], args[1 - left]]
	var styles := []
	for i in 2:
		var key: String = PersonalityProfiles.PROFILES.keys()[style_rng.randi_range(0, PersonalityProfiles.PROFILES.size() - 1)]
		if args[2] == "balanced" and levels[i] != "simple":
			key = "Balanced"
		elif levels[i] != "hard":
			key = "default"
		styles.append(key)
		game.players[i].personality = {} if key == "default" else PersonalityProfiles.get_profile(key)
	var actions := []
	var ordinal := [0, 0]
	while game.stage != TableState.STAGE_HAND_OVER:
		var seat := game.current_player_index
		if seat < 0 or actions.size() >= 128:
			return {}
		var index := deal * 256 + seat * 128 + int(ordinal[seat])
		ordinal[seat] += 1
		var request: AiStrategy
		if levels[seat] == "b":
			request = AiStrategy.candidate("medium", Policy.VERSION, Policy, index * 2, index * 2 + 1, Policy.SAMPLES, 1)
		else:
			request = AiStrategy.legacy(levels[seat], index * 2 + 1)
		var choice := AiDecision.decide_offline(game, seat, request)
		if choice.is_empty() or not choice.diagnostics.fallback_strategy.is_empty():
			return {}
		if not game.apply_action(choice.action_type, choice.amount, choice.decision_label):
			return {}
		var obs: Dictionary = game.public_action_history.back()
		actions.append([seat, obs.street, obs.action, obs.raise_to, obs.increased_current_bet,
			obs.all_in, choice.diagnostics.samples, choice.diagnostics.elapsed_us])
	if game.players[0].stack + game.players[1].stack != 2 * game.initial_stack:
		return {}
	return {"left_chips": game.players[left].stack - game.initial_stack, "styles": styles, "actions": actions}
