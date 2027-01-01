extends SceneTree
const Candidate := preload("res://scripts/ai/master_v5/strategy.gd")
const S := Candidate.Search
const World := S.World
const A := Candidate.A
const Sampler := preload("res://tools/master/v5/sampler.gd")
var sampler := Sampler.new()
var book := Candidate.Book.new()
var failed := false
var calls := 0

func check(test: bool, msg: String) -> void:
	if not test:
		if not failed:
			printerr("ERROR: ",msg)
		failed = true

func ask(g: PokerRound, mode: String, id: int) -> Dictionary:
	if not Candidate.configure(mode,book,book):
		return {}
	var req := AiStrategy.candidate("m5","m5.1",Candidate,88470+id,425831+id,17,4,-1)
	var result := AiDecision.decide_offline(g,g.current_player_index,req)
	if result.is_empty() or Candidate.error!="" or result.diagnostics.fallback_strategy!="":
		printerr("ERROR: ",Candidate.error," ",result)
		failed = true
		return {}
	calls += 1
	return {"move":[result.action_type,result.amount],"analysis":result.analysis}

func test_key(g, i: int) -> void:
	var s: int = g.current_player_index
	var snap := AiTurnWorker.make_snapshot(g,s)
	var known: Array = g.community_cards+g.players[s].hole_cards
	var generator := World.new()
	var rng := S.stream("posterior/"+str(i))
	var sample := generator.draw(snap,rng,book,s)
	check(not sample.is_empty(),generator.error)
	if failed:
		return
	var w = sample[0]
	var cards: Array = w.deck.cards+w.community_cards
	for p in w.players:
		cards.append_array(p.hole_cards)
	var unique := {}
	for c in cards:
		unique[CardUtil.card_key(c)] = true
	check(unique.size()==52 and cards.size()==52 and w.players[s].hole_cards==g.players[s].hole_cards,"collision")
	check(A.menu(w)==A.menu(g) and A.keys(w,A.menu(w))==A.keys(g,A.menu(g)),"public reconstruction")
	for p in g.players:
		p.name = "other"
		p.personality = {}
		p.difficulty = "medium"
		p.last_action_note = "changed"
	var before := ask(g,"F",i)
	if failed:
		return
	check(before.analysis.worlds==16 and before.analysis.status=="searched","missing complete batch")
	g.deck.cards = World.shuffled(known,S.stream("replace/"+str(i)))
	for j in g.players.size():
		if j != s:
			g.players[j].hole_cards = g.deck.draw(2)
			g.players[j].name = "evaluation_"+str(j)
			g.players[j].difficulty = "hard"
			g.players[j].personality = {"name":"Rock"}
	g.deck.cards.reverse()
	var after := ask(g,"F",i)
	check(before==after,"hidden information "+str(i))
	for variant in ["U","T","S","no_range","no_root","no_follow","swap_reply","early","local","local_alt"]:
		var a := ask(g,variant,i)
		if failed:
			return
		if variant=="S":
			check(a.analysis.worlds==16 and a.analysis.source=="uniform","disabled learning")
		if variant in ["T","U"]:
			check(a.analysis.worlds==0,"table-only contamination")
		if variant=="early":
			check(a.move==before.move and a.analysis.final==before.analysis.final,"cached mode")
	check(g.apply_action(after.move[0],after.move[1]),"illegal answer")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		for n in range(2,7):
			for bb in [50,100]:
				book.tables["%d-%d"%[n,bb]] = {}
	else:
		check(not book.install(args[0],"changed"),"bad manifest accepted")
		check(book.install(args[0],args[1]),book.error)
	for n in range(2,7):
		for d in [50,100]:
			for k in 4:
				if failed:
					quit(1)
					return
				var i: int = 1000*n+5*d+k
				var g = sampler.deal(n,d,"case/"+str(i),i)
				if n>2:
					check(g.apply_action("fold"),"fold")
				if k!=0:
					check(g.apply_action("raise",73),"off-grid")
				while g.stage!=A.STREETS[k]:
					if not g.apply_action("call" if g.get_to_call(g.current_player_index)>0 else "check"):
						quit(1)
						return
				test_key(g,i)
	if not failed:
		print("PASS search ",calls," decisions")
	quit(int(failed))
