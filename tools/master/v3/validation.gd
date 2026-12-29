extends SceneTree
## Separate whole-deal streams for timing and hidden-card tests. Generate
## natural prefixes, then call only the locked candidate on the saved point.
const Bank := preload("res://tools/master/v3/bank.gd")
const Arena := Bank.Arena

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var candidate: GDScript = load(job.policy)
	var lines := FileAccess.get_file_as_string(job.bank).split("\n",false)
	var out := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(job.begin,job.end):
		var point: Dictionary = JSON.parse_string(lines[i % lines.size()])
		var g := Bank.restore(point)
		var s := g.current_player_index
		var tag: String = job.split + "/" + point.tag + "/" + str(i)
		var request := AiStrategy.candidate("m3","retained",candidate,Arena.seed_for("search/"+tag),
			Arena.seed_for("action/"+tag),int(job.samples),4,int(job.ms))
		var start := Time.get_ticks_usec()
		var a := AiDecision.decide_offline(g,s,request)
		var elapsed := Time.get_ticks_usec()-start
		if a.is_empty() or a.diagnostics.stop_reason.begins_with("invalid"):
			quit(1)
			return
		if job.ms<0:
			for j in g.players.size():
				if j==s:
					continue
				for k in 2:
					g.deck.cards.push_front(g.players[j].hole_cards[k])
					g.players[j].hole_cards[k] = g.deck.draw(1)[0]
				g.players[j].personality = {"name":"TightAggressive"}
				g.players[j].difficulty = "simple"
			g.deck.cards.reverse()
			var b := AiDecision.decide_offline(g,s,request)
			a.diagnostics.erase("elapsed_us")
			b.diagnostics.erase("elapsed_us")
			if a!=b or not Arena.valid_deck(g):
				printerr("ERROR: Hidden information ",tag)
				quit(1)
				return
		if not g.apply_action(a.action_type,a.amount):
			quit(1)
			return
		out.store_line(JSON.stringify({"tag":tag,"us":elapsed if job.ms>=0 else 0,
			"stop":a.diagnostics.stop_reason,"fallback":a.diagnostics.fallback_strategy!="",
			"action":a.action_type,"amount":a.amount,"worlds":a.analysis.get("worlds",0)}))
	out.close()
	print("PASS validation")
	quit()
