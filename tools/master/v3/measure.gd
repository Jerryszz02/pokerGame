extends SceneTree
const Experiment := preload("res://scripts/ai/master_v3/development.gd")
## Apply candidates to a shared development bank. The frozen reference winner
## is never reranked. Score previously unseen amounts on the measurement draw.
const Bank := preload("res://tools/master/v3/bank.gd")
const Arena := Bank.Arena
const Reference := preload("res://tools/master/v3/reference.gd")
const Search := preload("res://scripts/ai/master_v3/search.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var points := FileAccess.get_file_as_string(job.bank).split("\n",false)
	var rows := FileAccess.get_file_as_string(job.reference).split("\n",false)
	var file := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(job.begin,job.end):
		var point: Dictionary = JSON.parse_string(points[i])
		var g := Bank.restore(point)
		var choices := {}
		for label in job.arms:
			var spec: Dictionary = job.arms[label]
			var policy: GDScript = Experiment if spec.get("policy","development") == "development" else load("res://scripts/ai/master_v3/"+spec.policy+".gd")
			if policy == Experiment:
				policy.configure(spec.get("options",{}))
			var request := AiStrategy.candidate("m3","dev",policy,Arena.seed_for("search/"+point.tag),
				Arena.seed_for("choice/"+point.tag),int(spec.get("samples",73)),4)
			var a := AiDecision.decide_offline(g,g.current_player_index,request)
			if a.is_empty() or a.diagnostics.fallback_strategy != "" or a.diagnostics.stop_reason.begins_with("invalid"):
				quit(1)
				return
			choices[label] = a
		var row: Dictionary = JSON.parse_string(rows[i])
		if row.tag!=point.tag or not score(g,row,choices):
			printerr("ERROR: inconsistent reference at ",point.tag)
			quit(1)
			return
		file.store_line(JSON.stringify(row,"",true,true))
	file.close()
	print("PASS paired bank")
	quit()

func index(row: Dictionary, action: String, amount := 0) -> int:
	var move := {"action_type":action,"amount":amount}
	if not row.moves.has(move):
		row.moves.append(move)
	return row.moves.find(move)

func score(g: PokerRound, row: Dictionary, choices: Dictionary) -> bool:
	var size: int = row.moves.size()
	for a in row.moves:
		a.amount = int(a.amount)
	var rng := RandomNumberGenerator.new()
	rng.seed = Arena.seed_for("choice/"+row.tag)
	var roll := rng.randf()
	var s := g.current_player_index
	for label in choices:
		var a: Dictionary = choices[label]
		var idx := index(row,a.action_type,a.amount)
		row.actions[label] = idx
		if Bank.expensive(g,a) and not row.high:
			row.new_risk.append(label)
		var info: Dictionary = a.analysis
		if info.has("raise_chance"):
			if g.stage != "preflop" or info.play < info.raise_chance or info.play>1.00000001:
				return false
			var mix := []
			var legal := g.get_legal_actions(s)
			var free := g.get_to_call(s)==0
			var expected := -1
			if info.raise_chance > 0:
				var move := index(row,"all_in") if info.target>=legal.max_raise_to else index(row,"raise",info.target)
				mix.append([move,info.raise_chance])
				if roll<info.raise_chance:
					expected = move
			if info.play>info.raise_chance:
				var passive := index(row,"check" if free else "call")
				mix.append([passive,info.play-info.raise_chance])
				if roll>=info.raise_chance and roll<info.play:
					expected = passive
			if info.play<1.0:
				var fold := index(row,"fold")
				mix.append([fold,1.0-info.play])
				if roll>=info.play:
					expected = fold
			if expected != idx:
				return false
			row.mixtures[label] = mix
	if row.moves.size()>size:
		var snap := AiTurnWorker.make_snapshot(g,s)
		var solver := Search.new()
		solver.streets = 4
		solver.ranges = Reference.new(snap)
		for r in row.reference:
			rng.seed = Arena.seed_for("audit/measure/"+row.tag+"/"+str(r.bias))
			var extra := solver.batch(snap,row.moves.slice(size),96,rng,null,r.bias)
			if extra.size() != row.moves.size()-size:
				return false
			for item in extra:
				r.values.append(item.sum/96.0)
	return true
