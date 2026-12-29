extends SceneTree
## Estimate the same two legal actions under a fixed sequence of models.
## Start from the masked decision, never from the actual runout.
const Bank := preload("res://tools/master/v3/bank.gd")
const Search := preload("res://scripts/ai/master_v3/search.gd")
const Mixed := preload("res://scripts/ai/master_v3/opposition.gd")
const Prior := preload("res://scripts/ai/master_v3/prior.gd")
const Reference := preload("res://tools/master/v3/reference.gd")

func contrast(g: PokerRound, moves: Array, mode: String, seed_value: int, n: int) -> float:
	var solver: Search = Mixed.new() if mode=="selected" and g.stage!="preflop" else Search.new()
	solver.streets = 1 if mode in ["selected","neutral"] else 4
	if mode.begins_with("reference"):
		solver.ranges = Reference.new(g)
	else:
		solver.ranges = Prior.new(g,{})
	var bias: float = {"reference_low":-0.09,"reference_high":0.09}.get(mode,0.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var result := solver.batch(g,moves,n,rng,null,bias)
	if result.size()!=2 or solver.worlds!=n:
		return NAN
	return (result[1].sum-result[0].sum)/n

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var lines := FileAccess.get_file_as_string(job.bank).split("\n",false)
	var out := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(job.begin,job.end):
		var point: Dictionary = JSON.parse_string(lines[i%lines.size()])
		var original := Bank.restore(point)
		var g := AiTurnWorker.make_snapshot(original,original.current_player_index)
		if not g.deck.cards.is_empty() or g.stage!=point.street:
			quit(1)
			return
		for s in g.players.size():
			if s!=g.current_player_index and not g.players[s].hole_cards.is_empty():
				quit(1)
				return
		var moves: Array = point.comparison
		for a in moves:
			a.amount = int(a.amount)
		var roots := Search.ActionTree.actions(g,[0.0,0.55,1.0])
		if not roots.has(moves[0]) or moves[0]==moves[1]:
			printerr("ERROR: changed comparison at ",point.tag)
			quit(1)
			return
		var key: String = job.split+"/"+point.tag+"/"+str(i)
		var seed_value := Bank.Arena.seed_for(key)
		var values := {}
		for mode in ["selected","neutral","full","reference","reference_low","reference_high"]:
			var gap := contrast(g,moves,mode,seed_value,int(job.samples))
			if not is_finite(gap):
				quit(1)
				return
			values[mode] = gap
		out.store_line(JSON.stringify({"tag":point.tag,"i":i,"available":roots.has(moves[1]),"gaps":values},"",true,true))
	out.close()
	print("PASS independent model contrasts")
	quit()
