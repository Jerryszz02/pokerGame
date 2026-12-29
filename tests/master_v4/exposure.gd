extends SceneTree
const Map := preload("res://scripts/ai/master_v4/blueprint.gd")
const Bank := preload("res://tools/master/v3/bank.gd")

func probe() -> bool:
	var g := Bank.start(4,50,"m4-exposure")
	var opts := Map.options(g)
	if not opts.slots.ends_with("j"):
		printerr("Failed exposure check at ",9)
		return false
	var table := Map.new()
	table.shard = "4p-50bb"
	var spike := []
	spike.resize(opts.actions.size())
	spike.fill(0.0)
	spike[-1] = 1.0
	var keys := Map.keys(g,opts)
	table.rows[keys[1]] = [spike,10.0]
	var control := table.distribution(g,opts,false)
	var old := table.distribution(g,opts,true)
	table.version = 2
	if control!=table.distribution(g,opts,false) or control.weight!=0.0:
		printerr("Failed exposure check at ",22)
		return false
	var mix := table.distribution(g,opts,true)
	var scale := Map.exposure(g,opts.actions.back())
	var rare := 0.45/(1.0+scale*scale)
	var base: float = control.p[-1]
	# Opening pot = 30, outstanding call = 20. A pot-sized raise
	# to 70 risks 1.4 times the post-call pot, as well as the shove.
	var total: float = (1.0-base-control.p[-2])*(1.0-0.225)+(1.0-rare)*base+rare
	total += control.p[-2]*(1.0-0.45/(1.0+1.4*1.4))
	if absf(mix.weight-rare/total)>1e-10 or absf(old.weight-0.225)>1e-10 or mix.p[-1]>=old.p[-1]:
		printerr("Failed exposure check at ",32)
		return false
	for n in range(2,7):
		for bb in [10,50,100,200,1000]:
			var game := Bank.start(n,bb,"m4-depth/%d/%d" % [n,bb])
			for turn in 10:
				var seat := game.current_player_index
				var view := AiTurnWorker.make_snapshot(game,seat)
				var legal := Map.options(view)
				var initial := Map.prior(view,legal)
				var answer := initial.duplicate()
				var retained := initial.duplicate()
				var uniform := []
				uniform.resize(initial.size())
				uniform.fill(1.0/initial.size())
				for cap in [0.45,0.70]:
					Map.blend(view,legal,answer,retained,[uniform,5.0],cap,true)
				if absf(answer.reduce(func(x,y):return x+y)-1.0)>1e-9:
					printerr("Failed exposure check at ",49)
					return false
				for i in answer.size():
					if retained[i]<0 or retained[i]>answer[i]+1e-12 or Map.ActionTree.child(game,legal.actions[i])==null:
						printerr("Failed exposure check at ",52)
						return false
				var bet: Dictionary = legal.actions[mini(2,legal.actions.size()-1)]
				if not game.apply_action(bet.action_type,bet.amount):
					printerr("Failed exposure check at ",55)
					return false
				if game.stage=="hand_over":
					break
	return true

func _initialize() -> void:
	if probe():
		print("PASS exposure, action validity, prior mass and disabled equivalence")
		quit()
	else:
		quit(1)
