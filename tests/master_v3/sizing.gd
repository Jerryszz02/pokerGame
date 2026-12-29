extends SceneTree
const Bank := preload("res://tools/master/v3/bank.gd")
const Size := preload("res://scripts/ai/master_v3/sizing.gd")
const ActionTree := preload("res://scripts/ai/solver/action_tree.gd")

func _initialize() -> void:
	for pot in [1,35,317,2000]:
		for stack in [17,317,22000]:
			for k in [1,2,3]:
				var f := Size.geometric(stack,pot,k)
				var p := float(pot)
				for street in k:
					p *= 1.0+2.0*f
				if absf(p-pot-2.0*stack)>0.0001:
					quit(1)
					return
	var checked := 0
	for n in range(2,7):
		for bb in [10,50,100,200,1000]:
			var g := Bank.start(n,bb,"size/"+str(n)+"/"+str(bb))
			while g.stage!="hand_over":
				var s := g.current_player_index
				if g.stage!="preflop":
					for kind in ["adjacent","replace","added"]:
						var legal := g.get_legal_actions(s)
						var grid := ActionTree.actions(g,Size.menu(g,kind))
						var last := -1
						for a in grid:
							if not legal.actions.has(a.action_type):
								quit(1)
								return
							if a.action_type=="raise":
								if a.amount<=last or a.amount<legal.min_raise_to or a.amount>=legal.max_raise_to:
									quit(1)
									return
								last = a.amount
								checked += 1
				var choice := "call" if g.get_to_call(s)>0 else "check"
				if g.stage=="turn" and g.current_bet==0 and g.get_legal_actions(s).actions.has("raise"):
					if not g.apply_action("raise",g.get_legal_actions(s).min_raise_to):
						quit(1)
						return
				elif not g.apply_action(choice):
					quit(1)
					return
	if checked==0:
		quit(1)
		return
	print("PASS geometric growth and legal postflop sizes ",checked)
	quit()
