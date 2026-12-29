extends RefCounted
## A bounded public-range response game, followed by an independent private
## probe. No public regret update conditions on the real hero hand.
const Ranges := preload("res://scripts/ai/master_v2/ranges.gd")
const ActionTree := preload("res://scripts/ai/solver/action_tree.gd")
const Library := preload("res://scripts/ai/master_v2/library.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
const Search := preload("res://scripts/ai/master/search.gd")
const Tail := preload("res://scripts/ai/hell/rollout.gd")

var regrets := {}
var data: Dictionary
var budget: AiStrategyBudget
var depth := 0
var cuts := 0
var passive_tail := false

func _init(library: Dictionary, limits: AiStrategyBudget) -> void:
	data = library
	budget = limits

# At each visited public node every actor samples its own visible policy.
# Preserve support as each local row is shrunk towards the blueprint.
func _reply(game: PokerRound, draw: float, trace: Array, learn: bool) -> Dictionary:
	var seat := game.current_player_index
	var opts := Policy.options(game)
	var row := Library.resolve(game, seat, data)
	var weights := Policy.project(opts, row.weights)
	var key: String = row.desc.key + str(opts.slots)
	if regrets.has(key):
		var positive := []
		for regret in regrets[key]:
			positive.append(maxf(0.0, regret))
		Policy.normalize(positive)
		for i in weights.size():
			weights[i] = lerpf(weights[i], positive[i], 0.25)
	for i in weights.size():
		weights[i] = 0.96 * weights[i] + 0.04 / weights.size()
	var pick := Policy.choose(weights, draw)
	if learn:
		trace.append({"key": key, "actor": seat, "index": pick, "p": weights,
			"stack": game.players[seat].stack})
	return opts.actions[pick]

func _learn(trace: Array, game: PokerRound) -> void:
	var reach := {}
	for t in trace:
		var own: float = reach.get(t.actor, 1.0)
		var p: float = t.p[t.index]
		var value := float(game.players[t.actor].stack - t.stack) / game.big_blind / own
		if not regrets.has(t.key):
			var zeros := []
			zeros.resize(t.p.size())
			zeros.fill(0.0)
			regrets[t.key] = zeros
		for i in t.p.size():
			regrets[t.key][i] += value * ((1.0 / p if t.index == i else 0.0) - 1.0)
		reach[t.actor] = own * p

func _finish(node: PokerRound, draws: Array, model: int, learn: bool, steps: int) -> bool:
	var trace := []
	while node.stage != "hand_over" and steps < budget.max_depth:
		if budget.should_stop():
			return false
		var action := _reply(node, draws[steps], trace, learn)
		if not node.apply_action(action.action_type, action.amount):
			push_error("Invalid local reply")
			return false
		steps += 1
	depth = maxi(depth, steps)
	var pressure := true
	if node.stage != "hand_over":
		cuts += 1
	while node.stage != "hand_over":
		if budget.should_stop():
			return false
		var move := Tail.reply(node, 0 if passive_tail else model, pressure)
		if not node.apply_action(move.action_type, move.amount):
			push_error("Invalid leaf")
			return false
		pressure = pressure and move.action_type != "raise"
	if learn:
		_learn(trace, node)
	return true

func _draws() -> Array:
	var draws := []
	for i in budget.max_depth:
		draws.append(budget.sample_rng.randf())
	return draws

func solve(ranges: Ranges, opts: Dictionary, weights: Array, base: Dictionary, info: Dictionary) -> void:
	var seat := ranges.seat
	var game := ranges.game
	var limit := budget.max_samples - 1
	if info.trigger == "close":
		limit = mini(limit, 12)
	var warmup := maxi(1, limit / 4)
	for i in warmup:
		var public := ranges.sample(budget, true)
		if public == null or not _finish(public, _draws(), i % 3, true, 0):
			return
	info.solver = "range_response"
	info.public_worlds = warmup
	var chosen: int = opts.actions.find({"action_type": base.action_type, "amount": base.amount})
	Search.refine(game, opts.actions, weights)
	var split := (limit - warmup) / 2
	var shortlist := -1
	var scores := []
	scores.resize(opts.actions.size())
	scores.fill(0.0)
	var total := 0.0
	var squares := 0.0
	for i in limit - warmup:
		var root := ranges.sample(budget, false)
		if root == null:
			return
		var draws := _draws()
		var values := []
		for action in opts.actions:
			if budget.should_stop():
				return
			var node := ActionTree.child(root, action)
			if node == null or not _finish(node, draws, i % 3, false, 1):
				return
			var net := ActionTree.payoffs(root, node)
			if net.reduce(func(a, b): return a + b, 0) != 0:
				push_error("Unbalanced local settlement")
				return
			values.append(float(net[seat]) / game.big_blind)
		if i < split:
			for j in scores.size():
				scores[j] += values[j]
			if i == split - 1:
				shortlist = scores.find(scores.max())
			continue
		# Screening draws cannot contribute to the paired confirmation margin.
		var delta: float = values[shortlist] - values[chosen]
		total += delta
		squares += delta * delta
		var n := i - split + 1
		if n < 2:
			continue
		var mean := total / n
		var se := sqrt(maxf(0, squares / n - mean * mean) / (n - 1))
		var threshold := 1.5 if opts.actions[shortlist].action_type == "all_in" else 0.8
		var accept := mean > threshold * se and n >= 3
		if opts.actions[shortlist].action_type == "all_in" and game.players[seat].stack > 2 * game.total_pot():
			# Very small samples can show zero variance if everyone folds.
			accept = accept and n >= 10 and mean > float(game.total_pot()) / game.big_blind
		var result: Dictionary = opts.actions[shortlist if accept else chosen].duplicate()
		info.merge({"review": n, "worlds": i + 1, "cuts": cuts, "ev_bb": mean,
			"se_bb": se, "changed": accept, "public_rows": regrets.size()}, true)
		result.decision_label = "M2 local"
		result.analysis = info
		if not budget.checkpoint(result, warmup + i + 2, depth):
			return
