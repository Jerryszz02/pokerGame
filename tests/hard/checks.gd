extends SceneTree

const Hard := preload("res://scripts/ai/hard/strategy.gd")
const Fixture := preload("res://tests/fixtures/legacy_ai.gd")
const Model := Hard.Model
var failures := 0

class Interrupted:
	extends AiStrategyBudget
	var polls := 0
	func should_stop() -> bool:
		if _samples == 4:
			polls += 1
			if polls >= 8:
				return true
		return super.should_stop()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)

func _init() -> void:
	preflop()
	public_boundary()
	side_pots()
	batches()
	river()
	playthrough()
	if failures == 0:
		print("PASS hard: preflop, visibility, ranges, pots, paired batches, enumeration, full hands")
	quit(int(failures > 0))

static func table(stacks: Array, seed_value: int = 319) -> PokerRound:
	var game := PokerRound.new()
	game.shuffle_rng.seed = seed_value
	game.capture_decision_context = false
	game.record_frames = false
	game.record_events = false
	for i in stacks.size():
		var p := game._make_player(i, str(i), false, "hard", PersonalityProfiles.default_profile())
		p.stack = stacks[i]
		game.players.append(p)
	game.start_next_hand()
	return game

static func decision(game: PokerRound, samples := 16, depth := 4, counts := {}, seed_value := 123,
		policy: GDScript = Hard, time_ms := -1) -> Dictionary:
	var spec := AiStrategy.candidate("hard", Hard.VERSION, policy, seed_value, 456, samples, depth, time_ms)
	var choice := AiDecision.decide_offline(game, game.current_player_index, spec.with_public_counts(counts))
	choice.diagnostics.erase("elapsed_us")
	return choice

static func budget_for(game: PokerRound, interrupted := false) -> AiStrategyBudget:
	var legal := game.get_legal_actions(game.current_player_index)
	var spec := {"time_ms": -1, "stats": {}, "max_samples": 32, "max_depth": 4, "sample_seed": 123, "action_seed": 456}
	if interrupted:
		return Interrupted.new(legal, spec, null)
	return AiStrategyBudget.new(legal, spec, null)

func preflop() -> void:
	for depth in [10, 20, 50, 100, 200, 1000]:
		var game := table([20 * depth, 20 * depth])
		game.players[0].hole_cards = StartingHandTable.class_combos("AA")[0]
		var first := decision(game)
		check(first.analysis.spot == "unopened" and first.analysis.effective_bb == depth, "opening depth")
		check(first.analysis.shove == (depth == 10), "AA open sizing at %d BB" % depth)
		check(game.apply_action("raise", 45), "open")
		check(decision(game).analysis.spot == "open", "open response")
		check(game.apply_action("raise", 120), "3bet")
		check(decision(game).analysis.spot == "reraise", "3bet response")
		check(game.apply_action("all_in"), "all in")
		game.players[1].hole_cards = StartingHandTable.class_combos("KK")[0]
		var reply := decision(game)
		check(reply.analysis.spot == "all_in" and reply.analysis.all_in_call and not reply.analysis.shove, "call-off")
		check(game.apply_action(reply.action_type, reply.amount), "call-off legal")
	var game := table([2000, 2000, 85])
	check(game.apply_action("raise", 70) and game.apply_action("call") and game.apply_action("all_in"), "short raise")
	check(decision(game).action_type in ["fold", "call"], "no reopening")
	var shallow := table([20000, 200])
	check(decision(shallow).analysis.effective_bb == 10, "covered opponent")
	var heads_up := table([2000, 2000])
	heads_up.players[0].hole_cards = StartingHandTable.class_combos("T8o")[0]
	var overfold := {1: {"fold_to_raise": {"hits": 49, "opportunities": 50}}}
	var station := {1: {"call": {"hits": 49, "opportunities": 50}}}
	var baseline: float = decision(heads_up).analysis.raise_chance
	var pressure: float = decision(heads_up, 16, 4, overfold).analysis.raise_chance
	var restrained: float = decision(heads_up, 16, 4, station).analysis.raise_chance
	check(pressure > baseline and restrained < baseline, "pressure responds to counts")
	var style_seen := {}
	for k in range(40):
		var spec := AiStrategy.candidate("hard", "c1", Hard, 12, k, 32, 4)
		var choice := AiDecision.decide_offline(shallow, 0, spec)
		style_seen[choice.action_type] = true
	check(style_seen.size() > 1, "stochastic policy")

