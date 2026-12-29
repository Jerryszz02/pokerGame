extends SceneTree
const Bank := preload("res://tools/master/v3/bank.gd")
const Independent := preload("res://scripts/ai/master_v3/independent_seats.gd")
const Development := preload("res://scripts/ai/master_v3/development.gd")

func _initialize() -> void:
	var pairs := {}
	for n in range(2,7):
		var g := Bank.start(n,50,"independent/"+str(n))
		while g.stage=="preflop":
			if not g.apply_action("call" if g.get_to_call(g.current_player_index) else "check"):
				quit(1)
				return
		var s := g.current_player_index
		var view := AiTurnWorker.make_snapshot(g,s)
		for seed_value in 64:
			var prior := Independent.new(view,seed_value)
			var seats := prior.schedules.keys()
			if seats.size()!=n-1 or seats.has(s):
				quit(1)
				return
			for seat in seats:
				for block in 3:
					var order: Array = prior.schedules[seat].slice(block*24,block*24+24)
					for i in 4:
						if order.count(i)!=6:
							quit(1)
							return
			if n>2:
				for i in 72:
					var key: int = 4*prior.schedules[seats[0]][i]+prior.schedules[seats[1]][i]
					pairs[key] = pairs.get(key,0)+1
		for seed_value in 4:
			var request := AiStrategy.candidate("m3","test",Development,seed_value,47,73,4)
			Development.configure({"post":"mixed"})
			var base := AiDecision.decide_offline(g,s,request)
			Development.configure({"post":"mixed","seats":"shared"})
			var same := AiDecision.decide_offline(g,s,request)
			Development.configure({"post":"mixed","seats":"independent"})
			var alternative := AiDecision.decide_offline(g,s,request)
			for result in [base,same,alternative]:
				if result.diagnostics.fallback_strategy!="" or result.diagnostics.stop_reason.begins_with("invalid"):
					quit(1)
					return
				result.diagnostics.erase("elapsed_us")
			if same.action_type!=base.action_type or same.amount!=base.amount or (n==2 and same!=alternative):
				printerr("Inconsistent shared assumptions or heads-up behavior")
				quit(1)
				return
	if pairs.size()!=16 or pairs.values().min()<950 or pairs.values().max()>1350:
		printerr("Inconsistent two-seat mixtures ",pairs)
		quit(1)
		return
	print("PASS complete marginal mixtures, all seat pairs and heads-up parity")
	quit()
