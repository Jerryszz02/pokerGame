extends "res://scripts/ai/master_v3/prior.gd"
## Enumerate the same public likelihood prior before drawing private pairs.
## Inter-seat collisions reject the whole assignment. This prevents a seat
## sampled first from reserving popular cards at later seats' expense.
var seats := []
var tables := {}
var draw := {}
var projection := "joint"

func prepare(g: PokerRound, budget: AiStrategyBudget, shifts: Array) -> bool:
	for s in g.players.size():
		if s!=g.current_player_index and g.players[s].status in ["active","all_in"]:
			seats.append(s)
	if seats.is_empty():
		return false
	for pair_shift in shifts:
		var adjusted := reads.duplicate(true)
		for s in seats:
			adjusted[s].aggression += pair_shift[1]
			adjusted[s].pressure += pair_shift[0]
		var key := float(adjusted[seats[0]].aggression)
		# Pressure is a response parameter. Only aggression changes these
		# likelihood tables because the opening width stays fixed.
		if tables.has(key):
			continue
		var created := Model.build_ranges(g,g.current_player_index,seats,adjusted,budget)
		if created.size()!=seats.size():
			return false
		tables[key] = created
	return true

static func assignment(ranges: Array, rng: RandomNumberGenerator) -> Array:
	for attempt in 128:
		var chosen := []
		var used := {}
		for distribution in ranges:
			var cards: Array = distribution.sample_combo(rng)
			var a := CardUtil.card_key(cards[0])
			var b := CardUtil.card_key(cards[1])
			if used.has(a) or used.has(b):
				break
			used[a] = true
			used[b] = true
			chosen.append(cards)
		if chosen.size()==ranges.size():
			return chosen
	return []

func pair(s: int, deck: Array, rng: RandomNumberGenerator) -> Array:
	var options: Array = tables[float(reads[s].aggression)]
	if projection=="sequential":
		for attempt in 128:
			var possible: Array = options[seats.find(s)].sample_combo(rng)
			if deck.has(possible[0]) and deck.has(possible[1]):
				deck.erase(possible[0])
				deck.erase(possible[1])
				return possible
		push_error("Unsupported sequential range")
		return super.pair(s,deck,rng)
	if s==seats[0]:
		draw.clear()
		var hands := assignment(options,rng)
		if hands.size()==seats.size():
			for j in seats.size():
				draw[seats[j]] = hands[j]
	if not draw.has(s):
		push_error("Unsupported joint range")
		return super.pair(s,deck,rng)
	var hand: Array = draw[s]
	draw.erase(s)
	deck.erase(hand[0])
	deck.erase(hand[1])
	return hand
