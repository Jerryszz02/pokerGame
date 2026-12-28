extends SceneTree
const Bank := preload("res://tools/master/v3/bank.gd")
const Selected := preload("res://scripts/ai/master_v3/pinned.gd")
const Future := preload("res://scripts/ai/master_v3/future_bets.gd")

func result(g: PokerRound, policy: GDScript, depth: int) -> Dictionary:
	var spec := AiStrategy.candidate("master_v3","check",policy,723,3189,73,depth)
	var choice := AiDecision.decide_offline(g,g.current_player_index,spec)
	choice.diagnostics.erase("elapsed_us")
	return choice

func _initialize() -> void:
	var checked := 0
	for n in range(2,7):
		for target in ["flop","turn"]:
			for closed in [false,true]:
				var g := Bank.start(n,50,"future/%d/%s"%[n,target])
				while g.stage!=target:
					if not g.apply_action("call" if g.get_to_call(g.current_player_index)>0 else "check"):
						quit(1)
						return
				if result(g,Selected,4)!=result(g,Future,4):
					quit(1)
					return
				if not g.apply_action("all_in" if closed else "raise",0 if closed else 120):
					quit(1)
					return
				var s := g.current_player_index
				var choice := result(g,Future,4)
				if Future.Continuation.needs_turn(g,s)==closed or result(g,Selected,1)!=result(g,Future,1):
					quit(1)
					return
				if closed and choice!=result(g,Selected,4):
					quit(1)
					return
				if not closed and choice.diagnostics.depth!=(3 if target=="flop" else 2):
					quit(1)
					return
				if choice.diagnostics.fallback_strategy!="" or not g.apply_action(choice.action_type,choice.amount):
					quit(1)
					return
				checked += 1
	print("PASS open and closed future betting ",checked)
	quit()
