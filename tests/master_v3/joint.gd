extends SceneTree
const Bank := preload("res://tools/master/v3/bank.gd")
const Joint := preload("res://scripts/ai/master_v3/joint.gd")
const Opposition := preload("res://scripts/ai/master_v3/opposition.gd")
const Model := Joint.Model

func _initialize() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2421771
	var cards := CardUtil.full_deck()
	var x := Model.HoldingRange.new()
	var y := Model.HoldingRange.new()
	x.append([cards[0],cards[1]],1.0)
	x.append([cards[2],cards[3]],3.0)
	y.append([cards[0],cards[4]],2.0)
	y.append([cards[3],cards[4]],1.0)
	# Compatible assignments have masses 1*1 and 3*2, in either seat order.
	for swapped in [false,true]:
		var weak := 0
		for trial in 30000:
			var pair := Joint.assignment([y,x] if swapped else [x,y],rng)
			if pair.size()!=2 or pair[0].has(pair[1][0]) or pair[0].has(pair[1][1]):
				quit(1)
				return
			weak += int(pair[int(swapped)][0]==cards[0])
		var share := weak/30000.0
		print("First holding ",share)
		if absf(share-1.0/7.0)>0.012:
			quit(1)
			return
	for n in range(2,7):
		var g := Bank.start(n,50,"joint-check/"+str(n))
		while g.stage=="preflop":
			if not g.apply_action("call" if g.get_to_call(g.current_player_index)>0 else "check"):
				quit(1)
				return
		var s := g.current_player_index
		var view := AiTurnWorker.make_snapshot(g,s)
		var budget := AiStrategyBudget.new(view.get_legal_actions(s),{"time_ms":-1,"stats":{},
			"max_samples":73,"max_depth":4,"sample_seed":100,"action_seed":10},null)
		var model := Joint.new(view,{})
		if not model.prepare(view,budget,Opposition.SHIFTS):
			quit(1)
			return
		for change in Opposition.SHIFTS:
			for seat in model.seats:
				model.reads[seat].pressure = change[0]
				model.reads[seat].aggression = change[1]
			for j in model.seats.size():
				var row = model.tables[float(change[1])][j]
				for k in row.combos.size():
					if absf(row.weights[k]-model.weight(model.seats[j],row.combos[k]))>1e-10:
						quit(1)
						return
			for k in 30:
				var w := Opposition.World.sample(view,rng,model)
				var seen := {}
				var dealt: Array = view.players[s].hole_cards+w.board
				for h in w.opponents:
					dealt.append_array(h)
				for c in dealt:
					seen[CardUtil.card_key(c)] = true
				if seen.size()!=5+2*n:
					quit(1)
					return
	print("PASS whole-assignment sampling, identical likelihoods and blockers")
	quit()
