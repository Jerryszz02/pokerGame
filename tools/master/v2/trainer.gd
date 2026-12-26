extends RefCounted
## Simultaneous outcome sampling. Policies stay frozen to the end of a hand.
const State := preload("res://scripts/ai/master_v2/state.gd")
const Deal := preload("res://tools/master/v2/deal.gd")
const Table := preload("res://scripts/ai/master/table.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
const CONFIG := "os-1/deal-1/order-1/slots-7/rm08/quarter-passive35/pcg-1"
var deals := RandomNumberGenerator.new()
var sampling := RandomNumberGenerator.new()
var seats: int
var bb: int
var shard: String
var state: Dictionary
var trace: Array

func _init(n: int, depth: int, initial: int) -> void:
	seats = n
	bb = depth
	shard = "%dp-%dbb" % [n, depth]
	deals.seed = initial
	sampling.seed = initial ^ 0x3490ab12
	state = {"config": CONFIG, "seed": initial, "iterations": 0, "updates": 0,
		"entries": {}, "natural": {}, "supplement": {}, "examples": []}

func snapshot() -> Dictionary:
	state.deals = deals.state
	state.sampling = sampling.state
	return state

func save(stem: String) -> bool:
	var slot := int(state.get("slot", 1)) ^ 1
	state.slot = slot
	return Table.write(stem + "." + str(slot), "checkpoint", shard, snapshot()) == OK

func restore(stem: String) -> bool:
	var best := {}
	for slot in 2:
		var data: Dictionary = Table.read(stem + "." + str(slot), "checkpoint", shard).get("data", {})
		if data.get("seed") == state.seed and data.get("config") == CONFIG and data.get("slot") == slot \
				and data.get("iterations", -1) > best.get("iterations", -1):
			best = data
	if best.is_empty():
		return false
	state = best
	deals.state = state.deals
	sampling.state = state.sampling
	return true

static func target(row: Dictionary, slots: Array) -> Array:
	var weights := []
	for slot in slots:
		weights.append(maxf(0.0, row.regret[slot]))
	Policy.normalize(weights)
	for i in weights.size():
		weights[i] = 0.92 * weights[i] + 0.08 / weights.size()
	return weights

static func proposal(p: Array, passive: int) -> Array:
	var q := []
	for i in p.size():
		q.append(p[i] * 0.65 + (0.35 if i == passive else 0.0))
	return q

# Prefix reach excludes chance (dealt from the target) and this action.
# A common baseline cancels from every action advantage in expectation.
static func update(t: Dictionary, payoff: float, suffix: float) -> void:
	var row: Dictionary = t.row
	var mass: float = t.own / t.prefix
	var credit: float = t.others / t.prefix * (payoff * suffix - t.baseline) / t.q[t.index]
	var ev: float = credit * t.p[t.index]
	for i in t.slots.size():
		var slot: int = t.slots[i]
		row.regret[slot] += (credit if i == t.index else 0.0) - ev
		row.sum[slot] += mass * t.p[i]
	row.square += mass * mass
	row.visits += 1

func step() -> bool:
	var game := Deal.start(seats, bb, deals.randi())
	var supplement: bool = state.iterations % 4 == 3
	var counts: Dictionary = state.supplement if supplement else state.natural
	var reach := []
	reach.resize(seats)
	reach.fill(1.0)
	var prefix := 1.0
	var path := 1.0
	trace = []
	var previous := ""
	while game.stage != "hand_over":
		var seat := game.current_player_index
		var desc := State.describe(game, seat)
		var opts := State.options(game)
		if not state.entries.has(desc.key):
			state.entries[desc.key] = {"regret": Table.zeros(), "sum": Table.zeros(),
				"visits": 0, "square": 0.0, "pool": desc.pool}
		var row: Dictionary = state.entries[desc.key]
		var p := target(row, opts.slots)
		var q := proposal(p, opts.slots.find(1)) if supplement else p
		var index := Policy.choose(q, sampling.randf())
		trace.append({"seat": seat, "slots": opts.slots, "row": row, "p": p, "q": q, "index": index,
			"own": reach[seat], "others": path / reach[seat], "prefix": prefix,
			"baseline": -float(game.players[seat].total_bet) / game.big_blind})
		reach[seat] *= p[index]
		path *= p[index]
		prefix *= q[index]
		var move: Dictionary = opts.actions[index]
		if previous != game.stage:
			previous = game.stage
			counts[previous] = counts.get(previous, 0) + 1
		var label := previous + "/" + str(move.action_type)
		counts[label] = counts.get(label, 0) + 1
		if not game.apply_action(move.action_type, move.amount):
			return false
	var balance := 0
	for player in game.players:
		balance += player.stack - game.initial_stack
	if balance != 0 or game.initial_stack != bb * game.big_blind or prefix <= 0:
		return false
	var suffix := 1.0
	for i in range(trace.size() - 1, -1, -1):
		var t: Dictionary = trace[i]
		var payoff := float(game.players[t.seat].stack - game.initial_stack) / game.big_blind
		update(t, payoff, suffix)
		suffix *= t.p[t.index] / t.q[t.index]
		if state.iterations < 4:
			state.examples.append([state.iterations, i, t.p, t.q, t.index, t.own, t.others, t.prefix, suffix])
	state.updates += trace.size()
	state.iterations += 1
	return true
