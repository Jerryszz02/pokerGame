extends SceneTree

const Policy := preload("res://scripts/ai/medium/strategy.gd")
const Cases := preload("res://tests/fixtures/legacy_ai.gd")
var failures := 0

class OneBatch extends AiStrategyBudget:
	var accepted := {}
	var checkpoints := 0

	func checkpoint(choice: Dictionary, samples: int, depth: int) -> bool:
		checkpoints += 1
		if super.checkpoint(choice, samples, depth):
			accepted = choice.duplicate(true)
		return false

func _init() -> void:
	_preflop()
	_budget_and_visibility()
	_batches()
	_made_cache()
	_prepared_equity()
	_style_round_trip()
	_short_call()
	_showdown()
	if failures == 0:
		print("PASS medium strategy")
	quit(failures)

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _choose(game: PokerRound, seed_value := 70, samples := 21, depth := 1, ms := -1) -> Dictionary:
	var request := AiStrategy.candidate("medium", Policy.VERSION, Policy, 913, seed_value, samples, depth, ms)
	var result := AiDecision.decide_offline(game, game.current_player_index, request)
	result.diagnostics.erase("elapsed_us")
	return result

func _distribution(game: PokerRound, key: String, style := "") -> Array:
	var actor: Dictionary = game.players[game.current_player_index]
	actor.hole_cards = StartingHandTable.class_combos(key)[0]
	actor.personality = {} if style.is_empty() else PersonalityProfiles.get_profile(style)
	var counts := [0, 0, 0] # fold, call/check, raise/all-in
	for seed_value in 256:
		var result := _choose(game, seed_value)
		_check(result.diagnostics.samples == 0 and result.diagnostics.fallback_strategy == "", "direct rule")
		match result.action_type:
			"fold": counts[0] += 1
			"call", "check": counts[1] += 1
			"raise", "all_in": counts[2] += 1
	return counts

func _preflop() -> void:
	var game := Cases.position(6, "preflop")
	var early := _distribution(game, "87s")
	for i in 3:
		_check(game.apply_action("fold"), "fold to button")
	var late := _distribution(game, "87s")
	var hu := Cases.position(2, "preflop")
	var heads_up := _distribution(hu, "87s")
	print("87s fold/passive/raise early=%s button=%s heads_up=%s" % [early, late, heads_up])
	_check(early[0] > late[0] and late[0] >= heads_up[0], "position and live players")
	var short := Cases.position(6, "preflop")
	short.players[short.current_player_index].stack = 160
	_check(_distribution(short, "87s")[0] > early[0], "short speculative entry")
	var facing := Cases.position(4, "preflop")
	_check(facing.apply_action("raise", 60), "open")
	var once := _distribution(facing, "KQo")
	_check(facing.apply_action("raise", 180), "three-bet")
	var twice := _distribution(facing, "KQo")
	_check(twice[0] > once[0], "repeated raises")
	_check(_distribution(facing, "AA")[0] == 0, "premium continuation")
	_check(_distribution(facing, "72o")[0] > 240, "weak facing pressure")
	var tag := _distribution(hu, "KQo", "TightAggressive")
	var station := _distribution(hu, "KQo", "CallingStation")
	print("KQo fold/passive/raise one=%s two=%s TAG=%s station=%s" % [once, twice, tag, station])
	_check(tag[2] > station[2] + 50 and tag[1] < station[1], "preset separation")
	_check(hu.apply_action("call"), "limp")
	_check(_distribution(hu, "72o")[0] == 0, "free option")
	var shove := Cases.position(2, "preflop")
	shove.players[0].stack = 24
	_check(_distribution(shove, "AA")[2] > 0, "short aggressive all-in")
	_check(shove.apply_action("all_in"), "short shove")
	_check(_distribution(shove, "AA") == [0, 256, 0], "cannot raise into dry pot")

