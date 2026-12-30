extends SceneTree
## Standalone research table. No product profile, opponent module or network.
const M5 := preload("res://scripts/ai/master_v5/strategy.gd")
const Round := M5.Search.World.Round
const Book := M5.Book

class Clock:
	var sample_rng := RandomNumberGenerator.new()
	var action_rng := RandomNumberGenerator.new()
	var _time_ms := -1
	var max_samples := 991
	var start := Time.get_ticks_usec()
	var samples := 0
	var last := {}
	func checkpoint(choice: Dictionary, count: int, _depth: int) -> bool:
		if count<=samples or count>max_samples or (_time_ms>=0 and Time.get_ticks_usec()-start>=_time_ms*1000):
			return false
		last = choice
		samples = count
		return true

func agent(g: PokerRound, tag: String, mode: String, active, ms: int) -> Array:
	if not M5.configure(mode,active):
		return []
	var s := g.current_player_index
	var hands := []
	for i in g.players.size():
		hands.append(g.players[i].hole_cards if i==s else [])
	var visible := M5.Search.World.copy_public(g,hands,[])
	var budget := Clock.new()
	budget.sample_rng = M5.Search.stream("search/"+tag)
	budget.action_rng = M5.Search.stream("action/"+tag)
	budget._time_ms = ms
	var direct := M5.new().decide(visible,s,budget)
	if M5.error!="":
		return []
	var move := direct if not direct.is_empty() else budget.last
	return [] if move.is_empty() else [move.action_type,move.amount]

func human(g: PokerRound) -> Array:
	var moves := M5.A.menu(g)
	for i in moves.size():
		printerr(i+1,"  ",moves[i][0]," ",moves[i][1] if moves[i][1] else "")
	while true:
		var input := OS.read_string_from_stdin()
		if input.is_empty() or input.strip_edges()=="q":
			return []
		var j := input.to_int()-1
		if j>=0 and j<moves.size():
			return moves[j]

	return []

func deal(n: int, depth: int, tag: String, book, mode: String, interactive: bool, ms: int) -> Dictionary:
	var rng := M5.Search.stream(tag)
	var g := Round.new()
	g.deck.rng.seed = rng.randi()
	g.deck.shuffle()
	var stacks := []
	var hands := []
	for i in n:
		stacks.append(depth*20)
		hands.append(g.deck.draw(2))
	g.begin(stacks,rng.randi_range(0,n-1),hands,g.deck.cards)
	var line := []
	if interactive:
		printerr("Seat 0  ",CardUtil.labels(hands[0]),"  button ",g.button_index)
	while g.stage!="hand_over":
		var s := g.current_player_index
		if interactive:
			printerr(g.stage,"  ",CardUtil.labels(g.community_cards),"  pot ",g.total_pot(),
				"  stack ",g.players[0].stack,"  to call ",g.get_to_call(s))
		var move := human(g) if interactive and s==0 else agent(g,tag+"/"+str(line.size()),mode,book,ms)
		if move.is_empty() or not g.apply_action(move[0],move[1]):
			return {}
		var event: Dictionary = g.public_action_history.back()
		line.append([s,event.street,move[0],event.paid])
		if interactive:
			printerr("Seat ",s,"  ",move[0],"  paid ",event.paid)
	var net := []
	var sum := 0
	for p in g.players:
		net.append(p.stack-depth*20)
		sum += p.stack
	if sum!=n*depth*20:
		return {}
	return {"net":net,"board":CardUtil.labels(g.community_cards),"actions":line}

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size()<2:
		printerr("Usage: Godot --headless -- BOOK SHA [seats depth mode play|test]")
		quit(1)
		return
	var book := Book.new()
	if not book.install(args[0],args[1]):
		printerr("ERROR: ",book.error)
		quit(1)
		return
	var n := args[2].to_int() if args.size()>2 else 4
	var depth := args[3].to_int() if args.size()>3 else 50
	var mode := args[4] if args.size()>4 else "F"
	var interactive := args.size()>5 and args[5]=="play"
	if n<2 or n>6 or depth not in [50,100] or mode not in ["U","T","S","F","local"]:
		quit(1)
		return
	var tag := str(Time.get_ticks_usec()) if interactive else "offline/%d/%d"%[n,depth]
	var row := deal(n,depth,tag,book,mode,interactive,900 if interactive else -1)
	if row.is_empty():
		quit(1)
		return
	print("PASS ",JSON.stringify(row))
	quit()
