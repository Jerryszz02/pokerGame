extends SceneTree
## Generate complete, disjoint development tables. The trainer consumes only
## public transitions. There is no result, seat policy or private card field.
const Bank := preload("res://tools/master/v3/bank.gd")
const Arena := Bank.Arena
const R2 := preload("res://scripts/ai/master_v3/retained.gd")
const SOURCES := ["legacy_simple","legacy_medium","legacy_hard","medium","hard","master_v2","r2","prior"]
var arena := Arena.new()

func _initialize() -> void:
	arena.config.clocks.hard = -1
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var out := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(job.begin,job.end):
		var row := table(job.split,i,int(job.hands))
		if row.is_empty():
			printerr("ERROR: invalid development table ",i)
			quit(1)
			return
		out.store_line(JSON.stringify(row,"",true,true))
	out.close()
	print("PASS sessions")
	quit()

func choose(g: PokerRound, tag: String, id: String, counts: Dictionary) -> Dictionary:
	var s := g.current_player_index
	var draw := Arena.seed_for("choice/"+tag)
	var sample := Arena.seed_for("sample/"+tag)
	if id=="prior":
		var snap := AiTurnWorker.make_snapshot(g,s)
		var opts := Bank.Policy.options(snap)
		var weights := Bank.Policy.project(opts,Bank.Policy.prior(snap,s))
		var rng := RandomNumberGenerator.new()
		rng.seed = draw
		return opts.actions[Bank.Policy.choose(weights,rng.randf())]
	var spec := AiStrategy.candidate("r2","m3-r2",R2,sample,draw,73,4) if id=="r2" else arena.request(id,sample,draw)
	var a := AiDecision.decide_offline(g,s,spec.with_public_counts(counts))
	if a.is_empty() or a.diagnostics.fallback_strategy!="" or a.diagnostics.stop_reason.begins_with("invalid"):
		return {}
	return a

func table(split: String, i: int, hands: int) -> Dictionary:
	var n := 2+i%5
	var bb := 50 if i/5%2==0 else 100
	var switch := i%2==0
	var tag := "public-%s/%d" % [split,i]
	var seats := []
	for s in n:
		var roll := Arena.seed_for(tag+"/assign/"+str(s))
		var first := roll % SOURCES.size()
		var next := (first+1+roll/SOURCES.size()%(SOURCES.size()-1)) % SOURCES.size()
		seats.append([SOURCES[first],SOURCES[next]])
	var recent := []
	var rows := []
	for h in hands:
		var key := tag+"/"+str(h)
		var g := Bank.start(n,bb,key)
		var counts := {}
		for history in recent:
			Arena.observe(counts,history)
		var trace := []
		var line := []
		while g.stage!="hand_over":
			var s := g.current_player_index
			var id: String = seats[s][int(h>=10 and switch)]
			var a := choose(g,key+"/"+str(line.size()),id,counts)
			var legal := g.get_legal_actions(s)
			if a.is_empty() or not g.apply_action(a.action_type,a.amount) or line.size()>512:
				return {}
			var e: Dictionary = g.public_action_history.back().duplicate()
			e.legal = legal
			trace.append(e)
			line.append([a.action_type,a.amount])
		if not Arena.valid_deck(g) or g.players.map(func(p): return p.stack).reduce(Arena.add)!=n*bb*20:
			return {}
		recent.append(trace)
		if recent.size()>8:
			recent.pop_front()
		rows.append(line)
	return {"table":tag,"n":n,"bb":bb,"switch":switch,"hands":rows}
