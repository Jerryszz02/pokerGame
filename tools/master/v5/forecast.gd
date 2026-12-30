extends SceneTree
## Evaluate a range forecast from an observer's snapshot before scoring it
## against the actual held-out development hand and the next action.
const Arena := preload("res://tools/master/v5/arena.gd")
const Bank := preload("res://tools/master/v3/bank.gd")
const Search := Arena.M5.Search
const A := Search.A
const P := Search.P
var arena := Arena.new()

static func price(g: PokerRound, move: Array) -> float:
	var seat := g.current_player_index
	var p: Dictionary = g.players[seat]
	if move[0]=="raise":
		return float(move[1]-p.current_bet)/g.big_blind
	if move[0]=="all_in":
		return float(p.stack)/g.big_blind
	return float(mini(p.stack,g.get_to_call(seat)) if move[0]=="call" else 0)/g.big_blind

func predict(snapshot: PokerRound, observer: int, tag: String, n: int) -> Dictionary:
	var generator := Search.World.new()
	var rng := Search.stream("predict/"+tag)
	var actor := snapshot.current_player_index
	var holdings := {}
	for i in snapshot.players.size():
		if i!=observer:
			holdings[i] = {}
	var actions := PackedFloat64Array()
	var moves := A.menu(snapshot)
	actions.resize(moves.size())
	var sum := 0.0
	var square := 0.0
	var unknown := 0
	for _i in n:
		var sampled := generator.draw(snapshot,rng,arena.books.subject,observer)
		if sampled.is_empty():
			return {}
		var world = sampled[0]
		var w: float = sampled[1]
		sum += w
		square += w*w
		var mix: Dictionary = arena.books.subject.lookup(world,moves,world.texture_cache)
		if mix.is_empty():
			return {}
		unknown += int(mix.source=="uniform")
		for j in moves.size():
			actions[j] += w*mix.p[j]
		for seat in holdings:
			var c := A.Cards.category(world.players[seat].hole_cards)
			holdings[seat][c] = holdings[seat].get(c,0.0)+w
	for seat in holdings:
		for key in holdings[seat]:
			holdings[seat][key] /= sum
	var size := 0.0
	for j in moves.size():
		actions[j] /= sum
		size += actions[j]*price(snapshot,moves[j])
	return {"moves":moves,"holdings":holdings,"actions":actions,"size":size,
		"ess":sum*sum/square,"unknown":unknown,"unassigned":generator.fallback}

static func brier(probs: Dictionary, actual: String) -> float:
	var score: float = 1-2*probs.get(actual,0.0)
	for x in probs.values():
		score += x*x
	return score

func score(row: Dictionary, count: int) -> Dictionary:
	var g := Bank.restore(row)
	var actor := g.current_player_index
	var observer := (actor+1)%g.players.size()
	var snap := AiTurnWorker.make_snapshot(g,observer)
	snap.current_player_index = actor
	var forecast := predict(snap,observer,row.tag,count)
	if forecast.is_empty():
		return {}
	var mix: Dictionary = arena.books.peer.lookup(g,forecast.moves,{})
	var actual := P.pick(mix.p,Search.stream("answer/"+str(row.tag)))
	var action_score := 0.0
	for j in forecast.moves.size():
		action_score += pow(forecast.actions[j]-float(j==actual),2)
	var truth := A.Cards.category(g.players[actor].hole_cards)
	var size_error := absf(forecast.size-price(g,forecast.moves[actual]))
	var folded := []
	for seat in forecast.holdings:
		if g.players[seat].status=="folded":
			var c := A.Cards.category(g.players[seat].hole_cards)
			folded.append([c,brier(forecast.holdings[seat],c),forecast.holdings[seat].get(c,0)])
	if not g.apply_action(forecast.moves[actual][0],forecast.moves[actual][1]):
		return {}
	return {"tag":row.tag,"hand":truth,"street":row.street,"holding_brier":brier(forecast.holdings[actor],truth),
		"action_brier":action_score,"size_error_bb":size_error,"ess":forecast.ess,
		"no_table":forecast.unknown,"range_fallback":forecast.unassigned,"folded":folded}

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not arena.setup(job) or FileAccess.get_sha256(job.bank)!=job.sha:
		quit(1)
		return
	var rows := FileAccess.get_file_as_string(job.bank).split("\n",false)
	var out := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(int(job.begin),int(job.end)):
		var result := score(JSON.parse_string(rows[i]),int(job.worlds))
		if result.is_empty():
			quit(1)
			return
		out.store_line(JSON.stringify(result,"",true,true))
	out.close()
	print("PASS forecast")
	quit()
