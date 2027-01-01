extends RefCounted
const Cards := preload("res://scripts/ai/master_v5/cards.gd")
const VERSION := "m5.1"
const STREETS := ["preflop","flop","turn","river"]

static func bucket(x: float, edges: Array) -> int:
	for i in edges.size():
		if x <= edges[i]:
			return i
	return edges.size()

static func menu(g: PokerRound) -> Array:
	var i := g.current_player_index
	var legal := g.get_legal_actions(i)
	var call := g.get_to_call(i)
	var moves := []
	if call:
		moves.append(["fold",0,"f"])
		moves.append(["call",0,"c"])
	else:
		moves.append(["check",0,"x"])
	if "raise" in legal.actions:
		var pot := g.total_pot() + call
		var previous := -1
		for size in [[legal.min_raise_to,"m"],[g.current_bet+roundi(0.55*pot),"h"],[g.current_bet+pot,"p"]]:
			var target := maxi(size[0],legal.min_raise_to)
			if target != previous and target < legal.max_raise_to:
				moves.append(["raise",target,size[1]])
				previous = target
	if "all_in" in legal.actions and g.players[i].stack > call:
		moves.append(["all_in",0,"a"])
	return moves

static func size_code(e: Dictionary, count: int, minimum: int) -> String:
	if not e.increased_current_bet:
		return "F" if e.action == "fold" else ("X" if e.action == "check" else ("K" if e.all_in else "C"))
	var increment: int = e.raise_to - e.bet_before
	if e.all_in:
		return "S" if increment < minimum else "A"
	if e.street == "preflop" and count == 0:
		return "r"+str(bucket(float(e.raise_to)/e.big_blind,[2,2.5,3,4,6,10]))
	return "b"+str(bucket(float(increment)/(e.pot_before+e.to_call_before),[1.0/3,0.5,0.75,1,1.5,2]))

static func spr(stack: int, pot: int) -> int:
	return bucket(float(stack)/pot,[0.5,1,2,4,8,16])

static func keys(g: PokerRound, moves: Array, cache: Dictionary = {}) -> Array:
	var i := g.current_player_index
	var p: Dictionary = g.players[i]
	var n := 0
	var seats := {}
	for offset in g.players.size():
		var j := (g.button_index + offset) % g.players.size()
		if g.players[j].status != "out":
			seats[j] = n
			n += 1
	var street := STREETS.find(g.stage)
	var depth := float(p.stack+p.total_bet)/g.big_blind
	var call := mini(g.get_to_call(i),p.stack)
	var pot := g.total_pot()
	var price := bucket(float(call)/(pot+call),[0,0.1,0.2,0.3,0.4,0.5])
	var pending := 0
	var active := 0
	var short := 100000000
	var deep := 0
	var capped := {}
	var allin := ""
	for j in seats:
		var q: Dictionary = g.players[j]
		if q.status == "active":
			active += 1
			if j != i and (not q.has_acted or q.current_bet < g.current_bet):
				pending += 1
		if q.status == "all_in":
			allin += str(seats[j])
			capped[mini(q.total_bet,p.total_bet+p.stack)] = true
		if j != i and q.status in ["all_in","active"]:
			short = mini(short,q.stack)
			deep = maxi(deep,q.stack)
	var history := ""
	var self_line := ""
	var prev := ""
	var opener := -1
	var last := -1
	var raises := 0
	var minimum := g.big_blind
	var stage := "preflop"
	for e in g.public_action_history:
		if e.street != stage:
			raises = 0
			minimum = g.big_blind
			stage = e.street
		var code := size_code(e,raises,minimum)
		var token := str(seats[e.actor])+code
		if stage == g.stage:
			history += token
		else:
			prev = token
		if e.actor == i:
			self_line += str(STREETS.find(stage))+code
		if e.increased_current_bet:
			raises += 1
			minimum = maxi(minimum,e.raise_to-e.bet_before)
			last = seats[e.actor]
			if stage == "preflop":
				opener = last
	if stage != g.stage:
		raises = 0
	var shape := ""
	for move in moves:
		shape += move[2]
	var cards: Array
	if street == 0:
		var hand := Cards.category(p.hole_cards)
		cards = [hand,hand]
	else:
		var tag := i * 4 + street
		if not cache.has(tag):
			cache[tag] = Cards.texture(p.hole_cards,g.community_cards)
		cards = cache[tag]
	var effective := spr(mini(p.stack-call,deep),pot+call)
	var base := "%s/%d/%d/%d/%s/%d.%d.%d.%d.%d.%d/%s" % [VERSION,n,50 if depth<=75 else 100,
		street,shape,g.active_player_count(),active,mini(raises,3),int((price+1)/2),
		int(call==p.stack),int(not allin.is_empty()),cards[1]]
	var mid := "%s/%d.%d.%d.%d/%s/%s/%s" % [base,seats[i],int(effective/2),opener,
		last,cards[0],self_line,history.right(4)]
	var fine := "%s/%d.%d.%d.%d.%d.%d.%s/%s/%s" % [mid,price,effective,
		spr(short,pot),spr(deep,pot),pending,capped.size(),allin,prev,history]
	return [fine,mid,base]

static func likelihood(g: PokerRound, moves: Array, probs, e: Dictionary) -> Array:
	var lower := -1
	var upper := -1
	for j in moves.size():
		var move: Array = moves[j]
		if not e.increased_current_bet:
			if move[0] == ("call" if e.is_all_in_call else e.action):
				return [probs[j],"exact"]
		elif e.all_in and move[0] == "all_in":
			return [probs[j],"exact"]
		elif not e.all_in and move[0] == "raise":
			if move[1] == e.raise_to:
				return [probs[j],"exact"]
			if move[1] < e.raise_to:
				lower = j
			elif upper == -1:
				upper = j
	if lower >= 0 and upper >= 0:
		var w: float = float(e.raise_to-moves[lower][1])/(moves[upper][1]-moves[lower][1])
		return [lerpf(probs[lower],probs[upper],w),"interpolated"]
	if maxi(lower,upper) >= 0:
		return [probs[maxi(lower,upper)],"extrapolated"]
	return [1.0,"unsupported:"+g.stage]
