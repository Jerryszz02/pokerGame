extends SceneTree
const Bank := preload("res://tools/master/v3/bank.gd")
const Fixed := preload("res://scripts/ai/master_v3/retained.gd")
const Research := preload("res://scripts/ai/master_v3/research.gd")

func _initialize() -> void:
	if not Research.configure({"samples":Fixed.SAMPLES}):
		quit(1)
		return
	for n in range(2,7):
		for bb in [10,50,100,200,1000]:
			var g := Bank.start(n,bb,"retained/%d/%d"%[n,bb])
			var j := 0
			while g.stage!="hand_over":
				var ref := decide(g,Research,j)
				var actual := decide(g,Fixed,j)
				if ref!=actual or actual.diagnostics.fallback_strategy!="" or not g.apply_action(actual.action_type,actual.amount):
					printerr("Retained replay mismatch ",n," ",bb," ",j)
					quit(1)
					return
				j += 1
	print("PASS retained candidate identical to development arm across 25 table configurations")
	quit()

func decide(g: PokerRound, policy: GDScript, i: int) -> Dictionary:
	var request := AiStrategy.candidate("master_v3",Fixed.VERSION,policy,47317+i,1017+i,Fixed.SAMPLES,Fixed.DEPTH)
	var result := AiDecision.decide_offline(g,g.current_player_index,request)
	result.diagnostics.erase("elapsed_us")
	return result