func public_boundary() -> void:
	var game := Fixture.position(4, "turn")
	var seat := game.current_player_index
	var initial := decision(game)
	var deal := game.shuffle_rng.state
	game.deck.cards.clear()
	for i in game.players.size():
		if i != seat:
			game.players[i].hole_cards = []
			game.players[i].personality = PersonalityProfiles.get_profile("Rock")
			game.players[i].hand_result = {"rank_value": 8}
	for obs in game.public_action_history:
		obs.board_before = game.community_cards
		obs.secret = 123
	check(initial == decision(game) and game.shuffle_rng.state == deal, "private data and future board invariance")
	var small := Model.tendencies({"fold_to_raise": {"hits": 1, "opportunities": 1}})
	check(small.pressure > 0 and small.pressure < 0.02, "shrinkage")
	var fold_stats := {"fold_to_raise": {"hits": 97, "opportunities": 100}}
	var call_stats := {"call": {"hits": 97, "opportunities": 100}}
	var seen := decision(game, 16, 4, {0: fold_stats, 2: call_stats, seat: fold_stats})
	check(seen.analysis.reads[0].pressure > 0 and seen.analysis.reads[2].pressure < 0, "seat isolation")
	check(not seen.analysis.reads.has(seat) and seen.analysis.reads[3].pressure == 0.0, "no self reads")
	check(initial == decision(game), "no table state retained")
	var snapshot := AiTurnWorker.make_snapshot(Fixture.position(4, "turn"), seat)
	var budget := budget_for(snapshot)
	var reads := {0: Model.tendencies({}), 2: Model.tendencies({}), 3: Model.tendencies({})}
	var ranges := Model.build_ranges(snapshot, seat, reads.keys(), reads, budget)
	var hole: Array = snapshot.players[seat].hole_cards
	# A changed turn blocks different cards but must leave the relative
	# likelihood of a surviving flop combo unchanged.
	var before: Dictionary = {}
	for i in ranges[0].combos.size():
		before[CardUtil.labels(ranges[0].combos[i])] = ranges[0].weights[i]
	snapshot.community_cards[3] = CardUtil.without_known(CardUtil.full_deck(), hole + snapshot.community_cards)[0]
	var changed := Model.build_ranges(snapshot, seat, reads.keys(), reads, budget)
	var compared := 0
	for i in changed[0].combos.size():
		var key := CardUtil.labels(changed[0].combos[i])
		if before.has(key):
			check(before[key] == changed[0].weights[i], "no hindsight")
			compared += 1
	check(compared == 990, "common support on two different turns")
	var worlds := MonteCarlo.sample_worlds(hole, snapshot.community_cards, changed, 60, budget.sample_rng)
	check(worlds.size() == 60 and ranges[0].combos.size() == 1035, "legal joint support")
	for world in worlds:
		var keys := {}
		for card in hole + world.board + world.opponents[0] + world.opponents[1] + world.opponents[2]:
			keys[CardUtil.card_key(card)] = true
		check(keys.size() == 13, "joint blockers")

func side_pots() -> void:
	for short_hero in [false, true]:
		var game := table([40, 300, 180] if short_hero else [300, 40, 180])
		check(game.apply_action("call") and game.apply_action("call") and game.apply_action("check"), "multiway flop")
		check(game.apply_action("all_in") and game.apply_action("all_in"), "side pot formation")
		var snapshot := AiTurnWorker.make_snapshot(game, 0)
		var board := [CardUtil.make_card(2,"S"), CardUtil.make_card(3,"D"), CardUtil.make_card(7,"C"),
			CardUtil.make_card(9,"H"), CardUtil.make_card(11,"S")]
		snapshot.community_cards = board.slice(0, 3)
		snapshot.players[0].hole_cards = StartingHandTable.class_combos("AA" if short_hero else "KK")[0]
		var world := {"ranks": {}, "board": board, "opponents": [
			StartingHandTable.class_combos("KK" if short_hero else "AA")[0], StartingHandTable.class_combos("QQ")[0]]}
		var sim := Hard.Rollout.new()
		var value := sim.score(snapshot, [1,2], world, {"action_type": "call", "amount": 0}, {}, budget_for(game), true)
		# Short wins only 120, at a cost of 20. Deep wins only 280, costing 160.
		check(value.net == (100 if short_hero else 120), "net from decision, main vs side")
		check(sim.side_pots.size() == 2 and sim.side_pots[0].amount == 120 and sim.side_pots[1].amount == 280, "refund")
		if short_hero:
			check(Model.contestable(snapshot, 0).pot == 100 and sim.players[1].stack == 400, "short cap and excess return")

