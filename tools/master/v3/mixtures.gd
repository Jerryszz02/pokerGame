extends SceneTree
## Recover conditional action probabilities with the public search seed fixed.
## Verify the realized action against the frozen trace before scoring any mix.
const Bank := preload("res://tools/master/v3/bank.gd")
const Arena := Bank.Arena
const M2 := Arena.M2
const Reference := preload("res://tools/master/v3/reference.gd")
const Search := preload("res://scripts/ai/master_v3/search.gd")
var arena := Arena.new()

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var points := FileAccess.get_file_as_string(job.bank).split("\n",false)
	var reference := FileAccess.get_file_as_string(job.reference).split("\n",false)
	var file := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(job.begin,job.end):
		var point: Dictionary = JSON.parse_string(points[i])
		var row: Dictionary = JSON.parse_string(reference[i])
		var g := Bank.restore(point)
		var snap := AiTurnWorker.make_snapshot(g,g.current_player_index)
		var result := audit(snap,row)
		if result.is_empty():
			printerr("ERROR: mixture ",point.tag)
			quit(1)
			return
		file.store_line(JSON.stringify(result,"",true,true))
	print("PASS probability audit")
	quit()

func m2(g: PokerRound, sample_seed: int) -> Array:
	var s := g.current_player_index
	var data := M2.Library.read(M2.Library.DEFAULT,M2.State.shard(g,s))
	var row := M2.Library.resolve(g,s,data)
	var opts := Bank.Policy.options(g)
	var weights := Bank.Policy.project(opts,row.weights)
	if M2.Rollout.Search.critical(g,row.desc,weights).is_empty():
		return [opts.actions,weights]
	var budget := AiStrategyBudget.new(g.get_legal_actions(s),{"time_ms":-1,"stats":{},
		"max_samples":13,"max_depth":4,"sample_seed":sample_seed,"action_seed":0},null)
	var sum := []
	sum.resize(weights.size())
	sum.fill(0.0)
	var squares := sum.duplicate()
	for n in 12:
		var root := M2.Rollout.Search.sample(g,s,budget.sample_rng)
		var draws := []
		for j in 4:
			draws.append(budget.sample_rng.randf())
		var outcomes := []
		for a in opts.actions:
			var child := Search.ActionTree.child(root,a)
			for j in range(1,4):
				if child.stage == "hand_over":
					break
				var move := M2.Rollout.response(child,data,draws[j])
				if not child.apply_action(move.action_type,move.amount):
					return []
			if not M2.Rollout.Search.checkdown(child,budget):
				return []
			outcomes.append(Search.ActionTree.payoffs(root,child)[s])
		for k in weights.size():
			var diff: float = outcomes[k] - outcomes[opts.slots.find(1)]
			sum[k] += diff
			squares[k] += diff*diff
	return [opts.actions,M2.Rollout.Search.blend(weights,sum,squares,12,g.total_pot())]

func opening(g: PokerRound, position: bool) -> Array:
	var s := g.current_player_index
	var reads := {}
	for j in g.players.size():
		if position and j != s and g.players[j].status in ["active","all_in"]:
			reads[j] = Arena.C4.Model.tendencies({})
	var style := PersonalityProfiles.normalize_profile(g.players[s].personality)
	var info: Dictionary = Arena.C4.Preflop.decide(g,s,style,reads,0.0).analysis
	var moves := []
	var p := []
	var x := 0.0
	for y in [info.raise_chance,info.play,1.0]:
		if y > x:
			var a := Arena.C4.Preflop.decide(g,s,style,reads,(x+y)/2)
			moves.append({"action_type":a.action_type,"amount":a.amount})
			p.append(y-x)
			x = y
	return [moves,p]

func c4(g: PokerRound, sample_seed: int, action_seed: int) -> Array:
	if g.stage == "preflop":
		return opening(g,true)
	var req := arena.request("hard",sample_seed,action_seed)
	var info: Dictionary = AiDecision.decide_offline(g,g.current_player_index,req).analysis
	var best := {}
	for c in info.candidates:
		if c.action in ["raise","all_in"] and (best.is_empty() or c.score>best.score):
			best = c
	var moves := [{"action_type":info.reference,"amount":0}]
	var p := [1.0-info.aggressive_probability]
	if not best.is_empty():
		moves.push_front({"action_type":best.action,"amount":best.amount})
		p.push_front(info.aggressive_probability)
	return [moves,p]

func audit(g: PokerRound, row: Dictionary) -> Dictionary:
	var sample_seed := Arena.seed_for("search/"+row.tag)
	var action_seed := Arena.seed_for("choice/"+row.tag)
	var rng := RandomNumberGenerator.new()
	rng.seed = action_seed
	var draw := rng.randf()
	var mixtures := {"master_v2":m2(g,sample_seed),"hard":c4(g,sample_seed,action_seed)}
	if g.stage=="preflop" and g.get_to_call(g.current_player_index)<6*g.big_blind and g.get_to_call(g.current_player_index)<g.players[g.current_player_index].stack:
		mixtures.anchored = opening(g,false)
	var original: int = row.moves.size()
	for move in row.moves:
		move.amount = int(move.amount)
	row.mixtures = {}
	for id in mixtures:
		var dist: Array = mixtures[id]
		if dist.size()!=2:
			return {}
		var a: Dictionary = dist[0][Bank.Policy.choose(dist[1],draw)]
		if a != row.moves[int(row.actions[id])]:
			printerr(id," ",a," ",row.moves[int(row.actions[id])])
			return {}
		row.mixtures[id] = []
		for j in dist[0].size():
			if dist[1][j] <= 0:
				continue
			var move: Dictionary = dist[0][j]
			if not row.moves.has(move):
				row.moves.append(move)
			row.mixtures[id].append([row.moves.find(move),dist[1][j]])
	# The reference winner stays locked. Additional control sizes are evaluated
	# only in the original independent measurement stream.
	if row.moves.size() > original:
		var solver := Search.new()
		solver.streets = 4
		solver.ranges = Reference.new(g)
		for r in row.reference:
			rng.seed = Arena.seed_for("audit/measure/"+row.tag+"/"+str(r.bias))
			for extra in solver.batch(g,row.moves.slice(original),96,rng,null,r.bias):
				r.values.append(extra.sum/96.0)
	return row
