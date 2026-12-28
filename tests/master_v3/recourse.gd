extends SceneTree
const Bank := preload("res://tools/master/v3/bank.gd")
const Recourse := preload("res://scripts/ai/master_v3/recourse.gd")
const Development := preload("res://scripts/ai/master_v3/development.gd")
const Fixed := preload("res://scripts/ai/master_v3/retained.gd")

func _initialize() -> void:
	var g := Bank.start(2,50,"branch-audit")
	while g.stage=="preflop":
		if not g.apply_action("call" if g.get_to_call(g.current_player_index) else "check"):
			quit(1)
			return
	var s := g.current_player_index
	var view := AiTurnWorker.make_snapshot(g,s)
	var budget := AiStrategyBudget.new(view.get_legal_actions(s),{"time_ms":-1,"stats":{},
		"max_samples":Recourse.LIMIT,"max_depth":4,"sample_seed":17,"action_seed":5},null)
	var rng := RandomNumberGenerator.new()
	rng.seed = 107823
	var baseline := {}
	for i in 12:
		var w := Recourse.World.sample(view,rng)
		var branch := Recourse.Continuation.new()
		branch.nodes = {"seed":1882,"closing_only":true,"budget":budget,"moves":{}}
		branch.load_world(view,w.seats,w)
		if not branch.apply_action("check") or not branch.apply_action("all_in") or not branch.respond(w,0.0,{}):
			quit(1)
			return
		if branch.stage!="hand_over" or branch.nodes.moves.size()!=1 or (i and baseline!=branch.nodes.moves):
			printerr("Private samples changed a public re-raise decision")
			quit(1)
			return
		baseline = branch.nodes.moves
	var count := 0
	for n in range(2,7):
		for trial in 4:
			g = Bank.start(n,50,"root-replay/"+str(n)+"/"+str(trial))
			s = g.current_player_index
			Development.configure({"post":"mixed","recourse":"all"})
			var call := AiStrategy.candidate("m3","test",Development,100+trial,101+trial,Recourse.LIMIT,4)
			var first := AiDecision.decide_offline(g,s,call)
			var anchor := AiDecision.decide_offline(g,s,AiStrategy.candidate("m3","test",Fixed,100+trial,101+trial,73,4))
			if first.action_type!=anchor.action_type or first.amount!=anchor.amount:
				quit(1)
				return
			while g.stage=="preflop":
				if not g.apply_action("call" if g.get_to_call(g.current_player_index) else "check"):
					quit(1)
					return
			s = g.current_player_index
			var result := AiDecision.decide_offline(g,s,call)
			var second := AiDecision.decide_offline(g,s,call)
			result.diagnostics.erase("elapsed_us")
			second.diagnostics.erase("elapsed_us")
			if result!=second or result.diagnostics.fallback_strategy!="" or result.diagnostics.samples>Recourse.LIMIT or result.diagnostics.stop_reason.begins_with("invalid"):
				printerr("Invalid recourse ",result.diagnostics)
				quit(1)
				return
			count += int(result.diagnostics.samples>73)
	if count==0:
		quit(1)
		return
	print("PASS independent public re-raise decisions and bounded replays ",count)
	quit()
