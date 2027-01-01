extends SceneTree
## Reference policies are accessible only to this scoring harness and only
## after a candidate distribution has been recorded. Net chips are untrimmed.
const Arena := preload("res://tools/master/v5/arena.gd")
const Bank := preload("res://tools/master/v3/bank.gd")
const Points := preload("res://tools/master/v5/points.gd")
const World := Arena.M5.Search.World
const A := Arena.M5.A
const P := Arena.M5.P
var arena := Arena.new()
var generator := World.new()
var error := ""
var calls := 0
var fallbacks := {}

func observe(a: Dictionary, role: String, tag: String) -> bool:
	if a.is_empty():
		error = "missing action "+role+" "+tag
		return false
	var d: Dictionary = a.diagnostics
	if d.fallback_strategy=="":
		return true
	# The frozen C4 budget emits a legal check/fold if its joint sample
	# fails before the first complete checkpoint. Do not redraw a world.
	if role=="reply/hard" and d.stop_reason=="no_result" and d.fallback_strategy=="check_fold" and d.samples==0:
		fallbacks[tag] = fallbacks.get(tag,0)+1
		return true
	error = "unexpected fallback "+role+" "+tag+" "+d.stop_reason+" "+d.fallback_strategy
	return false

func continuation(h, seat: int, move: Array, assumption: String, tag: String) -> float:
	var g = h.fork()
	var before: int = g.players[seat].stack
	if not g.apply_action(move[0],move[1]):
		error = "illegal priced action"
		return NAN
	var counts := {}
	while g.stage!="hand_over":
		var i: int = g.current_player_index
		var key := str(i)+"/"+str(g.stage)
		var sub := tag+"/"+key+"/"+str(counts.get(key,0))
		counts[key] = counts.get(key,0)+1
		calls += 1
		var next: Array
		if assumption=="peer":
			var moves := A.menu(g)
			var mix: Dictionary = arena.books.peer.lookup(g,moves,g.texture_cache)
			if mix.is_empty():
				error = "missing frozen reply"
				return NAN
			next = moves[P.pick(mix.p,Arena.M5.Search.stream(sub))]
		else:
			var a := arena.choose(g,assumption,sub)
			if not observe(a,"reply/"+assumption,sub):
				return NAN
			next = [a.action_type,a.amount]
		if not g.apply_action(next[0],next[1]):
			error = "illegal continuation"
			return NAN
	return float(g.players[seat].stack-before)/g.big_blind

func values(g: PokerRound, moves: Array, assumption: String, tag: String, n: int) -> Array:
	var rng := Arena.M5.Search.stream("chance/"+tag)
	var total := []
	total.resize(moves.size())
	total.fill(0.0)
	for i in n:
		var sample := generator.draw(g,rng,null,g.current_player_index)
		if sample.is_empty():
			error = "world missing"
			return []
		var h = sample[0]
		h.memoize = true
		for j in moves.size():
			var v := continuation(h,g.current_player_index,moves[j],assumption,tag+"/"+str(i))
			if not is_finite(v):
				return []
			total[j] += v/n
	return total

func evaluate(row: Dictionary, n: int, ref: String) -> Dictionary:
	calls = 0
	fallbacks = {}
	var g := Bank.restore(row)
	if g==null:
		return {}
	var moves := []
	for m in A.menu(g):
		moves.append([m[0],m[1]])
	var actions := {}
	var ext := []
	for id in arena.arms:
		var a := arena.choose(g,id,"risk/"+row.tag)
		if not observe(a,"root/"+id,row.tag):
			return {}
		if not row.high and Arena.M5.Book.costly(g,Points.paid(g,a)):
			ext.append(id)
		var move := [a.action_type,a.amount if a.action_type=="raise" else 0]
		if not moves.has(move):
			moves.append(move)
		actions[id] = [moves.find(move),a.analysis.get("final",[]) if arena.variants.has(id) else []]
	var tag: String = "value/"+ref+"/"+row.tag
	var choose := values(g,moves,ref,tag+"/selection",n)
	if choose.is_empty():
		return {}
	var best := choose.find(choose.max())
	var price := values(g,moves,ref,tag+"/pricing",n)
	if price.is_empty():
		return {}
	var losses := {}
	for id in actions:
		var item: Array = actions[id]
		var v: float = price[item[0]]
		if not item[1].is_empty():
			v = 0.0
			for j in item[1].size():
				v += price[j]*item[1][j]
		losses[id] = price[best]-v
	return {"tag":row.tag,"street":row.street,"natural":row.natural,"high":row.high,
		"extra_high":not ext.is_empty(),"extra_arms":ext,"opportunities":row.opportunities,
		"moves":moves,"actions":actions,"choice":choose,"best":best,"price":price,
		"losses":losses,"calls":calls,"fallbacks":fallbacks,"assumption":ref,"worlds_per_half":n}

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not arena.setup(job) or FileAccess.get_sha256(job.bank)!=job.sha:
		printerr("ERROR: unverified audit")
		quit(1)
		return
	var rows := FileAccess.get_file_as_string(job.bank).split("\n",false)
	var f := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(int(job.begin),int(job.end)):
		var row := evaluate(JSON.parse_string(rows[i]),int(job.worlds),job.ref)
		if row.is_empty() or error!="" or arena.error!="":
			printerr("ERROR: ",error," ",arena.error," at ",i)
			quit(1)
			return
		f.store_line(JSON.stringify(row,"",true,true))
	f.close()
	print("PASS independent pricing")
	quit()
