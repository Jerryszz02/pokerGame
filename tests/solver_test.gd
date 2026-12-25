extends SceneTree

const ActionTree = preload("res://scripts/ai/solver/action_tree.gd")
const Solver = preload("res://scripts/ai/solver/cfr.gd")
const Subgame = preload("res://scripts/ai/solver/subgame.gd")
const Kuhn = preload("res://tests/solver/kuhn.gd")
const Fixture = preload("res://tests/fixtures/legacy_ai.gd")

var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _initialize() -> void:
	test_kuhn()
	test_river()
	print("PASS solver D0/D1" if failures == 0 else "FAILED %d" % failures)
	quit(int(failures > 0))

# Independent recursive evaluation and enumeration of all complete pure plans.
func ev(tree: Dictionary, profile: Dictionary, plan: Dictionary) -> float:
	if tree.has("value"):
		return tree.value
	if tree.has("key") and plan.has(tree.key):
		return ev(tree.children[plan[tree.key]], profile, plan)
	var mass: Array = tree.weights if tree.has("weights") else profile[tree.key]
	var total := 0.0
	var weighted := 0.0
	for i in mass.size():
		total += mass[i]
		weighted += mass[i] * ev(tree.children[i], profile, plan)
	return weighted / total

func collect(tree: Dictionary, seat: int, counts: Dictionary) -> void:
	if tree.get("seat", -1) == seat:
		counts[tree.key] = tree.actions.size()
	for child in tree.get("children", []):
		collect(child, seat, counts)

func brute(tree: Dictionary, profile: Dictionary, seat: int) -> float:
	var counts := {}
	collect(tree, seat, counts)
	var plans := [{}]
	for key in counts:
		var expanded := []
		for plan in plans:
			for i in counts[key]:
				var copy: Dictionary = plan.duplicate()
				copy[key] = i
				expanded.append(copy)
		plans = expanded
	var best := -INF
	for plan in plans:
		best = maxf(best, ev(tree, profile, plan) * (1 if seat == 0 else -1))
	return best

func verify(tree: Dictionary, solver: RefCounted) -> void:
	var profile: Dictionary = solver.policy()
	for probs in profile.values():
		var total := 0.0
		for p in probs:
			check(p >= 0 and p <= 1, "frequency")
			total += p
		check(absf(total - 1.0) < 1e-9, "sum")
	for seat in 2:
		check(absf(brute(tree, profile, seat) - solver.best_response(profile, seat)) < 1e-8, "pure BR %d" % seat)

func test_kuhn() -> void:
	var tree := Kuhn.tree()
	for variant in ["cfr", "plus", "dcfr"]:
		compare_variant(tree, variant)

func compare_variant(tree: Dictionary, variant: String) -> void:
	var before := OS.get_static_memory_usage()
	var solver := Solver.new(tree, variant)
	check(solver.policy().size() == 12, "shared private information")
	check(absf(solver.value(solver.policy()) - 0.125) < 1e-9, "hand-calculated uniform EV")
	var timed := false
	var replay := Solver.new(tree, variant)
	var storage := OS.get_static_memory_usage() - before
	for i in 100:
		replay.step()
	var start := Time.get_ticks_usec()
	for i in 5000:
		solver.step()
		if i == 99:
			check(solver.policy() == replay.policy() and solver.policy(false) == replay.policy(false), "replay")
		if not timed and Time.get_ticks_usec() - start >= 250000:
			timed = true
			print(variant, " 250ms n=", i + 1, " gap=", solver.gap(solver.policy()))
		if i + 1 in [100, 1000, 5000]:
			print(variant, " n=", i + 1, " gap=", solver.gap(solver.policy()),
				" current=", solver.gap(solver.policy(false)), " us=", Time.get_ticks_usec() - start,
				" allocated_delta=", storage)
	verify(tree, solver)
	check(solver.gap(solver.policy()) < 0.01, "Kuhn gap " + variant)
	check(absf(solver.value(solver.policy()) + 1.0 / 18.0) < 0.005, "Kuhn value")

func combo(a: int, b: int, weight: int = 1) -> Dictionary:
	return {"cards": [CardUtil.make_card(a, "S"), CardUtil.make_card(b, "H")], "weight": weight}

