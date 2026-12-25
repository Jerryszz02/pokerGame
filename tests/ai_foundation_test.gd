extends SceneTree

const Cases := preload("res://tests/fixtures/legacy_ai.gd")
const CALL := {"action_type": "call", "amount": 0, "decision_label": "call"}
const RAISE := {"action_type": "raise", "amount": 60, "decision_label": "raise"}

var failures := 0

# Deliberately mutate every copy. A new job must see the original inputs again.
class Probe:
	var visits := 0

	func decide(game: PokerRound, seat: int, budget: AiStrategyBudget) -> Dictionary:
		visits += 1
		var visible := {
			"players": game.players.duplicate(true), "board": game.community_cards.duplicate(true),
			"history": game.public_action_history.duplicate(true), "deck": game.deck.cards.size(),
			"events": game.event_log.size(), "record": game._completed_record.duplicate(true),
			"stats": budget.stats_by_seat.duplicate(true), "visits": visits,
			"sample": budget.sample_rng.randi(), "action": budget.action_rng.randi()
		}
		var action := "check" if game.get_to_call(seat) == 0 else "call"
		game.players[seat].hole_cards.clear()
		game.community_cards.clear()
		game.public_action_history.clear()
		budget.stats_by_seat.clear()
		return {"action_type": action, "amount": 0, "decision_label": action, "analysis": visible}

class BadRaise:
	func decide(game, _seat, _budget):
		game.min_raise = 1
		return {"action_type": "raise", "amount": 21, "decision_label": "too small"}

class BadType:
	func decide(_game, _seat, _budget):
		return {"action_type": "call", "amount": 0.0, "decision_label": "not integer"}

class BadAction:
	func decide(_game, _seat, _budget):
		return {"action_type": "check", "amount": 0, "decision_label": "illegal"}

class NoChoice:
	func decide(_game, _seat, _budget):
		return {}

class Search:
	func decide(_game, _seat, budget):
		var choice := CALL.duplicate()
		choice.analysis = {"evidence": [1, 2]}
		budget.checkpoint(choice, 2, 1)
		choice.analysis.evidence.clear()
		budget.checkpoint(RAISE, 3, 3)
		return RAISE

class Late:
	func decide(_game, _seat, budget):
		budget.checkpoint(CALL, 1, 1)
		while not budget.should_stop():
			OS.delay_msec(1)
		budget.checkpoint(RAISE, 2, 1)
		return RAISE

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	_legacy()
	_isolation()
	_fallbacks()
	_play_hand()
	await _worker()
	if failures == 0:
		print("AI foundation tests passed.")
	quit(failures)

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _legacy() -> void:
	var matrix := {}
	for row in Cases.EXPECTED:
		var seats: int = row[0]
		var level: String = row[2]
		var game := Cases.position(seats, row[1])
		var seat := game.current_player_index
		var player: Dictionary = game.players[seat]
		player.difficulty = level
		if level != "simple":
			player.personality = PersonalityProfiles.get_profile("Balanced" if seats == 2 else "LooseAggressive")
		var result := AiDecision.decide_offline(game, seat, AiStrategy.legacy(level, row[3]))
		var trace: Dictionary = result.diagnostics
		var expected := RandomNumberGenerator.new()
		expected.seed = row[3]
		for _i in range(row[7]):
			expected.randi()
		var key := str(row.slice(0, 3))
		matrix[key] = true
		_check([result.action_type, result.amount, result.decision_label] == row.slice(4, 7), key + " action/amount/label")
		_check(trace.samples == row[8] and trace.action_rng_state == expected.state, key + " samples/RNG")
		_check(trace.strategy_id == "legacy_" + level and trace.menu_difficulty == "simple", key + " identity")
		_check(trace.fallback_strategy.is_empty() and trace.stop_reason == "complete", key + " unexpected fallback")
		if level == "simple":
			var original := RandomNumberGenerator.new()
			original.seed = row[3]
			var live := AiDecision.decide(AiTurnWorker.make_snapshot(game, seat), seat, original)
			var offline := result.duplicate(true)
			offline.erase("diagnostics")
			_check(live == offline and original.state == expected.state, key + " simple live path")
		_check(game.apply_action(result.action_type, result.amount), key + " illegal legacy action")
	_check(matrix.size() == 32, "missing baseline strata")

func _request(policy: GDScript, samples := 4, depth := 2, ms := -1) -> AiStrategy:
	return AiStrategy.candidate("probe", "1", policy, 123, 456, samples, depth, ms)

