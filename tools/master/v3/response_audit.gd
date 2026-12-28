extends SceneTree
## Fit only on public action examples. Holding labels are accessed by the
## reviewer after settlement and stay outside the training loop.
const Bank := preload("res://tools/master/v3/bank.gd")
const Arena := Bank.Arena
const Public := preload("res://scripts/ai/master_v3/public_model.gd")
const Prior := preload("res://scripts/ai/master_v3/prior.gd")
const World := preload("res://scripts/ai/master_v3/world.gd")
const Forecast := preload("res://tools/master/v3/forecast.gd")
const K := Public.CLASSES
var model := Public.new()
var examples := []
var rng := RandomNumberGenerator.new()

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var lines := FileAccess.get_file_as_string(job.bank).split("\n",false)
	var file := FileAccess.open(args[1],FileAccess.WRITE)
	var fit: bool = job.mode=="fit"
	if not fit and (job.mode!="score" or not model.load_fit(job.reference,job.checksum)):
		quit(1)
		return
	for i in range(0 if fit else int(job.begin),lines.size() if fit else int(job.end)):
		var row: Dictionary = JSON.parse_string(lines[i])
		if not row.table.begins_with("public-fit-" if fit else "public-review-"):
			quit(1)
			return
		var result := replay(row,fit)
		if result.is_empty():
			printerr("ERROR: invalid public replay ",row.table)
			quit(1)
			return
		if not fit:
			file.store_line(JSON.stringify(result,"",true,true))
	if fit:
		train(int(job.epochs))
		file.store_line(JSON.stringify({"weights":model.weights,"format":Public.FORMAT,
			"examples":examples.size(),"tables":lines.size(),"epochs":job.epochs},"",true,true))
	file.close()
	print("PASS public models")
	quit()

func replay(row: Dictionary, fit: bool) -> Dictionary:
	var recent := []
	var scores := []
	rng.seed = Arena.seed_for("audit-pairs/"+row.table)
	for h in row.hands.size():
		var g := Bank.start(int(row.n),int(row.bb),row.table+"/"+str(h))
		var counts := {}
		for history in recent:
			Arena.observe(counts,history)
		var trace := []
		var deferred := []
		for move in row.hands[h]:
			var s := g.current_player_index
			if s<0 or g.stage=="hand_over":
				return {}
			var public := AiTurnWorker.make_snapshot(g,-1)
			public.current_player_index = s
			var x := Public.features(public,s,counts)
			var forecasts := []
			var bands := []
			if not fit:
				for level in 3:
					forecasts.append(model.predict(x,level))
				bands = marginal(public,s,counts)
			var legal := g.get_legal_actions(s)
			if not g.apply_action(move[0],int(move[1])):
				return {}
			var e: Dictionary = g.public_action_history.back().duplicate()
			e.legal = legal
			trace.append(e)
			var target := Public.outcome(e)
			if not x[0][target]:
				printerr("ERROR: legal class ",target," missing from ",x[0])
				return {}
			if fit:
				examples.append([x,target])
			else:
				deferred.append([e,target,forecasts,bands])
		if g.stage!="hand_over" or not Arena.valid_deck(g):
			return {}
		if not fit:
			for item in deferred:
				var e: Dictionary = item[0]
				var target: int = item[1]
				var strength := World.strength(g.players[e.actor].hole_cards,e.board_before)
				var band := mini(3,int(4*strength))
				var score := [h,e.street,target]
				for level in 3:
					var q: Array = item[2][level]
					var p := [q[0],q[1],q[2]+q[3]+q[4]]
					score.append([Forecast.brier(p,mini(2,target)),Forecast.brier(item[3][level],band),
						Forecast.brier(q,target)])
				scores.append(score)
		recent.append(trace)
		if recent.size()>8:
			recent.pop_front()
	return {"table":row.table,"switch":row.switch,"scores":scores}

func marginal(g: PokerRound, s: int, counts: Dictionary) -> Array:
	var deck := CardUtil.without_known(CardUtil.full_deck(),g.community_cards)
	var per_hand := Prior.new(g,{})
	var per_table := Prior.new(g,counts)
	var sums := [0.0,0.0,0.0]
	var bands := [[0.0,0.0,0.0,0.0],[0.0,0.0,0.0,0.0],[0.0,0.0,0.0,0.0]]
	for j in 48:
		var a := rng.randi_range(0,deck.size()-1)
		var b := rng.randi_range(0,deck.size()-2)
		var pair := [deck[a],deck[b+int(b>=a)]]
		var band := mini(3,int(4*World.strength(pair,g.community_cards)))
		var w := [1.0,per_hand.weight(s,pair),per_table.weight(s,pair)]
		for level in 3:
			sums[level] += w[level]
			bands[level][band] += w[level]
	for level in 3:
		for band in 4:
			bands[level][band] /= sums[level]
	return bands

func train(epochs: int) -> void:
	var accum := [{},{},{}]
	rng.seed = Arena.seed_for("public-fit/shuffle")
	for epoch in epochs:
		for i in range(examples.size()-1,0,-1):
			var k := rng.randi_range(0,i)
			var entry: Array = examples[i]
			examples[i] = examples[k]
			examples[k] = entry
		for sample in examples:
			var x: Array = sample[0]
			var y: int = sample[1]
			for level in 3:
				var p := model.predict(x,level)
				var weights: Dictionary = model.weights[level]
				var stats: Dictionary = accum[level]
				for group in range(1,2+level):
					for key in x[group]:
						if not weights.has(key):
							weights[key] = [0.0,0.0,0.0,0.0,0.0]
							stats[key] = [1.0,1.0,1.0,1.0,1.0]
						var w: Array = weights[key]
						var v: Array = stats[key]
						for j in K:
							var grad: float = p[j]-int(y==j)+0.001*w[j]
							v[j] += grad*grad
							w[j] -= 0.055*grad/sqrt(v[j])
