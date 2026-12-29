extends SceneTree
## Public traces and post-decision diagnostics are assembled by the harness.
const Strategy := preload("res://scripts/ai/master_v4/strategy.gd")
const Map := Strategy.Map
const Bank := preload("res://tools/master/v3/bank.gd")
const Trace := preload("res://tools/master/v3/paired_trace.gd")
const R9 := preload("res://scripts/ai/master_v3/pinned.gd")

class Arena extends Trace.TraceArena:
	var arms := {}
	var tables := {}
	var blank := Map.new()

	func setup(job: Dictionary) -> bool:
		arms = job.arms
		config.table = job.get("table",false)
		config.time_ms = int(job.get("ms",-1))
		config.timed = config.time_ms>=0
		config.reuse = not config.timed
		config.clocks.hard = 600 if config.time_ms==1200 else config.time_ms
		for spec in arms.values():
			var path: String = spec.get("file","")
			if path.is_empty():
				if spec.root or spec.follow:
					return false
				continue
			var key := path+"#"+str(int(spec.get("reader",0)))
			if not tables.has(key):
				var library := Map.new()
				if FileAccess.get_sha256(path)!=spec.sha or not library.load_table(path,job.get("shard","4p-50bb")):
					return false
				if spec.has("reader"):
					if int(spec.reader)<1 or int(spec.reader)>=library.version:
						return false
					library.version = int(spec.reader)
				tables[key] = library
		return true

	func request(id: String, sample: int, action: int) -> AiStrategy:
		if id=="r9":
			return AiStrategy.candidate(id,"m3-mixed",R9,sample,action,73,4,config.time_ms)
		if not arms.has(id):
			return super.request(id,sample,action)
		var spec: Dictionary = arms[id]
		var key := str(spec.get("file",""))+"#"+str(int(spec.get("reader",0)))
		Strategy.install(tables.get(key,blank),spec.root,spec.follow,spec.search)
		return AiStrategy.candidate("m4","dev",Strategy,sample,action,73,4,config.time_ms)

func choose(arena: Arena, g: PokerRound, tag: String, id: String) -> Dictionary:
	var req := arena.request(id,Bank.Arena.seed_for("search/"+tag),Bank.Arena.seed_for("choice/"+tag))
	var a := AiDecision.decide_offline(g,g.current_player_index,req)
	if a.is_empty() or a.diagnostics.fallback_strategy!="" or a.diagnostics.stop_reason.begins_with("invalid"):
		return {}
	a.diagnostics.erase("elapsed_us")
	return a

func hidden(arena: Arena, point: Dictionary, i: int) -> Dictionary:
	var g := Bank.restore(point)
	var tag: String = point.tag+"/privacy/"+str(i)
	var a := choose(arena,g,tag,"candidate")
	var seen := {}
	for j in g.players.size():
		if g.current_player_index!=j:
			var before: Array = g.players[j].hole_cards
			g.players[j].hole_cards = g.deck.draw(2)
			g.deck.cards.append_array(before)
			g.players[j].name = "changed"
			g.players[j].difficulty = "simple"
			g.players[j].personality = {"name":"Rock"}
			g.players[j].last_action_note = "replaced"
			g.players[j].hand_result = {"rank":9}
			seen[j] = true
	for event in g.public_action_history:
		event.experimental_tag = "metadata"
	g.deck.cards.reverse()
	var b := choose(arena,g,tag,"candidate")
	if a.is_empty() or a!=b or not Bank.Arena.valid_deck(g) or not g.apply_action(a.action_type,a.amount):
		return {}
	return {"id":i,"changed":seen.size(),"digest":JSON.stringify(a,"",true,true).sha256_text()}

func diagnostic(arena: Arena, point: Dictionary) -> Dictionary:
	var g := Bank.restore(point)
	var row := {"tag":point.tag,"picks":{}}
	for id in arena.arms:
		var a := choose(arena,g,point.tag,id)
		if a.is_empty():
			return {}
		var info: Dictionary = a.analysis
		var opts := Map.options(g)
		if opts.slots!=info.slots or info.final.size()!=opts.actions.size():
			return {}
		for dist in [info.final,info.p,info.prior]:
			if dist.min()<0.0 or absf(dist.reduce(func(x,y):return x+y)-1.0)>1e-8:
				return {}
		var index := Map.nearest(opts,a)
		if index<0 or a.amount!=opts.actions[index].amount or info.final[index]<=0:
			return {}
		row.picks[id] = {"move":[a.action_type,a.amount],"slot":index,
			"risk":Bank.expensive(g,a),"info":info}
	return row

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var arena := Arena.new()
	if not arena.setup(job):
		printerr("ERROR: missing table or manifest")
		quit(1)
		return
	var points := PackedStringArray()
	if job.has("bank"):
		points = FileAccess.get_file_as_string(job.bank).split("\n",false)
	var out := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(job.begin,job.end):
		var row: Dictionary
		if points.is_empty():
			arena.lines = {}
			var deal := arena.deal(job.split,i,job.n,job.bb,job.pool,job.get("style",Bank.Arena.STYLES[i%5]))
			row = arena.group(deal,job.controls+job.arms.keys())
			if not row.is_empty():
				row.trace = arena.lines
				row.table = arena.config.table
		else:
			var point: Dictionary = JSON.parse_string(points[i%points.size()])
			row = hidden(arena,point,i) if job.get("hidden",false) else diagnostic(arena,point)
		if row.is_empty() or arena.error!="":
			printerr("ERROR: invalid group ",i," ",arena.error)
			quit(1)
			return
		out.store_line(JSON.stringify(row,"",true,true))
	out.close()
	print("PASS development")
	quit()
