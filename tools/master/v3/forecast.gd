extends SceneTree
const Bank := preload("res://tools/master/v3/bank.gd")
const Arena := Bank.Arena
const Posterior := preload("res://scripts/ai/master_v3/posterior.gd")
const Draw := Posterior.World.Draw

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var out := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(job.begin,job.end):
		var row := table(i,job.hands)
		if row.is_empty():
			quit(1)
			return
		out.store_line(JSON.stringify(row))
	print("PASS forecast")
	quit()

static func brier(p: Array, actual: int) -> float:
	var score := 0.0
	for j in p.size():
		score += pow(p[j]-int(j == actual),2)
	return score

func table(i: int, hands: int) -> Dictionary:
	var recent := []
	var scores := []
	var n := 2+i%5
	for h in hands:
		var tag := "forecast-review/%d/%d" % [i,h]
		var g := Bank.start(n,50 if i%2 else 100,tag)
		var counts := {}
		for history in recent:
			Arena.observe(counts,history)
		var observations := []
		var trace := []
		var rng := RandomNumberGenerator.new()
		rng.seed = Arena.seed_for("prediction/"+tag)
		while g.stage != "hand_over":
			var s := g.current_player_index
			var public := AiTurnWorker.make_snapshot(g,-1)
			public.current_player_index = s
			var deck := CardUtil.without_known(CardUtil.full_deck(),public.community_cards)
			var pairs := []
			for j in 24:
				var a := rng.randi_range(0,deck.size()-1)
				var b := rng.randi_range(0,deck.size()-2)
				pairs.append([deck[a],deck[b+int(b>=a)]])
			var forecasts := []
			for model in [Posterior.new(public,{},false),Posterior.new(public,{}),Posterior.new(public,counts)]:
				forecasts.append(model.forecast(public,s,pairs))
			var draw := Arena.seed_for("move/"+tag+"/"+str(trace.size()))
			var id := (s+i+int(h>=10 and i%2==0))%3
			var choice: Dictionary
			if id == 0:
				choice = AiDecision.decide_offline(g,s,AiStrategy.legacy("simple",draw))
			elif id == 1:
				var snap := AiTurnWorker.make_snapshot(g,s)
				var options := Bank.Policy.options(snap)
				var weights := Bank.Policy.project(options,Bank.Policy.prior(snap,s))
				var moves := RandomNumberGenerator.new()
				moves.seed = draw
				choice = options.actions[Bank.Policy.choose(weights,moves.randf())]
			else:
				var request := AiStrategy.candidate("hard","c4",Arena.C4,Arena.seed_for("sample/"+str(draw)),draw,32,4)
				choice = AiDecision.decide_offline(g,s,request)
			var legal := g.get_legal_actions(s)
			if not g.apply_action(choice.action_type,choice.amount):
				return {}
			var e: Dictionary = g.public_action_history.back().duplicate()
			e.legal = legal
			trace.append(e)
			observations.append([e,forecasts])
		# Every dealt seat is audited, including anyone who folded.
		for item in observations:
			var event: Dictionary = item[0]
			var actual := 2 if event.increased_current_bet else (0 if event.action=="fold" else 1)
			var power := Posterior.World.strength(g.players[event.actor].hole_cards,event.board_before)
			var band := mini(3,int(4*power))
			var row := [h,actual]
			for f in item[1]:
				row.append([brier(f.response,actual),brier(f.holding,band)])
			scores.append(row)
		recent.append(trace)
		if recent.size() > 8:
			recent.pop_front()
	return {"table":i,"switch":i%2==0,"scores":scores}
