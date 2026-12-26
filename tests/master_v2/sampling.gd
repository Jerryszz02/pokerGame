extends SceneTree
const T := preload("res://tools/master/v2/trainer.gd")
const State := preload("res://scripts/ai/master_v2/state.gd")
const ActionTree := preload("res://scripts/ai/solver/action_tree.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	# Matrix game: A plays left .7, B cannot see A and plays left .2.
	# Enumerate all four outcomes under a different proposal.
	var exact := [0.0, 0.0]
	var mass := [0.0, 0.0]
	var rng := RandomNumberGenerator.new()
	rng.seed = 917
	var sampled := [0.0, 0.0]
	for a in 2:
		for b in 2:
			var weight: float = [0.4, 0.6][a] * [0.6, 0.4][b]
			var rows := matrix(a, b)
			for i in 2:
				exact[i] += weight * rows[i].regret[0]
				mass[i] += weight * (rows[i].sum[0] + rows[i].sum[1])
	for i in 32768:
		var rows := matrix(int(rng.randf() >= 0.4), int(rng.randf() >= 0.6))
		for j in 2:
			sampled[j] += rows[j].regret[0] / 32768.0
	# Payoff matrix [[3,-1],[-2,2]], B receives its negative.
	# A advantage = .3 * (.2*5 - .8*3), B = .8 * (-.7*4 + .3*4).
	print("Matrix exact=", exact, " sample=", sampled, " own mass=", mass)
	for i in 2:
		var wanted: float = [-0.42, -1.28][i]
		check(absf(exact[i] - wanted) < 1e-10 and absf(sampled[i] - wanted) < 0.08, "matrix")
		check(is_equal_approx(mass[i], 1.0 + i), "own average")
	river()
	restart()
	if failures == 0:
		print("PASS outcome sampling, hidden cards, exact restart and torn writes")
	quit(int(failures > 0))

func matrix(a: int, b: int) -> Array:
	var rows := []
	var payoff: float = [[3, -1], [-2, 2]][a][b]
	var p := [[0.7, 0.3], [0.2, 0.8]]
	var q := [[0.4, 0.6], [0.6, 0.4]]
	for seat in 2:
		var row := {"sum": [0.0, 0.0], "regret": [0.0, 0.0], "visits": 0, "square": 0.0}
		var t := {"row": row, "slots": [0, 1], "p": p[seat], "q": q[seat], "index": [a, b][seat],
			"prefix": q[0][a] if seat else 1.0, "others": p[0][a] if seat else 1.0,
			"own": 1.0, "baseline": -0.25}
		T.update(t, -payoff if seat else payoff, 1.0 if seat else p[1][b] / q[1][b])
		check(absf(row.regret[0] * t.p[0] + row.regret[1] * t.p[1]) < 1e-9, "centered")
		rows.append(row)
	return rows

func river() -> void:
	var game := T.Deal.start(2, 50, 10)
	check(game.apply_action("raise", 980), "river raise")
	while game.stage != "river":
		if not game.apply_action("call" if game.get_to_call(game.current_player_index) else "check"):
			check(false, "setup")
			return
	var seat := game.current_player_index
	var visible := AiTurnWorker.make_snapshot(game, seat)
	check(State.describe(game, seat) == State.describe(visible, seat), "private state")
	var paths := []
	enumerate(game, game, 1 - seat, 1.0, 1.0, paths)
	var exact := 0.0
	var estimate := 0.0
	var mass := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 29873
	for path in paths:
		exact += path[0] * path[2]
		mass += path[1]
	for i in 8192:
		var draw := rng.randf()
		for path in paths:
			draw -= path[1]
			if draw <= 0:
				estimate += path[2] * path[0] / path[1] / 8192.0
				break
	print("River paths=", paths, " exact=", exact, " sampled=", estimate)
	check(is_equal_approx(mass, 1.0) and is_equal_approx(exact, 44.375) and absf(estimate - exact) < 2, "river")

func enumerate(root: PokerRound, game: PokerRound, hero: int, p: float, q: float, paths: Array) -> void:
	if game.stage == "hand_over":
		var net := ActionTree.payoffs(root, game)
		check(net[0] + net[1] == 0, "balance")
		paths.append([p, q, float(net[hero]) / root.big_blind])
		return
	var opts := State.options(game)
	check(opts == {"actions": Policy.options(game).actions, "slots": Policy.options(game).slots}, "slots")
	var target := [0.9, 0.1] if game == root else [0.5, 0.5]
	var proposal := T.proposal(target, opts.slots.find(1))
	for i in 2:
		enumerate(root, ActionTree.child(game, opts.actions[i]), hero, p * target[i], q * proposal[i], paths)

func restart() -> void:
	var path := "user://os-%d" % OS.get_process_id()
	var one := T.new(4, 50, 11)
	for i in 128:
		check(one.step(), "step")
		if i == 63 or i == 95:
			check(one.save(path), "save")
	check(not T.new(4, 50, 12).restore(path), "wrong seed")
	FileAccess.open(path + ".1", FileAccess.WRITE).store_8(1)
	var two := T.new(4, 50, 11)
	check(two.restore(path) and two.state.iterations == 64, "older complete checkpoint")
	for i in 64:
		check(two.step(), "resume")
	one.state.slot = two.state.slot
	check(one.snapshot() == two.snapshot(), "restored states")
	for slot in 2:
		DirAccess.remove_absolute(path + "." + str(slot))
