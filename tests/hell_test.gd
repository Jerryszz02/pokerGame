extends SceneTree
const Hell = preload("res://scripts/ai/hell/strategy.gd")
const ActionTree = preload("res://scripts/ai/solver/action_tree.gd")
const Solver = preload("res://scripts/ai/solver/cfr.gd")
const Subgame = preload("res://scripts/ai/solver/subgame.gd")
const Fixture = preload("res://tests/fixtures/legacy_ai.gd")
const Preflop = preload("res://scripts/ai/hell/preflop.gd")
const Rollout = preload("res://scripts/ai/hell/rollout.gd")
const HeadsUp = preload("res://scripts/ai/hell/heads_up.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _initialize() -> void:
	test_future()
	test_side_pot()
	test_table()
	test_prices()
	test_unsupported_jam()
	test_multiway_reply()
	for seats in [2, 4]:
		for street in ["preflop", "flop", "turn", "river"]:
			test_decision(seats, street)
	for seats in range(2, 7):
		play(seats)
	test_limits()
	print("PASS hell D2/D3" if failures == 0 else "FAILED %d" % failures)
	quit(int(failures > 0))

func decide(game: PokerRound, samples := 27, depth := 4, ms := -1) -> Dictionary:
	var request := AiStrategy.candidate("hell", Hell.VERSION, Hell, 821, 991, samples, depth, ms)
	return AiDecision.decide_offline(game, game.current_player_index, request)

func test_decision(seats: int, street: String) -> void:
	var game := Fixture.position(seats, street)
	var seat := game.current_player_index
	var result := decide(game)
	var diag: Dictionary = result.diagnostics
	var data: Dictionary = result.analysis
	print(seats, "p ", street, " ", data.get("mode"), " worlds=", diag.samples, " depth=", diag.depth,
		" us=", diag.elapsed_us, " cut=", data.get("cutoff_rate", 0), " fallback=", diag.fallback_strategy)
	var expected := "table" if street == "preflop" else ("range_cfr_plus" if seats == 2 else "paired_rollout")
	check(data.get("mode") == expected and diag.fallback_strategy.is_empty(), "mode")
	check(diag.samples <= 27 and diag.depth <= 4 and diag.stop_reason in ["complete", "sample_budget"], "budget")
	var sum := 0.0
	for probability in data.frequencies:
		check(probability >= 0, "positive")
		sum += probability
	check(absf(sum - 1.0) < 1e-8, "normalized")
	for i in seats:
		if seat != i:
			game.players[i].hole_cards = []
			game.players[i].personality = {"name": "Rock"}
			game.players[i].hand_result = {"rank_value": 8}
	game.deck.cards = []
	var again := decide(game)
	result.diagnostics.erase("elapsed_us")
	again.diagnostics.erase("elapsed_us")
	check(again == result, "no hidden data")
	if seats == 2:
		var rng := RandomNumberGenerator.new()
		rng.seed = 3
		var before := HeadsUp.draw_public(game, [seat, 1 - seat], rng, 2)
		game.players[seat].hole_cards = []
		rng.seed = 3
		check(before == HeadsUp.draw_public(game, [seat, 1 - seat], rng, 2), "reference independent of actual hero hand")

class FirstBatchBudget:
	extends AiStrategyBudget
	var saved := {}
	func checkpoint(choice: Dictionary, samples: int, depth: int) -> bool:
		if not super.checkpoint(choice, samples, depth):
			return false
		saved = choice
		_reason = "time_budget"
		return true

func test_limits() -> void:
	var game := Fixture.position(2, "river")
	for result in [decide(game, 0), decide(game, 27, 4, 0), decide(game, 27, 0)]:
		check(result.diagnostics.fallback_strategy == "check_fold" and result.action_type == "fold", "no budget")
	var small := decide(game, 3, 1)
	check(small.diagnostics.fallback_strategy == "hell_rollout" and small.diagnostics.samples == 3, "small budget")
	var seat := game.current_player_index
	var early := FirstBatchBudget.new(game.get_legal_actions(seat), {
		"time_ms": -1, "sample_seed": 821, "action_seed": 991,
		"max_samples": 27, "max_depth": 4, "stats": {}}, null)
	Hell.new().decide(AiTurnWorker.make_snapshot(game, seat), seat, early)
	check(early.saved.fallback_strategy == "hell_rollout" and early.saved.analysis.reason == "pending_solve",
		"checkpoint before tree expansion")
	check(early.saved.analysis.actions == ActionTree.actions(game, [0.5]), "same root menu")
	var timed := decide(game, 64, 4, 60)
	print("60ms cap ", timed.diagnostics)
	check(timed.diagnostics.stop_reason in ["complete", "sample_budget", "time_budget"], "time stop")
	if timed.analysis.get("mode") == "range_cfr_plus":
		var replay := decide(game, timed.analysis.batches * 9, 4)
		check(replay.analysis == timed.analysis and replay.action_type == timed.action_type, "last full batch")

func test_table() -> void:
	var game := Fixture.position(2, "preflop")
	check(game.apply_action("raise", 67), "off-grid opening")
	var seat := game.current_player_index
	var row := Preflop.lookup(game, seat)
	check(row.rows == {50: 1.0} and row.price.cost == 47 and row.price.pot == 134 and game.current_bet == 67 and game.total_pot() == 87, "off-grid interpolation")
	check(Preflop.lookup(game, seat, "user://absent.json").is_empty(), "missing table")
	var file := FileAccess.open("user://broken.json", FileAccess.WRITE)
	file.store_string("{}")
	file.close()
	check(Preflop.lookup(game, seat, "user://broken.json").is_empty(), "corrupt table")
	check(game.apply_action("all_in"), "preflop jam")
	var result := decide(game)
	check(result.action_type in ["fold", "call"] and result.analysis.actions.size() == 2, "all-in legal mapping")

func test_prices() -> void:
	for depth in [10, 50, 100, 200]:
		var game := PokerRound.new()
		game.initial_stack = depth * 20
		game.small_blind = 10
		game.big_blind = 20
		game.shuffle_rng.seed = 2512
		for i in 6:
			game.players.append(game._make_player(i, "seat", false, "hell", {}))
		game.start_next_hand()
		var spot := Preflop.lookup(game, game.current_player_index)
		check(spot.rows == {depth: 1.0} and spot.opponents == 5, "effective depth and six seats")
		if depth != 200:
			continue
		# Historical Q9o cold 5-bet. Rescale the price from 5/10 to 10/20.
		for target in [50, 0, 180, 490, 1290]:
			check(game.apply_action("call" if target == 0 else "raise", target), "repeated raise")
		var actor := game.current_player_index
		game.players[actor].hole_cards = [CardUtil.make_card(12, "C"), CardUtil.make_card(9, "D")]
		var weak := Preflop.lookup(game, actor)
		check(weak.raises == 4 and weak.price.cost == 1270, "real cold price")
		game.players[actor].hole_cards = [CardUtil.make_card(14, "H"), CardUtil.make_card(14, "D")]
		var value := Preflop.lookup(game, actor)
		check(value.probs.back() > weak.probs.back() and weak.probs[0] > 0.9, "cold raise strength")
	var short := Fixture.position(2, "preflop")
	check(short.apply_action("all_in"), "covering jam")
	var bb := short.current_player_index
	short.players[bb].stack = 80
	var price := Preflop._price(short, bb)
	check(price.cost == 80 and price.pot == 200, "exclude unmatched chips")

func test_future() -> void:
	var game := Fixture.position(2, "turn")
	game.community_cards = [CardUtil.make_card(2, "C"), CardUtil.make_card(4, "D"),
		CardUtil.make_card(7, "C"), CardUtil.make_card(9, "H")]
	var a := game.current_player_index
	var aces := [CardUtil.make_card(14, "S"), CardUtil.make_card(14, "H")]
	var kings := [CardUtil.make_card(13, "S"), CardUtil.make_card(13, "H")]
	var ranges := [[{"cards": aces, "weight": 1}], [{"cards": kings, "weight": 1}]]
	var runouts := []
	for card in CardUtil.without_known(CardUtil.full_deck(), game.community_cards + aces + kings):
		runouts.append([card])
	var tree := Subgame.new().build(game, [a, 1 - a], ranges, runouts, {"raises": 0})
	var solver := Solver.new(tree, "plus")
	# Only the two remaining kings reverse the showdown, 42 wins and 2 losses.
	check(tree.children.size() == 44 and solver.policy().size() == 90, "future hidden until river")
	check(absf(solver.value(solver.policy()) - 20.0 * 40.0 / 44) < 1e-8, "exact turn expectation")
	check(not solver.step_against(0, {}), "missing opponent policy rejected")

func test_side_pot() -> void:
	var game := Fixture.position(4, "preflop")
	# Short UTG, deeper button, folded small blind, covering big blind.
	var a := game.current_player_index
	var b := (a + 1) % 4
	var sb := game.small_blind_player_index
	var bb := game.big_blind_player_index
	game.players[a].stack = 50
	game.players[b].stack = 120
	var holes := {a: [CardUtil.make_card(14, "S"), CardUtil.make_card(14, "H")],
		b: [CardUtil.make_card(13, "S"), CardUtil.make_card(13, "H")],
		sb: [CardUtil.make_card(12, "S"), CardUtil.make_card(12, "H")],
		bb: [CardUtil.make_card(10, "S"), CardUtil.make_card(10, "H")]}
	var board := [CardUtil.make_card(2, "C"), CardUtil.make_card(4, "D"),
		CardUtil.make_card(7, "C"), CardUtil.make_card(9, "H"), CardUtil.make_card(11, "D")]
	var world := ActionTree.world(game, holes, board)
	for action in ["all_in", "all_in", "fold"]:
		check(world.apply_action(action), "side-pot setup")
	var choice := decide(world, 6)
	check(choice.analysis.mode == "paired_rollout" and choice.action_type in ["call", "fold"], "multiplayer all-in")
	check(world.apply_action("call"), "side pot call")
	var net := ActionTree.payoffs(game, world)
	check(net[a] == 110 and net[b] == 20 and net[sb] == -10 and net[bb] == -120, "side pots, eligibility, dead money")

func play(seats: int) -> void:
	var game := Fixture.position(seats, "preflop")
	var count := 0
	while game.stage != "hand_over" and count < 100:
		var choice := decide(game, 18)
		if not game.apply_action(choice.action_type, choice.amount, choice.decision_label):
			check(false, "illegal candidate action")
			return
		count += 1
	var chips := 0
	for p in game.players:
		chips += p.stack
	check(game.stage == "hand_over" and chips == seats * 1000, "complete %d seats" % seats)
	print("hand ", seats, "p ", count, " decisions")

func test_unsupported_jam() -> void:
	var game := Fixture.position(2, "turn")
	while game.stage == "turn":
		check(game.apply_action("check"), "check to river")
	game.community_cards = [CardUtil.make_card(2, "C"), CardUtil.make_card(4, "D"),
		CardUtil.make_card(7, "C"), CardUtil.make_card(9, "H"), CardUtil.make_card(11, "D")]
	var actor := game.current_player_index
	var seats := [actor, 1 - actor]
	var kings := [CardUtil.make_card(13, "S"), CardUtil.make_card(13, "H")]
	for rank in [8, 14]:
		var hand := [CardUtil.make_card(rank, "S"), CardUtil.make_card(rank, "H")]
		var ranges := [[{"cards": hand, "weight": 1.0}], [{"cards": kings, "weight": 1.0}]]
		var tree := Subgame.new().build(game, seats, ranges, [[]], {"shove": true})
		var root: Dictionary = tree.children[0]
		var jam: Dictionary = root.children.back()
		var probs := [0.0, 0.0, 1.0]
		var before := probs.duplicate()
		var moments := HeadsUp.jam_payoffs(game, seats, tree, {jam.key: [1.0, 0.0]})
		var data := HeadsUp.stress_jam(moments, probs, 0, 0.85)
		check(data.predicted_call == 0.0 and is_equal_approx(data.additional_mix, 0.95), "one sampled fold")
		check((data.stressed_gain > 0.0) == (rank == 14), "value versus unsupported bluff")
		check(probs == (before if rank == 14 else [1.0, 0.0, 0.0]), "preserve value jam and total mass")
		if rank == 8:
			var mixed := [0.2, 0.3, 0.5]
			var keep := HeadsUp.stress_jam(moments, mixed, 0, 0.35)
			check(keep.draw > mixed[0] and keep.draw < 1.0, "retain sampled half-pot bet")
			var facing := [0.2, 0.1, 0.4, 0.3]
			var reassign := HeadsUp.stress_jam(moments, facing, 1, 0.95)
			check(reassign.draw > 0.2 and reassign.draw < 0.6 and is_equal_approx(facing[1], 0.4),
				"unsupported shove returns to call, preserving fold and raise")

func test_multiway_reply() -> void:
	# Three flopped sets. A forced call at the cutoff misses a profitable
	# reraise. Both continuations settle the same private cards and runout.
	var game := Fixture.position(3, "flop")
	var actor := game.current_player_index
	var holes := {}
	for i in 3:
		var rank: int = [14, 13, 7][i]
		holes[(actor + i) % 3] = [CardUtil.make_card(rank, "S"), CardUtil.make_card(rank, "H")]
	game.community_cards = [CardUtil.make_card(14, "C"), CardUtil.make_card(13, "C"), CardUtil.make_card(7, "D")]
	var runout := [CardUtil.make_card(2, "C"), CardUtil.make_card(9, "D")]
	var values := []
	for limit in [0, 3]:
		var world := ActionTree.world(game, holes, runout)
		var result := Rollout.finish(game, world, actor, 2, limit)
		var raises := 0
		for event in world.public_action_history.slice(game.public_action_history.size()):
			raises += int(event.increased_current_bet)
		check(raises == int(limit > 0), "one legal reraise before cutoff")
		check(result.cutoff and result.depth == limit and world.stage == "hand_over", "fixed continuation")
		var net := ActionTree.payoffs(game, world)
		check(net[0] + net[1] + net[2] == 0, "multiway tail conservation")
		values.append(result.value)
	check(values[1] - values[0] == 220, "two callers pay the extra half pot")
