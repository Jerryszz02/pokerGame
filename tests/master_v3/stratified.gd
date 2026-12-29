extends SceneTree
const Bank := preload("res://tools/master/v3/bank.gd")
const Trial := preload("res://scripts/ai/master_v3/stratified.gd")
const Cards := preload("res://scripts/ai/master_v3/stratified_board.gd")
const Reply := preload("res://scripts/ai/master_v3/stratified_reply.gd")
const Fixed := preload("res://scripts/ai/master_v3/pinned.gd")

class Disabled extends Trial:
	func mask() -> int:
		return 0

func check_batch(g: PokerRound, seed_value: int, n: int) -> bool:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var original := rng.state
	var both := Trial.Design.new(g,rng,n,Trial.BOARD | Trial.REPLY)
	var cards := Trial.Design.new(g,rng,n,Trial.BOARD)
	var responses := Trial.Design.new(g,rng,n,Trial.REPLY)
	if original!=rng.state:
		return false
	for i in n:
		var w := Trial.Rollout.sample(g,rng)
		var just_cards := w.duplicate(true)
		var just_responses := w.duplicate(true)
		var initial: Array = w.board.duplicate()
		both.prepare(w)
		cards.prepare(just_cards)
		responses.prepare(just_responses)
		if w.board!=just_cards.board or w.draws!=just_responses.draws or just_responses.board!=initial or not just_cards.draws.is_empty():
			return false
		if w.board.slice(0,g.community_cards.size())!=g.community_cards:
			return false
		var all: Array = w.board + g.players[g.current_player_index].hole_cards
		for pair in w.opponents:
			all.append_array(pair)
		var unique := {}
		for card in all:
			unique[CardUtil.card_key(card)] = true
		if unique.size()!=all.size():
			return false
		var before := w.duplicate(true)
		both.prepare(w)
		if before!=w or both.index!=i+1:
			return false
	for draws in both.columns.values():
		var used := {}
		for value in draws:
			if value<0 or value>=1:
				return false
			used[floori(value*n)] = true
		if used.size()!=n:
			return false
	return both.columns.size()==5-g.community_cards.size()+2*g.players.size()

func decide(g: PokerRound, strategy: GDScript, sample: int) -> Dictionary:
	var request := AiStrategy.candidate("master_v3","test",strategy,sample,33123+sample,73,4)
	var result := AiDecision.decide_offline(g,g.current_player_index,request)
	result.diagnostics.erase("elapsed_us")
	return result

func _initialize() -> void:
	var stages := {}
	var batches := 0
	var decisions := 0
	for n in range(2,7):
		var g := Bank.start(n,50,"strata/%d"%n)
		var last := ""
		while g.stage!="hand_over":
			var s := g.current_player_index
			if g.stage!=last:
				last = g.stage
				stages[last] = true
				for size in [6,24,37]:
					batches += 1
					if not check_batch(g,7051+batches,size):
						printerr("Invalid marginal, blocker or common draw")
						quit(1)
						return
				if last=="preflop":
					if not g.apply_action("raise",220):
						quit(1)
						return
					s = g.current_player_index
				var snap := decide(g,Fixed,batches)
				if snap!=decide(g,Disabled,batches):
					printerr("Disabling both switches changed the replay")
					quit(1)
					return
				for policy in [Trial,Cards,Reply]:
					var a := decide(g,policy,batches)
					for j in n:
						if j!=s:
							for k in 2:
								g.deck.cards.push_front(g.players[j].hole_cards[k])
								g.players[j].hole_cards[k] = g.deck.draw(1)[0]
					g.deck.cards.reverse()
					if a!=decide(g,policy,batches) or a.diagnostics.fallback_strategy!="" or a.diagnostics.stop_reason.begins_with("invalid"):
						printerr("Hidden information or invalid result")
						quit(1)
						return
					decisions += 1
			if not g.apply_action("call" if g.get_to_call(s)>0 else "check"):
				quit(1)
				return
	if stages.size()!=4:
		quit(1)
		return
	print("PASS paired strata ",batches," batches, ",decisions," hidden swaps")
	quit()
