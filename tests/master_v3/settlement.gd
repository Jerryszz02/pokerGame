extends SceneTree
const M3 := preload("res://scripts/ai/master_v3/strategy.gd")
const World := M3.Search.World
const Bank := preload("res://tools/master/v3/bank.gd")
var failed := false
var worst := 0.0

func cards(s: String) -> Array:
	var result := []
	for label in s.split(" "):
		result.append(CardUtil.make_card("23456789TJQKA".find(label[0])+2,label[1]))
	return result

func river(bets: Array, stacks: Array) -> PokerRound:
	var g := Bank.start(bets.size(),50,"exact")
	g.stage = "river"
	g.community_cards = cards("2S 3H 7C 8D TS")
	g.current_player_index = 0
	g.current_bet = bets.max() * 20
	g.min_raise = 20
	for s in bets.size():
		var p: Dictionary = g.players[s]
		p.total_bet = bets[s]*20
		p.current_bet = p.total_bet
		p.stack = stacks[s]*20
		p.status = "active" if p.stack else "all_in"
		p.has_acted = false
	g.players[0].hole_cards = cards("AS AH")
	return g

func price(g: PokerRound, hands: Array, move: String, amount := 0, replies := []) -> float:
	var w := {"board":g.community_cards,"ranks":{},"seats":range(1,g.players.size()),"opponents":[]}
	for h in hands:
		w.opponents.append(cards(h))
	var sim := World.new()
	var v := sim.value(g,w,{"action_type":move,"amount":amount},1,0,null,replies)
	if not is_finite(v) or sim.replies != replies.size():
		failed = true
		printerr("Response mismatch ",move,sim.replies)
	return v

func check(v: float, expected: float) -> void:
	worst = maxf(worst,absf(v-expected))
	if not is_finite(v) or absf(v-expected)>0.01:
		printerr("EV ",v," expected ",expected)
		failed = true

func _initialize() -> void:
	var g := river([10,20],[40,0])
	check(price(g,["KH KC"],"call"),30)
	check(price(g,["7D 7H"],"call"),-10)
	check(price(g,["AD AC"],"call"),10)
	check(price(g,["7D 7H"],"fold"),0)
	check(0.25*price(g,["KH KC"],"call")+0.75*price(g,["7D 7H"],"call"),0)
	# Short player wins 15, hero wins the remaining 30. Net after call = 20.
	check(price(river([10,20,5],[40,0,0]),["KH KC","7D 7H"],"call"),20)
	check(price(river([10,40],[10,0]),["KH KC"],"call"),30)
	g = river([10,10],[40,40])
	for target in [220,300,400,600]:
		var win := price(g,["KH KC"],"raise",target,[[1,"call",0]])
		var fold := price(g,["KH KC"],"raise",target,[[1,"fold",0]])
		check(win*0.6+fold*0.4,20+0.6*(target-200)/20.0)
	check(price(g,["KH KC"],"check",0,[[1,"check",0]]),20)
	check(price(g,["KH KC"],"all_in",0,[[1,"call",0]]),60)
	# Five responders, then a full re-raise and short all-in. Seat one owes
	# another call even after responding to the initial raise.
	g = river([10,10,10,10,10,10],[40,40,40,13,40,40])
	var holes := ["KH KC","QH QC","JH JC","4D 4C","5S 5H"]
	check(price(g,holes,"raise",300,[[1,"call",0],[2,"raise",400],[3,"all_in",0],
		[4,"fold",0],[5,"fold",0],[0,"call",0],[1,"call",0],[2,"call",0]]),99)
	check(price(g,holes,"raise",300,[[1,"fold",0],[2,"fold",0],[3,"fold",0],
		[4,"fold",0],[5,"fold",0]]),60)
	var result := AiDecision.decide_offline(g,0,AiStrategy.candidate("m3","v1",M3,123,456,25,4))
	if not result.analysis.get("verified",false):
		failed = true
		printerr(result)
	print("Max error BB ",worst)
	quit(int(failed))