func batches() -> void:
	var game := Fixture.position(2, "flop")
	var full := decision(game, 32)
	var answered := 0
	var refined := 0
	var sizes := {}
	for row in full.analysis.candidates:
		answered += row.answered
		refined += int(row.refined)
		check(not sizes.has([row.action, row.amount]), "no duplicate sizes")
		sizes[[row.action, row.amount]] = true
		check(is_finite(row.ev) and row.paired_se >= 0, "finite comparative error")
	check(answered > 0 and refined > 0, "reraise response and size refinement")
	check(full.diagnostics.depth == 4 and full.diagnostics.samples == 32, "full budget")
	check(decision(game, 7, 0).diagnostics.depth == 0, "passive horizon")
	check(decision(game, 7, 1).diagnostics.samples == 7, "partial last batch")
	check(decision(game, 32, 4, {}, 123, Hard, 0).diagnostics.fallback_strategy == "check_fold", "deadline")
	var budget := budget_for(game, true)
	Hard.new().decide(AiTurnWorker.make_snapshot(game, game.current_player_index), game.current_player_index, budget)
	check(budget._samples == 4 and budget._last.analysis == decision(game, 4).analysis, "interrupted next batch discarded")

static func facing_river(seed_value: int) -> PokerRound:
	var game := table([2000, 2000], seed_value)
	while game.stage != "river":
		game.apply_action("call" if game.get_to_call(game.current_player_index) else "check")
	game.apply_action("all_in")
	return game

func river() -> void:
	var game := facing_river(320)
	var exact := decision(game, 990)
	var call: Dictionary = exact.analysis.candidates[1]
	check(exact.analysis.enumerated and call.se == 0 and exact.diagnostics.samples == 990, "complete enumeration")
	var hero: Array = game.players[0].hole_cards
	var board := game.community_cards
	var rank := HandEvaluator.evaluate(hero + board)
	var total := 0.0
	var mass := 0.0
	var count := 0
	# Independent class traversal and closed-form payout oracle for equal stacks.
	for key in StartingHandTable.all_class_keys():
		for combo in StartingHandTable.class_combos(key):
			if CardUtil.without_known(combo, hero + board).size() < 2:
				continue
			count += 1
			var weight := 1.0
			for obs in game.public_action_history:
				if obs.actor == 1:
					var strength := Model.texture(combo, obs.board_before, StartingHandTable.class_strength(key))
					weight *= Model.likelihood(obs, strength, Model.tendencies({}))
			var cmp := HandEvaluator.compare_results(rank, HandEvaluator.evaluate(combo + board))
			total += weight * (20 + 2000 * cmp)
			mass += weight
	check(count == 990 and is_equal_approx(total / mass, call.ev), "weighted call vs fold oracle")
	check(exact.action_type == ("call" if total > 0 else "fold"), "river call boundary")

func playthrough() -> void:
	var showdown := false
	for k in range(12):
		var game := table([2000, 2000], k + 10)
		var turns := 0
		while game.stage != "hand_over" and turns < 100:
			var move := decision(game, 8, 4, {}, k * 100 + turns)
			check(move.diagnostics.fallback_strategy.is_empty(), "no fallback")
			check(game.apply_action(move.action_type, move.amount), "legal action")
			turns += 1
		check(game.stage == "hand_over" and game.players[0].stack + game.players[1].stack == 4000, "hand integrity")
		showdown = showdown or not game.players[0].hand_result.is_empty()
	check(showdown, "independent showdown")
