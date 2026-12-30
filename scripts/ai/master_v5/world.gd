extends RefCounted
const Round := preload("res://scripts/ai/master_v5/round.gd")
const Book := preload("res://scripts/ai/master_v5/book.gd")
const A := Book.A
var error := ""
var fallback := 0
var interpolated := 0
var extrapolated := 0
var unsupported := 0
var parent := 0

static func shuffled(known: Array, rng: RandomNumberGenerator) -> Array:
	var cards := CardUtil.without_known(CardUtil.full_deck(),known)
	for i in range(cards.size()-1,0,-1):
		var j := rng.randi_range(0,i)
		var tmp = cards[i]
		cards[i] = cards[j]
		cards[j] = tmp
	return cards

static func copy_public(g: PokerRound, hands: Array, future: Array) -> PokerRound:
	var h := Round.new()
	h.big_blind = g.big_blind
	h.small_blind = g.small_blind
	h.small_blind_player_index = g.small_blind_player_index
	h.big_blind_player_index = g.big_blind_player_index
	h.button_index = g.button_index
	h.hand_number = g.hand_number
	h.current_bet = g.current_bet
	h.min_raise = g.min_raise
	h.current_player_index = g.current_player_index
	h.stage = g.stage
	h.public_action_history = g.public_action_history.duplicate()
	h.community_cards = g.community_cards.duplicate()
	h.deck.cards = future
	for i in g.players.size():
		var q: Dictionary = g.players[i]
		var p := h._make_player(i,str(i),false,"simple",{})
		for k in ["stack","current_bet","total_bet","status","has_acted","last_action_bet","last_action"]:
			p[k] = q[k]
		p.hole_cards = hands[i]
		h.players.append(p)
	return h

# Reconstruct from public commitments. Preserve dead blinds after eliminations.
func history(g: PokerRound, hands: Array, future: Array, book, fixed: int) -> Array:
	var h = copy_public(g,hands,future.duplicate())
	h.public_action_history = []
	h.community_cards = []
	h.stage = "preflop"
	h.current_bet = 0
	h.min_raise = h.big_blind
	for p in h.players:
		p.stack += p.total_bet
		p.total_bet = 0
		p.current_bet = 0
		p.last_action_bet = 0
		p.last_action = ""
		p.has_acted = false
		p.status = "out" if p.stack == 0 else "active"
	for i in range(g.community_cards.size()-1,-1,-1):
		h.deck.cards.append(g.community_cards[i])
	h._post_blinds()
	h.current_player_index = h._first_preflop_actor()
	var weight := 1.0
	for e in g.public_action_history:
		if h.current_player_index!=e.actor or h.stage!=e.street or h.current_bet!=e.bet_before or h.total_pot()!=e.pot_before:
			error = "public prefix mismatch"
			return []
		if e.actor!=fixed:
			var moves := A.menu(h)
			var start := 0
			while start<3:
				var mix: Dictionary = book.lookup(h,moves,h.texture_cache,false,start)
				if mix.is_empty():
					error = book.error
					return []
				var like := A.likelihood(h,moves,mix.p,e)
				if like[1]=="interpolated":
					interpolated += 1
				elif like[1]=="extrapolated":
					extrapolated += 1
				elif like[1].begins_with("unsupported"):
					unsupported += 1
				if mix.level == 3:
					weight *= like[0]
					fallback += 1
					break
				if like[0]>0:
					weight *= like[0]
					break
				start = mix.level+1
				parent += 1
				if start==3:
					weight *= A.likelihood(h,moves,Book.P.uniform(moves.size()),e)[0]
					fallback += 1
		if not h.apply_action(e.action,e.raise_to):
			error = "illegal replay"
			return []
	if h.current_player_index!=g.current_player_index or h.stage!=g.stage or h.community_cards!=g.community_cards or h.min_raise!=g.min_raise or h.current_bet!=g.current_bet:
		error = "replayed state mismatch"
		return []
	return [h,weight]

func draw(g: PokerRound, rng: RandomNumberGenerator, book, fixed: int) -> Array:
	var known := g.community_cards.duplicate()
	if fixed>=0:
		known.append_array(g.players[fixed].hole_cards)
	var future := shuffled(known,rng)
	var hands := []
	for i in g.players.size():
		if i == fixed:
			hands.append(g.players[i].hole_cards)
		elif g.players[i].status == "out":
			hands.append([])
		else:
			hands.append([future.pop_back(),future.pop_back()])
	var result: Array
	if book == null or g.public_action_history.is_empty():
		result = [copy_public(g,hands,future),1.0]
	else:
		result = history(g,hands,future,book,fixed)
	return result
