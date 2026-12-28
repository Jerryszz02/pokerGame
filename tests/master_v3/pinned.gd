extends SceneTree
## Compare a self-contained replay against the selected ablation. Adversarial
## changes to the development flags must not leak into the replay entry.
const Bank := preload("res://tools/master/v3/bank.gd")
const Fixed := preload("res://scripts/ai/master_v3/pinned.gd")
const Trial := preload("res://scripts/ai/master_v3/development.gd")
const SETTINGS := {"post":"mixed"}

func _initialize() -> void:
	var count := 0
	var tested := {}
	for n in range(2,7):
		for bb in [10,50,100,200,1000]:
			for path in 2:
				var g := Bank.start(n,bb,"pin/%d/%d/%d"%[n,bb,path])
				var prior := ""
				while g.stage!="hand_over":
					var s := g.current_player_index
					if path==1 or prior!=g.stage:
						Trial.configure(SETTINGS)
						var ref := choose(g,Trial,count)
						Trial.configure({"post":"staged","entry":"limp","commit":"guard"})
						var actual := choose(g,Fixed,count)
						if actual!=ref or actual.diagnostics.fallback_strategy!="" or actual.diagnostics.stop_reason.begins_with("invalid"):
							printerr("Replay mismatch ",n," seats, ",bb," BB, ",g.stage)
							quit(1)
							return
						count += 1
						tested[g.stage] = int(tested.get(g.stage,0))+1
						if path==1:
							if not g.apply_action(actual.action_type,actual.amount):
								quit(1)
								return
							continue
					prior = g.stage
					if not g.apply_action("call" if g.get_to_call(s)>0 else "check"):
						quit(1)
						return
	if tested.size()!=4:
		quit(1)
		return
	print("PASS pinned actions, distributions and budgets ",count," ",tested)
	quit()

func choose(g: PokerRound, policy: GDScript, i: int) -> Dictionary:
	var request := AiStrategy.candidate("master_v3",Fixed.VERSION,policy,47317+i,1017+i,Fixed.SAMPLES,Fixed.DEPTH)
	var result := AiDecision.decide_offline(g,g.current_player_index,request)
	result.diagnostics.erase("elapsed_us")
	return result
