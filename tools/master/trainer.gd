extends RefCounted
## Restricted external-sampling MCCFR. Sample a deal and non-traverser
## actions, branch at the first two traverser decisions, then sample the
## remaining policy to a real terminal. No checkpoint in the middle of a deal.
const Policy := preload("res://scripts/ai/master/policy.gd")
const ActionTree := preload("res://scripts/ai/solver/action_tree.gd")
const Table := preload("res://scripts/ai/master/table.gd")
const Buckets := preload("res://scripts/ai/master/buckets.gd")

const CONFIG := "es-v2:two:6-2-2-2:explore20"
const EXPLORATION := 0.20
var deals := RandomNumberGenerator.new()
var sampling := RandomNumberGenerator.new()
var seats: int
var bb: int
var seed_value: int
var iterations := 0
var terminals := 0
var entries := {}
var failed := false
var _root: PokerRound
var _updates := []

func _init(count: int, depth_bb: int, initial_seed: int) -> void:
	seats = count
	bb = depth_bb
	seed_value = initial_seed
	deals.seed = initial_seed
	sampling.seed = initial_seed ^ 0x51e5f02

func shard() -> String:
	return "%dp-%dbb" % [seats, bb]

func snapshot() -> Dictionary:
	return {"config": CONFIG, "seed": seed_value, "iterations": iterations, "terminals": terminals,
		"deal_state": deals.state, "sample_state": sampling.state, "entries": entries}

func restore(path: String) -> bool:
	var state: Dictionary = Table.read(path, "checkpoint", shard()).get("data", {})
	if state.get("seed") != seed_value or state.get("config") != CONFIG:
		return false
	deals.state = state.deal_state
	sampling.state = state.sample_state
	iterations = state.iterations
	terminals = state.terminals
	entries = state.entries
	return true

func step() -> bool:
	_root = PokerRound.new()
	_root.record_events = false
	_root.record_frames = false
	_root.capture_decision_context = false
	_root.shuffle_rng.seed = deals.randi()
	_root.start_new_match(seats - 1, "simple", starting_config(bb), "master-training")
	# Independent starting subgames, not samples of the preflop reach.
	# Give every traverser the same number of passive and raised starts.
	var orbit := (iterations / seats) % 12
	var street: String = ["preflop", "flop", "turn", "river"][maxi(0, (orbit - 4) / 2)]
	if orbit >= 6 and orbit % 2 == 1:
		if not _root.apply_action("raise", 3 * _root.big_blind):
			return false
	while _root.stage != street:
		if _root.stage == "hand_over" or not _root.apply_action("call" if _root.get_to_call(_root.current_player_index) else "check"):
			return false
	var reach := []
	reach.resize(seats)
	reach.fill(1.0)
	_walk(_root, iterations % seats, reach, 2)
	if failed:
		return false
	for update in _updates:
		var key: String = update.key
		if not entries.has(key):
			entries[key] = {"regret": Table.zeros(), "sum": Table.zeros(), "visits": 0}
		var row: Dictionary = entries[key]
		row.visits += 1
		for i in update.slots.size():
			var slot: int = update.slots[i]
			row.regret[slot] += update.counterfactual * (update.values[i] - update.ev)
			row.sum[slot] += update.reach * update.policy[i]
	_updates.clear()
	iterations += 1
	return true

static func match_regrets(row: Dictionary, slots: Array) -> Array:
	var positive := []
	for slot in slots:
		positive.append(maxf(0.0, row.regret[slot]) if not row.is_empty() else 0.0)
	return Policy.normalize(positive)

static func starting_config(depth: int) -> Dictionary:
	var blind := 100 if depth == 10 else (20 if depth == 50 else 10)
	return {"initial_stack": blind * depth, "small_blind": blind / 2, "big_blind": blind}

static func proposal(policy: Array) -> Array:
	var result := []
	for p in policy:
		result.append(lerpf(p, 1.0 / policy.size(), EXPLORATION))
	return result

# Sampled chance is the target deal distribution. q covers sampled actions
# since this subgame's root. Traverser actions are enumerated, never in q.
func _walk(node: PokerRound, hero: int, reach: Array, remaining: int,
		q: float = 1.0, opponents: float = 1.0) -> float:
	var suffix := 1.0
	while node.stage != TableState.STAGE_HAND_OVER:
		var actor := node.current_player_index
		var key: String = Buckets.describe(node, actor).key
		var opts := Policy.options(node)
		var policy := match_regrets(entries.get(key, {}), opts.slots)
		if actor == hero and remaining > 0:
			var values := []
			var ev := 0.0
			for i in policy.size():
				var child := ActionTree.child(node, opts.actions[i])
				if child == null:
					failed = true
					return 0.0
				var next := ActionTree.reach(reach, actor, policy[i])
				var value := _walk(child, hero, next, remaining - 1, q, opponents)
				values.append(value)
				ev += policy[i] * value
			_updates.append({"key": key, "slots": opts.slots, "policy": policy,
				"reach": reach[hero] / q, "counterfactual": opponents / q, "values": values, "ev": ev})
			return suffix * ev
		# After both branches, all remaining play is on-policy. Otherwise
		# full support lets us estimate own-reach averages even behind a
		# zero-probability opponent action.
		var probs := proposal(policy) if remaining > 0 else policy
		var index := Policy.choose(probs, sampling.randf())
		if remaining > 0:
			q *= probs[index]
			opponents *= policy[index]
			suffix *= policy[index] / probs[index]
		var action: Dictionary = opts.actions[index]
		if node == _root:
			node = ActionTree.child(node, action)
			if node == null:
				failed = true
				return 0.0
		elif not node.apply_action(action.action_type, action.amount):
			failed = true
			return 0.0
	var net := ActionTree.payoffs(_root, node)
	if net.size() != seats or net.reduce(func(a, b): return a + b, 0) != 0:
		failed = true
		return 0.0
	terminals += 1
	return suffix * float(net[hero]) / _root.big_blind
