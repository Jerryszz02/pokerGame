extends RefCounted
## Next-street realization matters when a call leaves money behind.
## At a closing all-in there is no future betting decision to search.
static func needs_turn(g: PokerRound, s: int) -> bool:
	if g.stage not in ["flop","turn"]:
		return false
	var call := g.get_to_call(s)
	if call<=0 or g.players[s].stack<=call:
		return false
	var meaningful := call>=4*g.big_blind or 5*call>=g.total_pot()+call
	if not meaningful:
		return false
	for i in g.players.size():
		if i == s or g.players[i].status != "active":
			continue
		if g.players[i].stack>g.get_to_call(i):
			return true
	return false
