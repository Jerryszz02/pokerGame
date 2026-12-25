extends SceneTree

const ActionTree := preload("res://scripts/ai/solver/action_tree.gd")
const Buckets := preload("res://scripts/ai/master/buckets.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
const Table := preload("res://scripts/ai/master/table.gd")
const Trainer := preload("res://tools/master/trainer.gd")
var failures := 0

func _initialize() -> void:
	var game := PokerRound.new()
	game.shuffle_rng.seed = 10
	game.start_new_match(1, "simple")
	_check(game.apply_action("raise", 980), "small river tree")
	while game.stage != "river":
		if not game.apply_action("call" if game.get_to_call(game.current_player_index) else "check"):
			_check(false, "river setup")
			quit(1)
			return
	var seat := game.current_player_index
	var copy := AiTurnWorker.make_snapshot(game, seat)
	_check(ActionTree.info_key(game, seat) == ActionTree.info_key(copy, seat), "D visible key")
	_check(Buckets.describe(game, seat) == Buckets.describe(copy, seat), "E visible key")
	var opts := Policy.options(game)
	_check(opts.slots == [1, 6], "all raises collapse to jam")
	var exact := _enumerate(game, game, seat)
	var trainer := Trainer.new(2, 50, 80)
	trainer._root = game
	var sample := 0.0
	for i in 512:
		sample += trainer._walk(game, seat, [1.0, 1.0], 2) / 512.0
		trainer._updates.clear()
	print("Uniform short river EV (BB): enumeration=", exact, " sample=", sample)
	_check(not trainer.failed and absf(exact - sample) < 3.0, "external sampling vs enumeration")
	_check(Trainer.match_regrets({"regret": [-2.0, 1.0, 3.0]}, [0, 1, 2]) == [0.0, 0.25, 0.75], "positive regret")
	var path := "user://master-resume-%d.bin" % OS.get_process_id()
	var one := Trainer.new(2, 50, 555)
	for i in 16:
		_check(one.step(), "training")
	_check(Table.write(path, "checkpoint", one.shard(), one.snapshot()) == OK, "checkpoint")
	_check(not Trainer.new(2, 50, 4).restore(path), "seed mismatch")
	var two := Trainer.new(2, 50, 555)
	_check(two.restore(path), "resume")
	DirAccess.remove_absolute(path)
	for i in 16:
		_check(one.step() and two.step(), "resumed step")
	_check(one.snapshot() == two.snapshot(), "identical regrets, sums, visits and random streams")
	if failures == 0:
		print("PASS master sampling and exact training restart")
	quit(int(failures > 0))

func _enumerate(root: PokerRound, game: PokerRound, seat: int) -> float:
	if game.stage == "hand_over":
		return float(ActionTree.payoffs(root, game)[seat]) / root.big_blind
	var actions := ActionTree.actions(game, Buckets.FRACTIONS)
	var value := 0.0
	for action in actions:
		value += _enumerate(root, ActionTree.child(game, action), seat) / actions.size()
	return value

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
