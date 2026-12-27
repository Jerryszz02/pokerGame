extends RefCounted
## Reserve an extra block for commitments with substantial downside or
## multiple contested layers. All inputs are fixed before drawing any world.
static func limit(g: PokerRound, s: int, maximum: int) -> int:
	var call := mini(g.get_to_call(s),g.players[s].stack)
	if call >= 8*g.big_blind or call == g.players[s].stack:
		return maximum
	var all_in := 0
	var contenders := 0
	for p in g.players:
		all_in += int(p.status=="all_in")
		contenders += int(p.status in ["active","all_in"])
	if all_in and contenders>2:
		return maximum
	if g.stage=="river" and g.total_pot()>=8*g.big_blind:
		return maximum
	if contenders>=3 and g.total_pot()>=12*g.big_blind:
		return maximum
	return mini(73,maximum)
