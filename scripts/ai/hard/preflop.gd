extends RefCounted

const Model := preload("res://scripts/ai/hard/table_model.gd")

static func decide(game: PokerRound, seat: int, profile: Dictionary, reads: Dictionary, roll: float) -> Dictionary:
	var hero: Dictionary = game.players[seat]
	var legal := game.get_legal_actions(seat)
	var risk := Model.contestable(game, seat)
	var context := StartingHandTable.context_from_game(game, seat, profile)
	var prior := StartingHandTable.action_frequencies(hero.hole_cards, context)
	var behind := 0
	var facing_shove := false
	var pressure := 0.0
	var raiser := -1
	var aggressors := {}
	var cold_calls := 0
	var voluntary := {}
	var short_raise := false
	for i in reads:
		var p: Dictionary = game.players[i]
		if p.status == "all_in" and p.current_bet == game.current_bet and risk.cost > 0:
			facing_shove = true
		if p.status == "active":
			pressure += reads[i].pressure
			if not p.has_acted or p.current_bet < game.current_bet:
				behind += 1
	for obs in game.public_action_history:
		if obs.get("increased_current_bet", false):
			raiser = obs.get("actor", -1)
			if raiser != seat:
				aggressors[raiser] = true
			cold_calls = 0
			short_raise = obs.get("all_in", false) and obs.raise_to - obs.bet_before < game.min_raise
		elif raiser >= 0 and obs.actor != seat and obs.paid > 0 and not voluntary.has(obs.actor):
			cold_calls += 1
		if obs.paid > 0:
			voluntary[obs.actor] = true
	pressure /= maxi(1, reads.size())
	var raises: int = context.raises_before
	var spot := "unopened" if raises == 0 else ("open" if raises == 1 else "reraise")
	if facing_shove:
		spot = "all_in"
	var depth := float(risk.cap) / game.big_blind
	var invested := float(hero.current_bet) / maxi(1, risk.cap)
	var exposure := float(risk.cost) / maxi(1, risk.cap - hero.current_bet)
	var price_bb := float(risk.cost) / game.big_blind
	var position: float = context.relative_position
	var threshold := 0.39 - 0.11 * position + 0.032 * behind
	threshold -= 0.14 * (profile.looseness - 0.38)
	if context.is_heads_up:
		threshold -= 0.085
	if raises > 0 or facing_shove:
		threshold += 0.06 + 0.39 * risk.price + 0.066 * mini(3, raises - 1)
		threshold += 0.038 * log(1.0 + price_bb) - 0.16 * profile.call_tolerance
		if reads.has(raiser):
			threshold -= 0.24 * reads[raiser].width + 0.38 * reads[raiser].aggression
		if facing_shove:
			threshold += clampf((price_bb - 10.0) * 0.001, 0.0, 0.09)
	else:
		threshold -= 0.36 * pressure
	# Speculative hands need chips behind. Do not pay for implied odds on a call-off.
	var strength: float = prior.strength
	if not facing_shove and risk.cost < hero.stack:
		strength += 0.35 * (prior.effective_strength - prior.strength)
	var base: float = prior.open_frequency if raises == 0 else prior.continue_frequency
	var play := clampf(0.92 / (1.0 + exp((threshold - strength) * 17.0)) + 0.08 * base, 0, 1)
	if prior["class"] in ["AA", "KK"]:
		play = 1.0
	if risk.cost == 0:
		play = 1.0
	var attack: float = 0.22 + 0.62 * profile.aggression + 0.9 * (strength - 0.45)
	if raises > 0 or facing_shove:
		attack = 0.85 / (1.0 + exp((0.72 + 0.045 * raises - strength) * 22.0))
		attack += profile.bluff_rate * 0.4 + 0.2 * (profile.aggression - 0.6)
	elif risk.cost == 0:
		attack *= prior.open_frequency
	var target := roundi(game.big_blind * (2.3 + 0.45 * maxi(0, reads.size() - behind)))
	if raises > 0:
		target = roundi(game.current_bet * (3.45 - 0.7 * position))
	# A deep stack cannot use a short opponent as a reason to jam into a live side pot.
	if depth <= 11.0 or (raises > 0 and target >= 0.56 * risk.cap):
		target = risk.cap
		attack *= clampf(0.55 + (strength - threshold) * 2, 0.2, 1.0)
	target = clampi(target, legal.min_raise_to, maxi(legal.min_raise_to, risk.cap))
	var raise_chance := play * clampf(attack + pressure, 0.0, 1.0)
	var move := "check" if risk.cost == 0 else ("call" if roll < play else "fold")
	var amount := 0
	if not legal.actions.has("all_in") or hero.stack <= risk.cost:
		raise_chance = 0.0
	if roll < raise_chance:
		if target >= legal.max_raise_to:
			move = "all_in"
		elif legal.actions.has("raise"):
			move = "raise"
			amount = target
	return {"action_type": move, "amount": amount, "decision_label": "翻前范围",
		"analysis": {"spot": spot, "class": prior["class"], "effective_bb": depth, "behind": behind,
			"invested": invested, "exposure": exposure, "threshold": threshold,
			"aggressors": aggressors.size(), "cold_calls": cold_calls, "short_raise": short_raise,
			"raises": raises, "price": risk.price, "position": position, "play": play,
			"raise_chance": raise_chance, "target": mini(target, legal.max_raise_to), "roll": roll,
			"pressure": pressure, "all_in_call": move == "call" and hero.stack <= risk.cost,
			"shove": move == "all_in"}}