func _budget_and_visibility() -> void:
	var game := Cases.position(2, "flop")
	var seat := game.current_player_index
	game.players[seat].difficulty = "medium"
	var first := _choose(game)
	var trace: Dictionary = first.diagnostics
	_check(trace.samples == 21 and trace.depth == 1 and trace.stop_reason == "sample_budget", "remainder batch")
	_check(trace.style.name == "Medium" and trace.fallback_strategy == "", "base profile")
	_check(first.analysis.action_ev.candidates.size() == 6, "priced options and distinct sizes")
	game.deck.cards.clear()
	game.shuffle_rng.seed = 70
	game.players[1 - seat].hole_cards.clear()
	game.players[1 - seat].personality = PersonalityProfiles.get_profile("Rock")
	game.players[1 - seat].hand_result = {"rank_value": 8}
	game._completed_record = {"secret": 123}
	game.public_action_history.back()["secret"] = 8
	_check(first == _choose(game), "hidden information isolation")
	_check(first.analysis == _choose(game, 902).analysis, "separate streams")
	for key in PersonalityProfiles.PROFILES:
		game.players[seat].personality = PersonalityProfiles.get_profile(key)
		var choice := _choose(game)
		_check(choice.diagnostics.style.name == key and choice.diagnostics.samples == 21, "style budget")
		_check(choice.analysis == first.analysis, "same worlds across styles")
	var shallow := _choose(game, 5, 20, 0)
	_check(shallow.action_type == "fold" and shallow.analysis.reason == "depth_budget", "depth guard")
	var free := Cases.position(4, "turn")
	var expired := _choose(free, 5, 20, 1, 0)
	_check(expired.action_type == "check" and expired.diagnostics.stop_reason == "time_budget", "timeout")
	_check(_choose(free).action_type != "fold", "free postflop option")
	_check(_choose(game, 5, 0).diagnostics.fallback_strategy == "check_fold", "no samples")

func _short_call() -> void:
	var game := Cases.position(3, "turn")
	for i in 3:
		_check(game.apply_action("check"), "river")
	game.community_cards = [CardUtil.make_card(10, "S"), CardUtil.make_card(11, "S"),
		CardUtil.make_card(12, "S"), CardUtil.make_card(4, "C"), CardUtil.make_card(5, "H")]
	game.players[0].hole_cards = [CardUtil.make_card(13, "S"), CardUtil.make_card(14, "S")]
	game.players[1].hole_cards = StartingHandTable.class_combos("99")[0]
	game.players[2].hole_cards = StartingHandTable.class_combos("88")[0]
	game.players[0].stack = 50
	_check(game.apply_action("raise", 200) and game.apply_action("call"), "build side pot")
	var result := _choose(game)
	_check(result.action_type == "call", "short royal flush calls")
	var options: Array = result.analysis.action_ev.candidates
	_check(options.size() == 2 and options[1].ev == 160.0, "only 3 x 70 minus 50 eligible")
	_check(game.apply_action(result.action_type, result.amount), "apply short call")
	_check(game.side_pots.size() == 2 and game.players[0].stack == 210, "real settlement agrees")

func _batches() -> void:
	var game := Cases.position(2, "flop")
	var seat := game.current_player_index
	var visible := AiTurnWorker.make_snapshot(game, seat)
	var spec := {"time_ms": -1, "stats": {}, "max_samples": 200, "max_depth": 1,
		"sample_seed": 913, "action_seed": 70}
	var stop := OneBatch.new(visible.get_legal_actions(seat), spec, null)
	Policy.new().decide(visible, seat, stop)
	var first := _choose(game, 70, 20)
	_check(stop.checkpoints == 1 and stop.accepted.analysis == first.analysis, "stop at checkpoint")
	spec.time_ms = 60000
	var prefix := OneBatch.new(visible.get_legal_actions(seat), spec, null)
	Policy.new().decide(visible, seat, prefix)
	_check(prefix.checkpoints == 1 and prefix.accepted.analysis.action_ev.world_count == 4,
		"early timed checkpoint")
	for n in [1, 4, 5, 20, 21, 200]:
		var fixed := _choose(game, 70, n)
		var timed := _choose(game, 70, n, 1, 60000)
		timed.diagnostics.time_ms = -1
		_check(fixed == timed, "timed prefix leaves both streams and scores intact at %d" % n)
	var combined := _choose(game, 70, 21)
	# Reconstruct the weighted mean through ActionEV's independent range setup.
	var rng := RandomNumberGenerator.new()
	rng.seed = 913
	var style := AiDecision.profile_for_difficulty("medium")
	var full := ActionEV.evaluate(visible, seat, style, {"world_count": 20, "rng": rng})
	var tail := ActionEV.evaluate(visible, seat, style, {"world_count": 1, "rng": rng})
	for i in full.candidates.size():
		var expected: float = (20.0 * full.candidates[i].ev + tail.candidates[i].ev) / 21.0
		var actual: Dictionary = combined.analysis.action_ev.candidates[i]
		_check(is_equal_approx(actual.ev, expected), "same 21 worlds for " + actual.label)

