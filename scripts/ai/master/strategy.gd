extends RefCounted
## Explicit offline candidate. No player registration or shared mutable cache.
const Table := preload("res://scripts/ai/master/table.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
const Buckets := preload("res://scripts/ai/master/buckets.gd")
const Search := preload("res://scripts/ai/master/search.gd")

var mode := "search"
var use_pool := true
var directory := "res://tests/fixtures/master"

func decide(game: PokerRound, seat: int, budget: AiStrategyBudget) -> Dictionary:
	var shard := Buckets.shard(game, seat)
	var file := Table.read(directory.path_join(shard + ".bin"), "runtime", shard)
	if file.has("error"):
		return {"action_type": "fold" if game.get_to_call(seat) else "check", "amount": 0,
			"decision_label": "master unavailable", "analysis": {"reason": file.error, "shard": shard},
			"fallback_strategy": "check_fold"}
	var desc := Buckets.describe(game, seat)
	var row := Policy.resolve(game, seat, file.data, desc, use_pool)
	var hit: bool = row.source == "primary"
	var opts := Policy.options(game)
	var weights := Policy.project(opts, row.weights)
	if mode == "prior":
		weights = Policy.project(opts, Policy.prior(game, seat))
		hit = false
		row.source = "prior"
	var trigger := Search.critical(game, desc, weights)
	var draw := budget.action_rng.randf()
	var info := {"mode": mode, "use_pool": use_pool, "shard": shard, "format": Table.FORMAT,
		"hit": hit, "source": row.source,
		"reason": "" if hit else "primary_miss", "trigger": trigger, "off_tree": desc.off_tree,
		"worlds": 0, "cuts": 0, "dynamic": false}
	var base := _choice(opts.actions, weights, draw, info)
	if mode in ["table", "prior"] or trigger.is_empty() or budget.max_depth < 1 or budget.max_samples < 2:
		return base
	# P0 needs a strictly positive first checkpoint. Reserve one policy sample
	# for the baseline. Further samples are complete paired rollout worlds.
	info["pending_search"] = true
	if hit:
		base.fallback_strategy = "master_table"
		info.reason = "search_interrupted"
	if not budget.checkpoint(base, 1, 0):
		return {}
	var search := Search.new()
	search.use_pool = use_pool
	if mode == "dynamic":
		var count: int = weights.size()
		Search.refine(game, opts.actions, weights)
		info.dynamic = weights.size() > count
	var totals := []
	totals.resize(weights.size())
	totals.fill(0.0)
	var squares := totals.duplicate()
	var passive: int = opts.slots.find(1)
	for n in range(1, budget.max_samples):
		if budget.should_stop():
			break
		var values := search.batch(game, seat, opts.actions, file.data, budget)
		if values.is_empty():
			break
		for i in values.size():
			var delta := float(values[i] - values[passive])
			totals[i] += delta
			squares[i] += delta * delta
		info.worlds = n
		info.cuts = search.cuts
		info.pending_search = false
		if hit:
			info.reason = ""
		var refined := Search.blend(weights, totals, squares, n, game.total_pot())
		var result := _choice(opts.actions, refined, draw, info)
		if not budget.checkpoint(result, n + 1, search.depth):
			break
	return {}

static func _choice(actions: Array, weights: Array, draw: float, info: Dictionary) -> Dictionary:
	var action: Dictionary = actions[Policy.choose(weights, draw)].duplicate()
	action.decision_label = "master search" if info.worlds else "master base"
	action.analysis = info
	if not info.hit:
		action.fallback_strategy = "master_" + str(info.source)
	return action
