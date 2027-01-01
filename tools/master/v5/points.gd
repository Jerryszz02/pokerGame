extends SceneTree
## Development banks use independent root deals. A single decision is
## selected before any test action. Only public prefixes enter new worlds.
const Arena := preload("res://tools/master/v5/arena.gd")
const Bank := preload("res://tools/master/v3/bank.gd")
const M5 := Arena.M5
const Book := M5.Book
const A := Book.A
const P := Book.P
var arena := Arena.new()

static func paid(g: PokerRound, a: Dictionary) -> int:
	var p: Dictionary = g.players[g.current_player_index]
	if a.action_type=="raise":
		return a.amount-p.current_bet
	if a.action_type=="all_in":
		return p.stack
	if a.action_type=="call":
		return mini(p.stack,g.get_to_call(g.current_player_index))
	return 0

func point(job: Dictionary, i: int) -> Dictionary:
	var n := int(job.n)
	var bb := int(job.bb)
	var tag := "m5/dev/%s/%d/%d/%d"%[job.split,n,bb,i]
	var g := Bank.start(n,bb,tag)
	var rng := M5.Search.stream("line/"+tag)
	var line := []
	var stages := []
	var desired: String = job.get("street","")
	var options := []
	while g.stage!="hand_over":
		var moves := A.menu(g)
		var move: Array
		# Extra street samples use a disclosed passive prefix. They never
		# enter the natural frequency denominator.
		if desired!="" and A.STREETS.find(g.stage)<A.STREETS.find(desired):
			move = moves[int(g.get_to_call(g.current_player_index)>0)]
		else:
			var p := P.uniform(moves.size())
			if job.get("policy","")!="":
				var mix: Dictionary = arena.books[job.policy].lookup(g,moves,{})
				if mix.is_empty():
					return {}
				p = mix.p
			move = moves[P.pick(p,rng)]
		if desired=="" or desired==g.stage:
			options.append(line.size())
		line.append([move[0],move[1]])
		stages.append(g.stage)
		if not g.apply_action(move[0],move[1]):
			return {}
	var index: int = options[rng.randi_range(0,options.size()-1)]
	var row := {"tag":tag,"n":n,"bb":bb,"index":index,"line":line.slice(0,index),
		"street":stages[index],"natural":desired=="","opportunities":options.size()}
	g = Bank.restore(row)
	if g==null or g.stage!=stages[index]:
		return {}
	row.high = Book.costly(g)
	row.facing = row.high
	if job.get("reference",false):
		for id in ["r9","hard"]:
			var a := arena.choose(g,id,"references/"+tag)
			if a.is_empty() or a.diagnostics.fallback_strategy!="":
				return {}
			row[id] = [a.action_type,a.amount]
			row.high = row.high or Book.costly(g,paid(g,a))
	return row

func predict(g: PokerRound, id: String, tag: String) -> Dictionary:
	var index := g.current_player_index
	var before := arena.choose(g,id,tag)
	if before.is_empty():
		return {}
	var move := [before.action_type,before.amount]
	var a: Dictionary = before.analysis
	var result := {"move":move,"us":before.us,"stop":before.diagnostics.stop_reason,
		"forced":before.diagnostics.fallback_strategy!="","source":a.get("source","control"),
		"status":a.get("status","direct"),"worlds":a.get("worlds",0),"final":a.get("final",[]),
		"ess":a.get("ess",0),"risk":Book.costly(g,paid(g,before))}
	# The referee may declare a high-cost point based on another player's
	# answer. Never pass that label into the decision. Check support afterward.
	result.strict = false
	result.lookup = ""
	if arena.variants.has(id) and result.source in ["fine","middle","coarse"]:
		var keys := A.keys(g,A.menu(g))
		var key: String = keys[Book.LEVEL.find(result.source)]
		var cell := key.get_slice("/",1)+"-"+key.get_slice("/",2)
		var book = arena.books[arena.variants[id].book]
		var support: Array = book.tables[cell][key]
		result.strict = support[1]
		result.lookup = key
	if not g.get_legal_actions(index).actions.has(move[0]):
		return {}
	return result

func examine(job: Dictionary, row: Dictionary, i: int) -> Dictionary:
	var g := Bank.restore(row)
	if g==null or g.stage!=row.street:
		return {}
	var tag: String = "exam/"+job.split+"/"+str(i)+"/"+row.tag
	if job.split=="coverage":
		tag = "risk/"+row.tag
	var s := g.current_player_index
	var result := {"tag":row.tag,"street":row.street,"high":row.high,"natural":row.natural,
		"opportunities":row.opportunities,"actions":{},"key":A.keys(g,A.menu(g))[0]}
	for id in job.arms:
		var a := predict(g,id,tag)
		if a.is_empty():
			return {}
		result.actions[id] = a
		if job.get("hidden",false):
			var rng := M5.Search.stream("replace/"+tag)
			g.deck.cards = M5.Search.World.shuffled(g.players[s].hole_cards+g.community_cards,rng)
			for j in g.players.size():
				var p: Dictionary = g.players[j]
				p.name = "label"+str(j)
				p.personality = {"name":"LooseAggressive"}
				p.last_action_note = "evaluation"
				p.hand_result = {"rank":9}
				if j!=s:
					p.difficulty = "medium"
					p.hole_cards = g.deck.draw(2)
			g.deck.cards.reverse()
			var b := predict(g,id,tag)
			b.erase("us")
			var compare := a.duplicate()
			compare.erase("us")
			if b!=compare or not Arena.valid_deck(g):
				arena.error = "hidden state changed decision"
				return {}
		var restored := Bank.restore(row)
		if not restored.apply_action(a.move[0],a.move[1]):
			return {}
	return result

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not arena.setup(job):
		printerr("ERROR: ",arena.error)
		quit(1)
		return
	var points := PackedStringArray()
	if job.has("bank"):
		if FileAccess.get_sha256(job.bank)!=job.sha:
			quit(1)
			return
		points = FileAccess.get_file_as_string(job.bank).split("\n",false)
	var f := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(int(job.begin),int(job.end)):
		var row: Dictionary
		if job.has("bank"):
			row = examine(job,JSON.parse_string(points[i]),i)
		else:
			row = point(job,i)
		if row.is_empty() or not arena.error.is_empty():
			printerr("ERROR: ",i," ",arena.error)
			quit(1)
			return
		f.store_line(JSON.stringify(row,"",true,true))
	f.close()
	print("PASS independent points")
	quit()
