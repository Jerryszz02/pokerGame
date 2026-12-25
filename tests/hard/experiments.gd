extends SceneTree
## Independent development probes. No table or strategy is registered in the game.

const Hard := preload("res://scripts/ai/hard/strategy.gd")
const Checks := preload("res://tests/hard/checks.gd")

class Grid:
	extends Hard
	func _init() -> void:
		dynamic_sizes = false

class OneRound:
	extends Grid
	func _init() -> void:
		super()
		multistep = false

class NoDiscount:
	extends Hard
	func _init() -> void:
		discount_risk = false

class NoPassiveLines:
	extends Hard
	func _init() -> void:
		passive_lines = false

class SampleOnly:
	extends Hard
	func _init() -> void:
		enumerate_river = false

class NoReads:
	extends Hard
	func _init() -> void:
		adapt = false

var errors := 0

func _init() -> void:
	trace(Hard)
	if not OS.get_cmdline_user_args().has("--trace-only"):
		trace(NoPassiveLines)
		compare_moves()
		compare_river()
		compare_reads(false)
		compare_reads(true)
	if not errors:
		print("PASS hard experiments")
	quit(int(errors > 0))

func choose(game: PokerRound, policy: GDScript, seed_value: int, samples: int, counts := {}) -> Dictionary:
	var request := AiStrategy.candidate("hard", Hard.VERSION, policy, seed_value, seed_value + 71000, samples, 4)
	var choice := AiDecision.decide_offline(game, game.current_player_index, request.with_public_counts(counts))
	if not choice.diagnostics.fallback_strategy.is_empty() or choice.diagnostics.samples > samples:
		errors += 1
	return choice

func apply(game: PokerRound, move: Dictionary) -> void:
	if not game.apply_action(move.action_type, move.amount):
		errors += 1

func trace(policy: GDScript) -> void:
	var k := 87
	var game := Checks.table([2000, 2000], k)
	var rows := []
	while game.stage != "hand_over" and rows.size() < 100:
		var seed_value := k * 100 + rows.size()
		var move := choose(game, policy, seed_value, 32)
		rows.append({"street": game.stage, "seat": game.current_player_index, "sample_seed": seed_value,
			"action_seed": seed_value + 71000, "action": move.action_type, "amount": move.amount,
			"analysis": move.analysis, "depth": move.diagnostics.depth, "samples": move.diagnostics.samples})
		apply(game, move)
	var full_hand: bool = not game.players[0].hand_result.is_empty() and rows.back().street == "river"
	if policy == NoPassiveLines and not full_hand:
		errors += 1
	if game.stage == "hand_over" and game.players[0].stack + game.players[1].stack == 4000:
		print("TRACE " if policy == Hard else "BASELINE ", JSON.stringify({"deal": k, "decisions": rows, "net": game.players[0].stack - 2000}))
		return
	errors += 1

