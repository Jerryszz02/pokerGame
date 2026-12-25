extends RefCounted
## A key is computed from the acting hand and public fields only. Chip amounts
## remain on PokerRound. Adjacent size keys are lookup hints, never mutations.

const FRACTIONS := [1.0 / 3.0, 2.0 / 3.0, 1.0, 1.5]
const JAM := 6

static func shard(game: PokerRound, seat: int) -> String:
	var player: Dictionary = game.players[seat]
	var chips := int(player.stack) + int(player.total_bet)
	return "%dp-%dbb" % [game.players.size(), 50 if chips <= 75 * game.big_blind else 100]

static func describe(game: PokerRound, seat: int) -> Dictionary:
	var hero: Dictionary = game.players[seat]
	var deepest := 0
	for i in game.players.size():
		var p: Dictionary = game.players[i]
		if i != seat and p.status in [TableState.STATUS_ACTIVE, TableState.STATUS_ALL_IN]:
			deepest = maxi(deepest, p.stack)
	var spr := float(mini(hero.stack, deepest)) / maxi(1, game.total_pot())
	var raises := 0
	var calls := 0
	var previous := false
	var last := {}
	for event in game.public_action_history:
		if event.street != game.stage:
			previous = previous or event.get("increased_current_bet", false)
		elif event.get("increased_current_bet", false):
			raises += 1
			last = event
		elif event.action == "call":
			calls += 1
	var price := game.get_to_call(seat)
	var prefix := "%s/%d/%d/%d/%d/%d%d%d/%d/%s/" % [
		game.stage, (seat - game.button_index + game.players.size()) % game.players.size(),
		game.active_player_count(), _bucket(spr, [0.5, 2, 6, 20, 40]),
		_bucket(float(price) / maxi(1, game.total_pot()), [0, 0.25, 0.5, 0.75]),
		int(previous), mini(raises, 2), mini(calls, 2), int(price >= int(hero.stack)),
		cards(hero.hole_cards, game.community_cards)]
	var sizes := size_mix(last)
	var outside := sizes.erase(-2)
	var keys := {}
	var nearest := ""
	for slot in sizes:
		var key := prefix + str(slot)
		keys[key] = sizes[slot]
		if nearest.is_empty() or keys[key] > keys[nearest]:
			nearest = key
	return {"key": nearest, "keys": keys, "raises": raises,
		"off_tree": sizes.size() > 1 or outside}

static func size_mix(event: Dictionary) -> Dictionary:
	if event.is_empty():
		return {-1: 1.0}
	if event.get("all_in", false):
		return {JAM: 1.0}
	var increment := int(event.get("raise_to", 0)) - int(event.get("bet_before", 0))
	var base := maxi(1, int(event.get("pot_before", 0)) + int(event.get("to_call_before", 0)))
	var lower := roundi(base * float(FRACTIONS[0]))
	for i in FRACTIONS.size():
		var target := roundi(base * float(FRACTIONS[i]))
		if increment == target:
			return {i + 2: 1.0}
		if increment < target:
			if i == 0:
				return {2: 1.0, -2: 0.0}
			var w := float(increment - lower) / (target - lower)
			return {i + 1: 1.0 - w, i + 2: w}
		lower = target
	return {5: 1.0, -2: 0.0}

static func cards(hole: Array, board: Array) -> String:
	if board.is_empty():
		return "p%d%d" % [StartingHandTable.class_tier(StartingHandTable.class_key(hole)),
			int(hole[0].suit == hole[1].suit)]
	var suits := {}
	var ranks := {}
	var maximum := 0
	for c in board:
		suits[c.suit] = int(suits.get(c.suit, 0)) + 1
		maximum = maxi(maximum, suits[c.suit])
		ranks[c.rank] = true
	var blockers := []
	for c in hole:
		var count: int = suits.get(c.suit, 0)
		if count >= 2:
			blockers.append(count * 10 + _bucket(c.rank, [9, 12, 13]))
	blockers.sort()
	var made := HandEvaluator.evaluate(hole + board)
	return "%d.%d.%d.%d.%d.%s" % [made.rank_value, _bucket(made.tiebreakers[0], [9, 12]),
		maximum, board.size() - ranks.size(), int(hole[0].suit == hole[1].suit), str(blockers)]

static func _bucket(value: float, edges: Array) -> int:
	for i in edges.size():
		if value <= edges[i]:
			return i
	return edges.size()

## Secondary rows share a street, price bucket and hand texture within the
## same shard. Retain suited blockers and draws even when dropping position.
static func pool_key(key: String) -> String:
	var fields := key.split("/")
	if fields.size() != 9:
		return ""
	var texture := fields[7]
	if fields[0] != "preflop":
		var parts := texture.split(".")
		texture = "%s.%s.%s.%s" % [parts[0], parts[2], parts[4], parts[5]]
	return "pool/%s/%s/%s/%s" % [fields[0], fields[4], fields[6], texture]
