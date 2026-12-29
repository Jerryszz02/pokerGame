extends RefCounted
## Price a closing call by the stack difference against folding. Settlement
## handles uncalled chips and eligibility independently for each side pot.
const ActionTree := preload("res://scripts/ai/solver/action_tree.gd")
const Ranges := preload("res://scripts/ai/master_v2/ranges.gd")
const Model := preload("res://scripts/ai/hard/table_model.gd")
var sw := 0.0
var sw2 := 0.0
var sx := 0.0
var sx2 := 0.0
var count := 0

static func closes(game: PokerRound, seat: int) -> bool:
	return game.get_to_call(seat) > 0 and not game._opponent_can_bet(seat)

func add(game: PokerRound, seat: int, holes: Dictionary, runout: Array, weight: float) -> bool:
	var node := ActionTree.world(game, holes, runout)
	if node == null or not node.apply_action("call") or node.stage != "hand_over":
		return false
	var net := ActionTree.payoffs(game, node)
	if net.reduce(func(a, b): return a + b, 0) != 0:
		return false
	var delta := float(node.players[seat].stack - game.players[seat].stack) / game.big_blind
	sw += weight
	sw2 += weight * weight
	sx += delta * weight
	sx2 += delta * delta * weight
	count += 1
	return true

func result(exact: bool) -> Dictionary:
	var ess := sw * sw / sw2
	var mean := sx / sw
	var se := sqrt(maxf(0.0, sx2 / sw - mean * mean) / maxf(1.0, ess - 1.0))
	return {"ev_bb": mean, "se_bb": 0.0 if exact else se, "effective": ess, "exact": exact, "worlds": count}

# Small joint ranges supplied by tests/research; incompatible runouts carry no mass.
func enumerate(game: PokerRound, seat: int, deals: Array, boards: Array, stop := Callable()) -> Dictionary:
	for deal in deals:
		for board in boards:
			if stop.is_valid() and stop.call():
				return {}
			if ActionTree.world(game, deal.holes, board) == null:
				continue
			if not add(game, seat, deal.holes, board, deal.weight):
				return {}
	return result(true) if count > 0 else {}

func solve(ranges: Ranges, budget: AiStrategyBudget, info: Dictionary) -> void:
	var game := ranges.game
	var seat := ranges.seat
	var risk := Model.contestable(game, seat)
	info.cost = risk.cost
	info.contestable = risk.pot
	info.solver = "closing_call"
	var remaining := budget.max_samples - 1
	var deck := ranges.deck
	var size := deck.size() * (deck.size() - 1) / 2
	var exact := game.stage == "river" and ranges.live.size() == 2 and remaining >= size
	var limit := size if exact else remaining
	var a := 0
	var b := 1
	for i in limit:
		if budget.should_stop():
			return
		var p: Dictionary
		if exact:
			var opponent: int = ranges.live[0] if ranges.live[1] == seat else ranges.live[1]
			var pair := [deck[a], deck[b]]
			p = {"holes": {seat: game.players[seat].hole_cards, opponent: pair},
				"runout": [], "weight": ranges.likelihood(opponent, pair)}
			b += 1
			if b == deck.size():
				a += 1
				b = a + 1
		else:
			p = ranges.propose(budget.sample_rng, false)
		if not add(game, seat, p.holes, p.runout, p.weight):
			push_error("Invalid closing call settlement")
			return
		if exact and count < limit:
			continue
		if count % 8 == 0 or count == limit:
			info.merge(result(exact), true)
			var call: bool = info.ev_bb > 0
			if not exact:
				call = info.effective >= 3 and info.ev_bb > 0.65 * info.se_bb
			var choice := {"action_type": "call" if call else "fold", "amount": 0,
				"decision_label": "M2 closing call", "analysis": info}
			if not budget.checkpoint(choice, count + 1, 1):
				return