func compare_moves() -> void:
	var policies := [Hard, Grid, OneRound, NoDiscount, NoPassiveLines]
	var names := ["dynamic", "grid", "single", "undiscounted", "ordinary-only"]
	var elapsed := [0, 0, 0, 0, 0]
	var nets := [0, 0, 0, 0, 0]
	var faced := [0, 0, 0, 0, 0]
	var losses := [0, 0, 0, 0, 0]
	var differences := [0, 0, 0, 0, 0]
	for k in 12:
		var game := Checks.table([4000, 4000], 2200 + k)
		game.apply_action("raise", 80)
		game.apply_action("call")
		if k % 2 == 0:
			game.apply_action("raise", 100)
		var seat := game.current_player_index
		var choices := []
		for i in policies.size():
			var choice := choose(game, policies[i], k + 700, 32)
			elapsed[i] += choice.diagnostics.elapsed_us
			choices.append(choice)
			var base := 1 if i == 2 else 0
			if i > 0 and (choice.action_type != choices[base].action_type or choice.amount != choices[base].amount):
				differences[i] += 1
		# Fresh common holdout worlds. Re-evaluate the selected moves only,
		# all with the same multistep response model and no sizing search.
		var snapshot := AiTurnWorker.make_snapshot(game, seat)
		var budget := Checks.budget_for(snapshot)
		budget.sample_rng.seed = k + 4400
		var reads := {1 - seat: Hard.Model.tendencies({})}
		var ranges := Hard.Model.build_ranges(snapshot, seat, reads.keys(), reads, budget)
		var worlds := MonteCarlo.sample_worlds(snapshot.players[seat].hole_cards, snapshot.community_cards,
			ranges, 64, budget.sample_rng)
		if worlds.size() != 64:
			errors += 1
		for world in worlds:
			world.features = {}
			world.ranks = {}
			world.draws = []
			for j in 8:
				world.draws.append(budget.sample_rng.randf())
			for i in policies.size():
				var result := Hard.Rollout.new().score(snapshot, reads.keys(), world, choices[i], reads, budget, true)
				nets[i] += result.net
				if result.reraised:
					faced[i] += 1
					losses[i] += mini(0, result.net)
	for i in policies.size():
		print(names[i], " 12 spots, changed vs ", "grid" if i == 2 else "dynamic", "=", differences[i], " us/decision=", elapsed[i] / 12.0,
			" holdout chips/world=", nets[i] / 768.0, " reraises faced=", faced[i], " gross loss there=", losses[i])

func compare_river() -> void:
	for k in [319, 320, 326, 337, 356, 366]:
		var game := Checks.facing_river(k)
		var exact := choose(game, Hard, k + 3000, 990)
		var sampled := choose(game, SampleOnly, k + 3000, 990)
		var a: Dictionary = exact.analysis.candidates[1]
		var b: Dictionary = sampled.analysis.candidates[1]
		if not exact.analysis.enumerated or sampled.analysis.enumerated or a.se != 0 or b.se <= 0:
			errors += 1
		print("river ", k, " exact=", a.ev, " ", exact.action_type, " us=", exact.diagnostics.elapsed_us,
			" sample=", b.ev, " +/- ", b.se, " ", sampled.action_type, " us=", sampled.diagnostics.elapsed_us)

func compare_reads(switch_style: bool) -> void:
	# A scripted public-history fixture. Only the two price metrics exercised
	# by this opponent are counted, once at hand end, with fresh counts per table.
	for policy in [NoReads, Hard]:
		var net := [0, 0]
		var recovered := []
		for rotation in 2:
			var game := Checks.table([20000, 20000], 7500)
			var villain := 1 - rotation
			var stats := {"call": {"hits": 0, "opportunities": 0}, "fold_to_raise": {"hits": 0, "opportunities": 0}}
			var first_negative := -1
			for k in 36:
				if game.match_over:
					errors += 1
					break
				if k:
					game.start_next_hand()
				var start: int = game.players[rotation].stack
				var turn := 0
				while game.stage != "hand_over" and turn < 100:
					if game.current_player_index == rotation:
						apply(game, choose(game, policy, 8000 + k * 100 + turn, 12, {villain: stats}))
					else:
						var limit := 1 if k < 12 or not switch_style else 40
						var fold_now := game.current_bet > limit * game.big_blind
						var move := "check" if not game.get_to_call(villain) else ("fold" if fold_now else "call")
						apply(game, {"action_type": move, "amount": 0})
					turn += 1
				if game.stage != "hand_over":
					errors += 1
					break
				for obs in game.public_action_history:
					if obs.actor == villain and obs.to_call_before > 0:
						stats.call.opportunities += 1
						stats.call.hits += int(obs.action == "call")
						if obs.bet_before > game.big_blind and obs.street == "preflop":
							stats.fold_to_raise.opportunities += 1
							stats.fold_to_raise.hits += int(obs.action == "fold")
				net[int(k >= 12)] += game.players[rotation].stack - start
				if k >= 12 and first_negative == -1 and Hard.Model.tendencies(stats).pressure < 0:
					first_negative = k - 11
			recovered.append(first_negative)
		print("switch=", switch_style, " reads=", policy == Hard, " chips first 24/next 48 hands=", net, " pressure turned negative after=", recovered)
