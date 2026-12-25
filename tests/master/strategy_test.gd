extends SceneTree

const Master := preload("res://scripts/ai/master/strategy.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
const Buckets := preload("res://scripts/ai/master/buckets.gd")
const Table := preload("res://scripts/ai/master/table.gd")
const Search := preload("res://scripts/ai/master/search.gd")
const ActionTree := preload("res://scripts/ai/solver/action_tree.gd")

class Pure extends Master:
	func _init() -> void:
		mode = "table"

class Dynamic extends Master:
	func _init() -> void:
		mode = "dynamic"

class Missing extends Master:
	func _init() -> void:
		directory = "user://absent-master"

## Deterministically interrupt a batch instead of racing a wall-clock timer.
class Interrupted extends AiStrategyBudget:
	var after := 1
	var polls := 0

	func should_stop() -> bool:
		if _samples >= after:
			polls += 1
			if polls >= 4:
				_reason = "time_budget"
				return true
		return super.should_stop()

var failures := 0

func _initialize() -> void:
	var game := PokerRound.new()
	game.shuffle_rng.seed = 1
	game.start_new_match(1, "simple", {"small_blind": 5, "big_blind": 10})
	var first := _pick(game, Pure)
	_check(first.analysis.hit and first.diagnostics.samples == 0, "table only")
	_check(_pick(game, Missing).diagnostics.fallback_strategy == "check_fold", "no shard")
	_check(_pick(game, Master, 0).diagnostics.stop_reason == "sample_budget", "zero work")
	_check(_pick(game, Master, 4, 0).diagnostics.stop_reason == "time_budget", "zero time")
	_check(game.apply_action("raise", 31), "off-tree")
	var choice := _pick(game, Master)
	_check(choice.analysis.worlds == 3 and choice.analysis.trigger == "off_tree", "search completed")
	_check(choice.diagnostics.depth <= 4 and choice.diagnostics.samples == 4, "limits")
	_check(_pick(game, Dynamic).analysis.dynamic, "dynamic size")
	_check(_pick(game, Master, 1).analysis.worlds == 0, "insufficient search budget")
	_checkdown()
	_interruption(game)
	_secondary(game)
	var other := 1 - game.current_player_index
	game.players[other].hole_cards = []
	game.players[other].personality = {"aggression": 1.0}
	game.deck.cards = []
	game.public_action_history[0]["hand_result"] = {"winner": 1}
	var replay := _pick(game, Master)
	for item in [choice, replay]:
		item.diagnostics.erase("elapsed_us")
	_check(replay == choice and game.current_bet == 31, "private data irrelevant")
	_check(game.apply_action("fold"), "finish")
	for seats in range(2, 7):
		for bb in [50, 100]:
			_play(seats, bb)
	if failures == 0:
		print("PASS master shards, privacy, budget, legal actions and full 2-6 seat play")
	quit(int(failures > 0))

func _play(seats: int, bb: int) -> void:
	var game := PokerRound.new()
	game.shuffle_rng.seed = 101 + seats
	game.start_new_match(seats - 1, "simple", {"big_blind": 10 if bb == 100 else 20,
		"small_blind": 5 if bb == 100 else 10})
	var shard := Buckets.shard(game, 0)
	var stem := "res://tests/fixtures/master/" + shard
	if not FileAccess.file_exists(stem + ".json"):
		_check(false, "missing manifest " + shard)
		return
	var metadata: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(stem + ".json"))
	_check(FileAccess.get_sha256(stem + ".bin") == metadata.sha256, "verified " + shard)
	var file := Table.read(stem + ".bin", "runtime", shard)
	_check(file.data.size() == metadata.rows and file.raw_bytes <= Table.LIMIT, "size " + shard)
	for key in file.data:
		_check(not Table.lookup(file.data, {key: 1.0}).is_empty(), "valid probabilities")
	for i in 100:
		if game.stage == "hand_over":
			var chips := 0
			for p in game.players:
				chips += p.stack
			_check(chips == 1000 * seats, "conservation")
			return
		var opts := Policy.options(game)
		_check(opts.actions == ActionTree.actions(game, Buckets.FRACTIONS), "D action order")
		var result := _pick(game, Master, 2)
		if not game.apply_action(result.action_type, result.amount):
			_check(false, "illegal")
			return
	_check(false, "nonterminal")

func _pick(game: PokerRound, script: GDScript, samples: int = 4, ms: int = -1) -> Dictionary:
	var request := AiStrategy.candidate("master", "e1", script, 971, 991, samples, 4, ms)
	return AiDecision.decide_offline(game, game.current_player_index, request)

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _interruption(game: PokerRound) -> void:
	var seat := game.current_player_index
	for after in [1, 2]:
		var spec := {"time_ms": -1, "stats": {}, "max_samples": 4, "max_depth": 4,
			"sample_seed": 971, "action_seed": 991}
		var budget := Interrupted.new(game.get_legal_actions(seat), spec, null)
		budget.after = after
		Master.new().decide(AiTurnWorker.make_snapshot(game, seat), seat, budget)
		var expected := _pick(game, Master, after)
		_check(budget._reason == "time_budget" and budget._samples == after, "partial batch discarded")
		_check(budget._last.analysis.worlds == after - 1, "only complete worlds")
		_check(budget._last.action_type == expected.action_type and budget._last.amount == expected.amount,
			"previous result survives")

func _secondary(game: PokerRound) -> void:
	var seat := game.current_player_index
	var desc := Buckets.describe(game, seat)
	var rows := {Buckets.pool_key(desc.key): PackedByteArray([0, 255, 0, 0, 0, 0, 0])}
	var pooled := Policy.resolve(game, seat, rows, desc)
	var prior := Policy.resolve(game, seat, {}, desc)
	_check(Policy.resolve(game, seat, rows, desc, false) == prior, "pool can be disabled")
	_check(pooled.source == "pool" and prior.source == "prior", "pool vs prior")
	_check(pooled.weights[1] > prior.weights[1], "pool informs policy")

func _checkdown() -> void:
	var game := PokerRound.new()
	game.shuffle_rng.seed = 118
	for stack in [300, 500, 900, 100]:
		game.initial_stack = stack
		game.players.append(game._make_player(game.players.size(), "seat", false, "simple", {}))
	game.start_next_hand()
	_check(game.apply_action("all_in"), "first all-in")
	_check(game.apply_action("all_in"), "second all-in")
	var seat := game.current_player_index
	var snapshot := AiTurnWorker.make_snapshot(game, seat)
	var spec := {"time_ms": -1, "stats": {}, "max_samples": 10, "max_depth": 1,
		"sample_seed": 219, "action_seed": 99}
	var budget := AiStrategyBudget.new(game.get_legal_actions(seat), spec, null)
	var rng := RandomNumberGenerator.new()
	rng.seed = spec.sample_seed
	var root := Search.sample(snapshot, seat, rng)
	var actions: Array = Policy.options(game).actions
	var search := Search.new()
	var values := search.batch(snapshot, seat, actions, {}, budget)
	_check(seat == 1 and search.cuts > 0, "depth-limited multiway side pot")
	_check(values.size() == actions.size(), "side pot complete")
	for index in actions.size():
		var leaf := ActionTree.child(root, actions[index])
		while leaf.stage != "hand_over":
			var passive := "call" if leaf.get_to_call(leaf.current_player_index) else "check"
			if not leaf.apply_action(passive):
				_check(false, "independent passive settlement")
				return
		_check(values[index] == leaf.players[seat].stack - 500, "real settlement includes all side pots")
		_check(leaf.players.reduce(func(a, p): return a + p.stack, 0) == 1800, "side pot net zero")