func _isolation() -> void:
	var game := Cases.position(4, "river")
	var seat := game.current_player_index
	var deck := game.deck.cards.duplicate(true)
	var shuffle_state := game.shuffle_rng.state
	var stats := {0: {"vpip": {"hits": 1, "opportunities": 2, "secret": game}, "secret": deck,
		"call": {"hits": 4, "opportunities": 3}}, 5: {"call": {"hits": 2, "opportunities": 2}}}
	var request := _request(Probe).with_public_counts(stats)
	stats[0].vpip.hits = 0
	var first := AiDecision.decide_offline(game, seat, request)
	_check(first.analysis.stats == {0: {"vpip": {"hits": 1, "opportunities": 2}}}, "count filtering")
	_check(first.analysis.deck == 0 and first.analysis.record.is_empty() and first.analysis.events == 0, "deck or record leak")
	_check(first.analysis.players[0].hole_cards == [] and first.analysis.players[0].personality == {}, "opponent leak")
	_check(game.players[seat].hole_cards.size() == 2 and game.community_cards.size() == 5, "live cards mutated")
	_check(game.deck.cards == deck and game.shuffle_rng.state == shuffle_state, "deal changed")
	game.deck.cards.reverse()
	game.players[0].hole_cards = deck.slice(0, 2)
	game.players[0].difficulty = "hell"
	game.players[0].personality = {"secret": "private"}
	game.players[0].hand_result = {"rank": 10}
	game.players[0].last_action_note = "private"
	game._completed_record = {"secret": deck}
	game.public_action_history[0].secret = game
	game.public_action_history.back().board_before[0].secret = deck
	game.public_action_history[0].board_before = deck.slice(0, 5)
	var again := AiDecision.decide_offline(game, seat, request)
	_check(first.analysis == again.analysis and again.analysis.visits == 1, "hidden data, cache or stats crossed decisions")
	game.public_action_history[0].erase("secret")
	var varied := AiDecision.decide_offline(game, seat, AiStrategy.candidate("probe", "1", Probe, 999, 456, 4, 2))
	_check(first.analysis.sample != varied.analysis.sample and first.analysis.action == varied.analysis.action, "RNG streams coupled")
	_check(AiDecision.decide_offline(game, 0, request).is_empty(), "non-acting seat may not decide")

func _fallbacks() -> void:
	var game := Cases.position(2, "preflop")
	for policy in [BadRaise, BadAction, BadType, NoChoice, null, Cases]:
		var result := AiDecision.decide_offline(game, 0, _request(policy))
		_check(result.action_type == "fold" and result.diagnostics.fallback_strategy == "check_fold", "bad policy spent chips")
		_check(result.diagnostics.stop_reason in ["invalid_strategy", "invalid_decision", "no_result"], "failure not reported")
	var free := Cases.position(2, "turn")
	var check := AiDecision.decide_offline(free, free.current_player_index, _request(Probe, 0))
	_check(check.action_type == "check" and check.diagnostics.stop_reason == "sample_budget", "free check fallback")
	var empty := AiDecision.decide_offline(game, 0, _request(Probe, 4, 2, 0))
	_check(empty.action_type == "fold" and empty.diagnostics.stop_reason == "time_budget", "time exhausted before first result")
	var token := CoachCancellation.new()
	token.cancel()
	var cancelled := AiDecision.decide_offline(game, 0, _request(Probe), token)
	_check(cancelled.diagnostics.stop_reason == "cancelled" and not cancelled.has("analysis"), "pre-cancel ignored")
	for test in [[_request(Search, 2), "sample_budget"], [_request(Search), "invalid_progress"], [_request(Late, 4, 2, 50), "time_budget"]]:
		var result := AiDecision.decide_offline(game, 0, test[0])
		_check(result.action_type == "call" and result.diagnostics.stop_reason == test[1], "partial batch replaced checkpoint")
		_check(result.diagnostics.samples > 0 and result.diagnostics.depth == 1, "lost checkpoint progress")
		if test[1] != "time_budget":
			_check(result.analysis.evidence == [1, 2], "mutable checkpoint")
	var valid := AiDecision.decide_offline(game, 0, _request(Search, 3, 3))
	_check(valid.action_type == "raise" and valid.amount == 60 and game.apply_action(valid.action_type, valid.amount), "raise-to handling")

func _play_hand() -> void:
	var game := Cases.position(4, "preflop")
	var steps := 0
	while game.current_player_index >= 0 and steps < 32:
		var choice := AiDecision.decide_offline(game, game.current_player_index, _request(Probe))
		_check(game.apply_action(choice.action_type, choice.amount), "candidate action rejected")
		steps += 1
	_check(steps == 16 and game.stage == TableState.STAGE_HAND_OVER, "candidate did not finish full hand")

func _worker() -> void:
	var worker := AiStrategyWorker.new()
	for field in ["current", "generation", "match_id", "hand_number", "stage", "current_player_index", "history", "cancel"]:
		var game := Cases.position(2, "preflop")
		var policy := _request(Late, 3, 3, 1000) if field == "cancel" else _request(Probe)
		_check(worker.start(game, 0, policy, 7) == OK, "worker start")
		_check(worker.start(game, 0, policy, 7) == ERR_BUSY, "overlapping job")
		var generation := 7
		match field:
			"generation": generation += 1
			"match_id": game.match_id = "new"
			"hand_number": game.hand_number += 1
			"stage": game.stage = "turn"
			"current_player_index": game.current_player_index = 1
			"history": game.public_action_history.append({})
			"cancel": worker.cancel()
			"current": game.players[0].hole_cards.clear()
		while not worker.is_ready():
			await process_frame
		var result := worker.take_result(game, generation)
		if field == "current":
			_check(result.analysis.players[0].hole_cards.size() == 2, "worker shared live table")
		else:
			_check(result.is_empty(), "accepted cancelled or stale result " + field)
	worker.finish()
