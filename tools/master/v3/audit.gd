extends SceneTree
const Bank := preload("res://tools/master/v3/bank.gd")
const Arena := Bank.Arena
const M3 := preload("res://scripts/ai/master_v3/strategy.gd")
const Search := M3.Search

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var lines := FileAccess.get_file_as_string(job.bank).split("\n",false)
	var file := FileAccess.open(args[1], FileAccess.WRITE)
	for i in range(job.begin,job.end):
		var point: Dictionary = JSON.parse_string(lines[i%lines.size()])
		var g := Bank.restore(point)
		var row: Dictionary
		if job.get("hidden",false):
			row = hidden(g,point,i,job)
		else:
			row = loss(g,point,job)
		if row.is_empty():
			printerr("ERROR: Audit failed ", point.tag)
			quit(1)
			return
		file.store_line(JSON.stringify(row,"",true,true))
	file.close()
	print("PASS ", job.end-job.begin)
	quit()

func choose(g: PokerRound, tag: String, policy: GDScript, samples: int) -> Dictionary:
	var spec := AiStrategy.candidate("m3","dev",policy,Arena.seed_for("search/"+tag),
		Arena.seed_for("choice/"+tag),samples,4)
	var a := AiDecision.decide_offline(g,g.current_player_index,spec)
	a.diagnostics.erase("elapsed_us")
	if a.diagnostics.fallback_strategy != "" or a.diagnostics.stop_reason.begins_with("invalid"):
		return {}
	return a

func hidden(g: PokerRound, point: Dictionary, i: int, job: Dictionary) -> Dictionary:
	var tag: String = point.tag + "/" + str(i)
	var policy: GDScript = load(job.get("policy","res://scripts/ai/master_v3/strategy.gd"))
	var a := choose(g,tag,policy,job.samples)
	for s in g.players.size():
		if s != g.current_player_index:
			for j in 2:
				g.deck.cards.push_front(g.players[s].hole_cards[j])
				g.players[s].hole_cards[j] = g.deck.draw(1)[0]
			g.players[s].personality = {"name":"Rock"}
	g.deck.cards.reverse()
	var b := choose(g,tag,policy,job.samples)
	if a.is_empty() or a != b or not Arena.valid_deck(g) or not g.apply_action(a.action_type,a.amount):
		return {}
	return {"tag":tag,"same":true,"decision":str(a).sha256_text()}

func loss(g: PokerRound, point: Dictionary, job: Dictionary) -> Dictionary:
	var moves := Search.ActionTree.actions(g,[0.0,1.0/3,0.35,0.55,2.0/3,0.72,1.0,1.45,1.5])
	var actions := {}
	if g.stage == "preflop":
		var base := M3.Pre.decide(g,g.current_player_index,PersonalityProfiles.normalize_profile({}),{},0.0)
		var move := {"action_type":base.action_type,"amount":base.amount}
		if not moves.has(move):
			moves.append(move)
	for id in ["hard","master_v2"]:
		var a: Dictionary = point[id]
		a.amount = int(a.amount)
		if not moves.has(a):
			moves.append(a)
		actions[id] = moves.find(a)
	var row := {"tag":point.tag,"high":point.high,"stress":point.stress,"street":g.stage,
		"moves":moves,"actions":actions,"reference":[],"new_risk":[]}
	for id in job.policies:
		var pick := choose(g,point.tag,load(job.policies[id]),job.samples)
		var move := {"action_type":pick.action_type,"amount":pick.amount}
		if not moves.has(move):
			push_error("Unregistered action")
			return {}
		actions[id] = moves.find(move)
		if Bank.expensive(g,move) and not point.high:
			row.new_risk.append(id)
	var snap := AiTurnWorker.make_snapshot(g,g.current_player_index)
	for bias in [-0.09,0.0,0.09]:
		var solver := Search.new()
		solver.streets = 4
		solver.ranges = preload("res://tools/master/v3/reference.gd").new(snap)
		var scores := []
		for phase in ["select","measure"]:
			var rng := RandomNumberGenerator.new()
			rng.seed = Arena.seed_for("audit/"+phase+"/"+point.tag+"/"+str(bias))
			var estimates := solver.batch(snap,moves,job.worlds,rng,null,bias)
			scores.append(estimates.map(func(r): return r.sum / r.net.size()))
		var best: int = scores[0].find(scores[0].max())
		row.reference.append({"bias":bias,"best":best,"values":scores[1]})
	return row