func test_river() -> void:
	var game := Fixture.position(2, "turn")
	while game.stage == "turn":
		check(game.apply_action("check"), "turn")
	game.community_cards = [CardUtil.make_card(2, "C"), CardUtil.make_card(4, "D"),
		CardUtil.make_card(7, "C"), CardUtil.make_card(9, "H"), CardUtil.make_card(11, "D")]
	var a := game.current_player_index
	var b := 1 - a
	var ranges := [[combo(14, 14, 2), combo(6, 5)], [combo(13, 13), combo(14, 10)]]
	var world := ActionTree.world(game, {a: ranges[0][0].cards, b: ranges[1][0].cards}, [])
	var key := ActionTree.info_key(world, a)
	var other := ActionTree.world(game, {a: ranges[0][0].cards, b: combo(12, 12).cards}, [])
	check(key == ActionTree.info_key(other, a), "private invariance")
	check(ActionTree.reach([1.0, 0.8], 1, 0.5) == [1.0, 0.4], "reach")
	var moves := ActionTree.actions(world, [1.0, 0.1, 0.5, 80.0])
	check(moves.size() == 4 and moves[1].amount == 20 and moves[2].amount == 40 and moves[3].action_type == "all_in", "clamp and deduplicate")
	check(ActionTree.child(world, {"action_type": "raise", "amount": 19}) == null, "reject underraise")
	var bet := ActionTree.child(world, moves[1])
	var call := ActionTree.child(bet, ActionTree.actions(bet)[1])
	var fold := ActionTree.child(bet, ActionTree.actions(bet)[0])
	check(ActionTree.payoffs(game, call)[a] == 40 and ActionTree.payoffs(game, call)[b] == -40, "call")
	check(ActionTree.payoffs(game, fold)[a] == 20 and ActionTree.payoffs(game, fold)[b] == -20, "refund")
	check(ActionTree.actions(bet, [0.1])[2].amount == 40, "minimum reraise")
	world.players[b].stack = 15
	var jam := ActionTree.child(world, moves.back())
	var short_call := ActionTree.child(jam, ActionTree.actions(jam)[1])
	check(ActionTree.payoffs(world, short_call)[a] == 35 and ActionTree.payoffs(world, short_call)[b] == -35, "uncalled excess")
	var tie := ActionTree.world(game, {a: combo(14, 13).cards, b: combo(13, 14).cards}, [])
	for i in 2:
		tie = ActionTree.child(tie, ActionTree.actions(tie)[0])
	check(ActionTree.payoffs(game, tie) == [0, 0], "split")
	var builder := Subgame.new()
	var tree := builder.build(game, [a, b], ranges, [[]])
	check(tree.weights == [2.0, 1.0, 1.0], "blockers and relative chance")
	for variant in ["cfr", "plus", "dcfr"]:
		var solver := Solver.new(tree, variant)
		for i in 500:
			solver.step()
		verify(tree, solver)
		var gap := solver.gap(solver.policy()) / game.total_pot()
		print("river ", variant, " n=500 single size gap/pot=", gap)
		check(gap < (0.01 if variant == "plus" else 0.05), "river gap " + variant)
	compare_sizes(game, [a, b], ranges)
	check(builder.build(game, [a, b], ranges, [[]], {"max_nodes": 4}).is_empty() and builder.stopped == "node_limit", "atomic limit")

func menus(tree: Dictionary, out: Dictionary) -> void:
	if tree.has("key"):
		out[tree.key] = tree
	for branch in tree.get("children", []):
		menus(branch, out)

func train(game: PokerRound, seats: Array, ranges: Array, sizes: Array) -> Dictionary:
	var tree := Subgame.new().build(game, seats, ranges, [[]], {"sizes": sizes, "raises": 2, "shove": true})
	var solver := Solver.new(tree, "plus")
	for i in 160:
		solver.step()
	var index := {}
	menus(tree, index)
	return {"solver": solver, "profile": solver.policy(), "index": index}

# Zero probability on unavailable bets. After an unseen opposing size, both
# abstractions get the same continuation from the reference profile.
func assess(ref: Dictionary, trial: Dictionary) -> Array:
	var merged: Dictionary = ref.profile.duplicate()
	for key in trial.index:
		var lifted := []
		for move in ref.index[key].actions:
			var i: int = trial.index[key].actions.find(move)
			lifted.append(0.0 if i < 0 else trial.profile[key][i])
		merged[key] = lifted
	var result := [ref.solver.gap(merged)]
	for seat in 2:
		var match_profile: Dictionary = ref.profile.duplicate()
		for key in merged:
			if ref.index[key].seat == seat:
				match_profile[key] = merged[key]
		result.append(ref.solver.value(match_profile) * (1 if seat == 0 else -1))
	return result

func compare_sizes(game: PokerRound, seats: Array, ranges: Array) -> void:
	var ref := train(game, seats, ranges, [0.5, 0.75, 1.0, 1.25, 1.5])
	var start := Time.get_ticks_usec()
	var fixed := assess(ref, train(game, seats, ranges, [0.5, 1.0, 1.5]))
	print("fixed [gap, ev0, ev1] chips=", fixed, " us=", Time.get_ticks_usec() - start)
	start = Time.get_ticks_usec()
	var sizes := [1.0]
	for step in [0.5, 0.25]:
		var best := INF
		var pick := 0.0
		for target in [1.0 - step, 1.0 + step]:
			var score := assess(ref, train(game, seats, ranges, sizes + [target]))
			if score[0] < best:
				pick = target
				best = score[0]
		sizes.append(pick)
	var refined := assess(ref, train(game, seats, ranges, sizes))
	print("refined ", sizes, " [gap, ev0, ev1] chips=", refined, " us=", Time.get_ticks_usec() - start)
	check(fixed[0] >= -1e-8 and refined[0] >= -1e-8, "common tree BR")