func _style_round_trip() -> void:
	var options := {"opponent_personality": "Rock"}
	for level in ["medium", "simple", "medium"]:
		var game := PokerRound.new()
		game.shuffle_rng.seed = 50
		game.start_new_match(1, level, options, "style")
		options = game.match_config
		_check(options.opponent_personality == "Rock", "remember selection")
		if level == "simple":
			_check(game.players[1].personality.is_empty(), "simple ignores selection")
		else:
			_check(game.apply_action("call"), "reach preset seat")
			_check(_choose(game).diagnostics.style.name == "Rock", "medium restores selection")

func _showdown() -> void:
	for seed_value in range(910, 930):
		var game := PokerRound.new()
		game.shuffle_rng.seed = seed_value
		game.start_new_match(1, "medium", {}, "showdown")
		var streets := {}
		while game.stage != TableState.STAGE_HAND_OVER:
			var seat := game.current_player_index
			var action := "call" if game.get_to_call(seat) > 0 else "check"
			var amount := 0
			if seat == 0:
				streets[game.stage] = true
				var result := _choose(game, seed_value, 20)
				_check(result.diagnostics.fallback_strategy.is_empty(), "no fallback")
				action = result.action_type
				amount = result.amount
			if not game.apply_action(action, amount):
				_check(false, "illegal action")
				return
		if streets.size() == 4 and not game.players[0].hand_result.is_empty():
			_check(game.players[0].stack + game.players[1].stack == 2000, "conservation")
			print("four-street showdown seed=%d" % seed_value)
			return
	_check(false, "no four-street showdown")

func _made_cache() -> void:
	# Three through five matching public suits, including a wheel and
	# straight-flush blockers. Same ranks can have different suit masks.
	for suited in [2, 3, 4, 5]:
		var board := []
		for rank in range(2, 7):
			board.append(CardUtil.make_card(rank, "S" if rank - 2 < suited else "H"))
		var posterior := Policy.DecisionRange.new([], board)
		var unseen := CardUtil.without_known(CardUtil.full_deck(), board)
		for i in unseen.size():
			for j in range(i):
				var combo := [unseen[i], unseen[j]]
				var strength := ActionEV.hand_strength(HandEvaluator.evaluate(combo + board))
				_check(posterior._combo_strength(combo, board) == strength, "made cache preserves ranks")

func _prepared_equity() -> void:
	var hero: Array = StartingHandTable.class_combos("AA")[0]
	var opponents := [StartingHandTable.class_combos("KK")[0], StartingHandTable.class_combos("QQ")[0]]
	var worlds := []
	for ranks in [[2, 4, 6, 8, 9], [2, 4, 6, 8, 13], [5, 6, 7, 8, 9]]:
		var board := []
		for i in ranks.size():
			board.append(CardUtil.make_card(ranks[i], CardUtil.SUITS[2 + i % 2]))
		worlds.append({"board": board, "opponents": opponents})
	var prepared := ActionEV._prepare_worlds(hero, [], worlds, opponents.size())
	_check(Policy._equity(prepared) == MonteCarlo.evaluate_worlds(hero, worlds).equity,
		"reused win, loss and three-way split agree with direct evaluation")
