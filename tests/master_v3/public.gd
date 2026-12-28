extends SceneTree
## Exercise public feature masks on the real action tree, without profiling
## other seats through private cards or their strategy metadata.
const Public := preload("res://scripts/ai/master_v3/public_model.gd")
const Bank := preload("res://tools/master/v3/bank.gd")
const Search := preload("res://scripts/ai/master_v3/search.gd")
const Trial := preload("res://scripts/ai/master_v3/development.gd")
const Original := preload("res://scripts/ai/master_v3/retained.gd")
var model := Public.new()
var total := 0
var classes := {}

func _initialize() -> void:
	for i in 120:
		if not exercise(i):
			printerr("ERROR: inconsistent public features ",i)
			quit(1)
			return
	if classes.size()!=Public.CLASSES:
		quit(1)
		return
	print("PASS public menu and hidden-card isolation on ",total," legal outcomes")
	quit()

func exercise(i: int) -> bool:
	var g := Bank.start(2+i%5,[10,50,100,200,1000][i/5%5],"menu-check/"+str(i))
	var steps := 0
	while g.stage!="hand_over":
		var s := g.current_player_index
		var public := AiTurnWorker.make_snapshot(g,-1)
		public.current_player_index = s
		var counts := {s:{"vpip":{"opportunities":7,"hits":6}}}
		var x := Public.features(public,s,counts)
		if x!=Public.features(g,s,counts) or x[3].is_empty():
			return false
		for level in 3:
			var p := model.predict(x,level)
			var mass := 0.0
			for j in Public.CLASSES:
				if (p[j]>0)!=bool(x[0][j]):
					return false
				mass += p[j]
			if not is_equal_approx(mass,1.0):
				return false
		if i<10:
			Trial.configure({"post":"mixed"})
			Trial.configure({})
			var original := decision(g,Original,i,steps)
			if original!=decision(g,Trial,i,steps):
				return false
		var moves := Search.ActionTree.actions(g,[0.0,0.5,0.67,1.1,2.0])
		var legal := g.get_legal_actions(s)
		if legal.actions.has("raise"):
			moves.append({"action_type":"raise","amount":legal.max_raise_to})
		var snap := AiTurnWorker.make_snapshot(g,s)
		var rng := RandomNumberGenerator.new()
		rng.seed = Bank.Arena.seed_for("menu-world/%d/%d"%[i,steps])
		var w := Search.World.sample(snap,rng)
		for move in moves:
			var child := Search.World.new()
			child.load_world(snap,w.seats,w)
			child.record_public_history = true
			if not child.apply_action(move.action_type,move.amount):
				return false
			var kind := Public.outcome(child.public_action_history.back())
			if not x[0][kind]:
				return false
			classes[kind] = true
			total += 1
		var k := Bank.Arena.seed_for("menu/%d/%d"%[i,steps])%moves.size()
		var pick: Dictionary = moves[k]
		if not g.apply_action(pick.action_type,pick.amount):
			return false
		steps += 1
	return true

func decision(g: PokerRound, impl: GDScript, i: int, step: int) -> Dictionary:
	var req := AiStrategy.candidate("m3","replay",impl,12890+i,347+step,73,4)
	var a := AiDecision.decide_offline(g,g.current_player_index,req)
	a.diagnostics.erase("elapsed_us")
	return a
