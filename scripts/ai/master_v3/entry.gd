extends RefCounted
## Separate the price of entering an unopened pot from the decision to raise.
## The big blind can still check for free. Earlier investments are sunk.
const Pre := preload("res://scripts/ai/hard/preflop.gd")

static func opening(g: PokerRound, s: int, draw: float, mode: String) -> Dictionary:
	var profile := PersonalityProfiles.normalize_profile(g.players[s].personality)
	var base := Pre.decide(g,s,profile,{},draw)
	var info: Dictionary = base.analysis
	if mode == "original" or info.raises > 0 or g.get_to_call(s) == 0:
		return base
	var pending := 0
	var callers := 0
	for i in g.players.size():
		if i == s:
			continue
		var p: Dictionary = g.players[i]
		if p.status != "active":
			continue
		if not p.has_acted or p.current_bet < g.current_bet:
			pending += 1
		elif p.current_bet == g.current_bet:
			callers += 1
	if not pending:
		return base
	var ctx := StartingHandTable.context_from_game(g,s,profile)
	var f := StartingHandTable.action_frequencies(g.players[s].hole_cards,ctx)
	var strength: float = f.effective_strength
	var behind := float(pending) / maxf(1.0,g.players.size()-1)
	var position: float = ctx.relative_position
	var passive: float = info.play - info.raise_chance
	var chance: float = info.raise_chance
	# A call that is cheap now can be expensive after another player raises.
	# Discount the passive tail, keeping playable hands with good direct odds.
	var hurdle: float = 0.36 + 0.085*behind + 0.22*(info.price-0.25) - 0.06*position
	var realize := 1.0/(1.0+exp(16.0*(hurdle-strength)))
	var play: float = chance + passive*realize
	if mode == "initiative":
		# Favor the top of the range when isolation is valuable. Avoid turning
		# every weak continuation into a bluff as more players enter.
		var premium := 1.0/(1.0+exp(22.0*(0.53+0.018*callers-strength)))
		chance += (play-chance)*premium
		chance *= 1.0/(1.0+exp(20.0*(hurdle-0.05-strength)))
		play = minf(play,chance+passive*(1.0-premium)*realize)
	if info["class"] in ["AA","KK"]:
		play = 1.0
	if not g.get_legal_actions(s).actions.has("all_in"):
		chance = 0.0
	# Keep the original size and its legality handling. A zero roll requests
	# the existing aggressive representative when it is available.
	var result := base
	if draw < chance:
		result = Pre.decide(g,s,profile,{},0.0)
	else:
		result.action_type = "call" if draw < play else "fold"
		result.amount = 0
	result.analysis.play = play
	result.analysis.raise_chance = chance
	result.analysis.roll = draw
	result.analysis.behind = pending
	result.analysis.realization = realize
	return result
