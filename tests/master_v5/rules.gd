extends SceneTree
const Grid := preload("res://tools/master/v5/grid.gd")
const T := Grid.T
const A := T.A
const L := T.Ledger
var grid := Grid.new()
var checks := 0
var failed := false
var worst := 0.0

func check(test: bool, reason: String) -> void:
	checks += 1
	if not test:
		if not failed:
			printerr("Failed: ",reason)
		failed = true

func close(x: float, y: float) -> void:
	worst = maxf(worst,absf(x-y))
	check(is_finite(x) and absf(x-y)<1e-8,"wrong value "+str([x,y]))

func boundary() -> void:
	for first in [true,false]:
		var e := {"street":"preflop","increased_current_bet":true,"all_in":false,"big_blind":20,
			"bet_before":20,"pot_before":100,"to_call_before":20}
		var sizes := [40,50,60,80,120,200] if first else [60,80,110,140,200,260]
		for j in sizes.size():
			for diff in [-1,0,1]:
				e.raise_to = sizes[j]+diff
				var code := A.size_code(e,0 if first else 1,20)
				check(code == ("r" if first else "b")+str(j+int(diff>0)), "boundary")
	var g := grid.sampler.deal(3,50,"interp",0)
	var menu := A.menu(g)
	var p := T.P.uniform(menu.size())
	var event := {"increased_current_bet":true,"all_in":false,"raise_to":41}
	var like := A.likelihood(g,menu,p,event)
	check(like[1] == "interpolated","interpolation")
	close(like[0],p[2])
	event.raise_to = 300
	check(A.likelihood(g,menu,p,event)[1] == "extrapolated","extrapolation")
	var short = grid.sampler.deal(3,50,"short",0)
	short.players[2].stack = 35
	check(short.apply_action("raise",40) and short.apply_action("call") and short.apply_action("all_in"),"short")
	check(A.menu(short) == [["fold",0,"f"],["call",0,"c"]],"not reopened")

func river() -> void:
	var g = grid.sampler.deal(2,50,"river",0)
	g.stage = "river"
	g.community_cards = g.deck.draw(5)
	g.current_player_index = 0
	var hero: Array = g.players[0].hole_cards
	var deck := CardUtil.without_known(CardUtil.full_deck(),hero+g.community_cards)
	g.players[0].total_bet = 200
	g.players[0].current_bet = 200
	g.players[0].stack = 200
	g.players[1].total_bet = 800
	g.players[1].current_bet = 800
	g.players[1].stack = 0
	g.players[1].status = "all_in"
	g.current_bet = 800
	var own := HandEvaluator.evaluate(hero+g.community_cards)
	var expected := 0.0
	for a in deck.size():
		for b in a:
			var h = g.fork()
			h.memoize = false
			var pair := [deck[a],deck[b]]
			h.players[1].hole_cards = pair
			var rank := HandEvaluator.compare_results(own,HandEvaluator.evaluate(pair+g.community_cards))
			check(A.menu(h).size() == 2 and h.apply_action("call") and h.stage == "hand_over","river call")
			close(h.players[0].stack/20.0,20.0*(rank+1))
			close(h._refunds[0].amount,400)
			expected += (20.0*(rank+1)-10.0)/990.0
	var search := preload("res://scripts/ai/master_v5/search.gd").new()
	search.allow_exact = true
	var reports := []
	var callback := func(p,stats):
		reports.append([p,stats])
		return true
	search.solve(g,A.menu(g),[0.5,0.5],8,callback)
	check(search.error=="" and reports.size()==1,"exact search failed")
	if reports.size()==1:
		var stats: Dictionary = reports[0][1]
		check(stats.exact and stats.worlds==990 and stats.ess==990,"river combinations")
		close(stats.values[0],0)
		close(stats.values[1],expected)
	var s = grid.sampler.deal(3,50,"side",0)
	s.players[0].stack = 100
	s.players[1].stack = 190
	s.players[2].stack = 280
	s.deck.cards = []
	for rank in range(10,15):
		s.deck.cards.append(CardUtil.make_card(rank,"S"))
	var rest := CardUtil.without_known(CardUtil.full_deck(),s.deck.cards)
	for i in 3:
		s.players[i].hole_cards = [rest[2*i],rest[2*i+1]]
	check(s.apply_action("all_in") and s.apply_action("all_in") and s.apply_action("call"),"side pot")
	check(s.side_pots.size()==2 and s.side_pots[0].winner_indices.size()==3,"split")
	for i in 3:
		close(s.players[i].stack,100*(i+1))

# Compare the complete check/fold/call subgame with the sum under an
# asymmetric proposal. Every terminal goes through the stock round.
func reduced(g, seat: int, weighted: bool) -> float:
	if g.stage == "hand_over":
		return (g.players[seat].stack-1000)/20.0
	var actions := A.menu(g)
	var count := 2 if actions[0][0] == "fold" else 1
	var ev := 0.0
	for j in count:
		var child = g.fork()
		child.memoize = weighted
		check(child.apply_action(actions[j][0]),"reduced child")
		var truth := 1.0/count
		var q := (0.1 if j == 0 else 0.9) if weighted and count == 2 else truth
		ev += q*(truth/q)*reduced(child,seat,weighted)
	return ev

func _initialize() -> void:
	boundary()
	river()
	var summary := {}
	var deals := 0
	var core := 0
	for n in range(2,7):
		var g := grid.sampler.deal(n,50,"reduced/"+str(n),0)
		for i in n:
			close(reduced(g,i,true),reduced(g,i,false))
		for bb in [50,100]:
			var inv := grid.partition(n,bb)
			check(grid.error == "",grid.error)
			deals += inv.deals.size()
			core += inv.core.size()
			summary[str(n)+"/"+str(bb)] = [inv.deals.size(),inv.core.size(),JSON.stringify(inv).sha256_text()]
	check(deals == 6760 and core == 16900,"inventory")
	var p := T.P.uniform(2)
	var d := L.delta(p,[2,-2],[1.0,1.0])
	var root := {}
	L.add_root(root,"k",d)
	L.add_root(root,"k",d.duplicate())
	var row := L.commit(PackedFloat64Array(),root.k,0)
	check(L.policy(row,true)==p and L.policy(row)[0]==1.0,"first average")
	close(row[L.CF2],4)
	row = L.commit(row,d,0)
	check(row[L.ROOTS]==2 and row[L.BATCHES]==1,"duplicate batch")
	close(L.ess(row,L.AVG),1.8)
	if not failed:
		print("PASS ",JSON.stringify({"checks":checks,"error":worst,"inventory":summary},"",true,true))
	quit(int(failed))
