extends RefCounted
const Arena := preload("res://tools/master/v3/arena.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")

static func start(n: int, bb: int, tag: String) -> PokerRound:
	var g := PokerRound.new()
	g.record_events = false
	g.record_frames = false
	g.capture_decision_context = false
	g.initial_stack = 20 * bb
	g.big_blind = 20
	g.small_blind = 10
	g.match_config = MatchConfig.DEFAULTS.duplicate()
	g.match_config.initial_stack = g.initial_stack
	g.match_config.ai_count = n - 1
	g.shuffle_rng.seed = Arena.seed_for("deal/" + tag)
	g.button_index = Arena.seed_for("button/" + tag) % n
	for s in n:
		g.players.append(g._make_player(s, "Seat", false, "hard", {}))
	g.start_next_hand()
	return g

static func restore(row: Dictionary) -> PokerRound:
	var g := start(row.n, row.bb, row.tag)
	for j in int(row.index):
		var a: Array = row.line[j]
		if not g.apply_action(a[0], int(a[1])):
			return null
	return g

static func expensive(g: PokerRound, a: Dictionary) -> bool:
	var s := g.current_player_index
	var p: Dictionary = g.players[s]
	var cost := mini(p.stack, g.get_to_call(s))
	for other in g.players:
		if cost and other.status == "all_in" and other.current_bet == g.current_bet:
			return true
	if a.action_type == "raise":
		cost = maxi(cost, a.amount - p.current_bet)
	if a.action_type == "all_in":
		cost = p.stack
	return cost >= p.stack or cost >= 20 * g.big_blind or cost >= 1.5 * g.total_pot()

static func sample(arena: Arena, split: String, i: int, stress: bool) -> Dictionary:
	var n := 2 + i % 5
	var bb := 50 if (i / 5) % 2 == 0 else 100
	var tag := "%s/%d" % [split,i]
	var g := start(n, bb, tag)
	var rng := RandomNumberGenerator.new()
	rng.seed = Arena.seed_for("actions/" + tag)
	var line := []
	var eligible := []
	var types := ["prior", "legacy_simple", "legacy_medium"] if i % 12 == 0 else ["prior","legacy_simple"]
	while g.stage != "hand_over":
		var s := g.current_player_index
		var id: String = types[(s + i) % types.size()]
		var a: Dictionary
		if id == "prior":
			var snap := AiTurnWorker.make_snapshot(g, s)
			var opts := Policy.options(snap)
			var weights := Policy.project(opts, Policy.prior(snap, s))
			a = opts.actions[Policy.choose(weights, rng.randf())]
		else:
			a = AiDecision.decide_offline(g, s, arena.request(id, rng.randi(), rng.randi()))
		if not stress or expensive(g, {"action_type":"call"}):
			eligible.append(line.size())
		line.append([a.action_type,a.amount,id])
		if not g.apply_action(a.action_type, a.amount) or line.size() > 500:
			return {}
	if g.players.map(func(p): return p.stack).reduce(Arena.add) != n * bb * 20:
		return {}
	if eligible.is_empty():
		return {"skip":true,"tag":tag}
	var j: int = eligible[Arena.seed_for("point/" + tag) % eligible.size()]
	var row := {"n":n, "bb":bb, "tag":tag, "line":line, "index":j, "stress":stress}
	g = restore(row)
	row.street = g.stage
	row.high = false
	for id in ["hard","master_v2"]:
		var request := arena.request(id, Arena.seed_for("search/" + tag), Arena.seed_for("choice/" + tag))
		var a := AiDecision.decide_offline(g, g.current_player_index, request)
		if a.diagnostics.fallback_strategy != "" or a.decision_label == "master unavailable":
			return {}
		row[id] = {"action_type":a.action_type,"amount":a.amount}
		row.high = row.high or expensive(g, a)
	return row
