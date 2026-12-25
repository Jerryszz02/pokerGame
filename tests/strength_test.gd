extends SceneTree

const Table := preload("res://tests/strength/table.gd")

class Observer:
	extends RefCounted
	func decide(game: PokerRound, seat: int, budget: AiStrategyBudget) -> Dictionary:
		if not game.deck.cards.is_empty() or game.players[1 - seat].hole_cards.size() != 0:
			return {"action_type": "bad"}
		if game.hand_number == 1:
			if not budget.stats_by_seat.is_empty():
				return {"action_type": "bad"}
		elif game.hand_number == 2 and budget.stats_by_seat[seat].vpip.opportunities != 1:
			return {"action_type": "bad"}
		return {"action_type": "fold", "amount": 0, "decision_label": "Observed"}

var failures := 0

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func fixture(stacks: Array) -> PokerRound:
	var game := PokerRound.new()
	game.shuffle_rng.seed = 314
	game.small_blind = 5
	game.big_blind = 10
	for stack in stacks:
		game.initial_stack = stack
		game.players.append(game._make_player(game.players.size(), "seat", false, "simple", {}))
	game.start_next_hand()
	return game

func settlement() -> void:
	var game := fixture([100, 20])
	# The board plays. Both players win 20, the uncalled 80 returns separately.
	var board := []
	for rank in range(10, 15):
		board.append(CardUtil.make_card(rank, "S"))
	var rest := CardUtil.without_known(CardUtil.full_deck(), board)
	for p in game.players:
		p.hole_cards = [rest.pop_back(), rest.pop_back()]
	game.deck.cards = rest + board
	expect(game.apply_action("all_in"), "shove")
	expect(game.apply_action("call"), "short call")
	expect(game.stage == "hand_over" and Table.valid_deck(game), "complete unique deal")
	expect(game.side_pots.size() == 1 and game.side_pots[0].amount == 40, "matched pot")
	expect(game.side_pots[0].winner_indices.size() == 2, "split")
	expect(game.players[0].stack == 100 and game.players[1].stack == 20, "split stacks")
	expect(game.completed_hand_record().refunds == [{"player_index": 0, "amount": 80}], "refund")
	var short := fixture([100, 4])
	expect(short.stage == "hand_over" and short.side_pots[0].amount == 8, "short blind")
	expect(short.completed_hand_record().refunds == [{"player_index": 0, "amount": 1}], "blind refund")
	var nested := fixture([25, 50, 100])
	for action in ["all_in", "all_in", "call"]:
		expect(nested.apply_action(action), "side pot action")
	expect(nested.side_pots.size() == 2 and nested.side_pots[0].amount == 75
		and nested.side_pots[1].amount == 50, "nested payouts")
	nested.deck.cards[0] = nested.deck.cards[1]
	expect(not Table.valid_deck(nested), "duplicate rejected")

func public_counts() -> void:
	var game := fixture([500, 500])
	var rows := []
	for move in [["raise", 30], ["raise", 70], ["call", 0], ["raise", 100], ["fold", 0]]:
		var legal := game.get_legal_actions(game.current_player_index)
		expect(game.apply_action(move[0], move[1]), "public move")
		var row: Dictionary = game.public_action_history.back().duplicate()
		row.legal = legal
		rows.append(row)
	var counts := {}
	Table.observe(counts, rows)
	expect(counts[0].vpip == {"hits": 1, "opportunities": 1}, "one VPIP opportunity")
	expect(counts[0].call == {"hits": 1, "opportunities": 3}, "calls")
	expect(counts[1].reraise == {"hits": 1, "opportunities": 1}, "reraise")
	expect(counts[0].fold_to_raise == {"hits": 0, "opportunities": 1}, "flop bet is not a raise")
	expect(counts[1].continuation_bet == {"hits": 1, "opportunities": 1}, "continuation bet")
	var table := Table.new()
	table.policies.observer = Observer
	table.configure({"mode": "match", "hero_style": "Balanced", "samples": 1, "depth": 1,
		"versions": {"observer": "1", "caller": "1"}, "time_ms": -1, "counts": true, "budgets": {}})
	var job := {"seats": 2, "stack": 100, "sb": 5, "bb": 10, "deal": "4", "style_seed": "5",
		"pool": ["caller"], "style": "Balanced", "stream": "test"}
	for r in 2:
		var result := table.play(job, "observer", r)
		expect(table.error.is_empty() and result.hands.size() > 2, "previous hands only, reset per table")

func _initialize() -> void:
	settlement()
	public_counts()
	if failures == 0:
		print("PASS strength settlement, deck integrity and public counts")
	quit(int(failures > 0))
