extends PokerRound
## The deck is fixed for one traversal. Siblings share only immutable card
## dictionaries and evaluate the same seven cards at most once per seat.
var showdown_cache := {}
var texture_cache := {}
var memoize := false

func _init() -> void:
	capture_decision_context = false
	record_frames = false
	record_events = false

func best_hand_for(seat: int) -> Dictionary:
	if not memoize:
		return super.best_hand_for(seat)
	if not showdown_cache.has(seat):
		showdown_cache[seat] = HandEvaluator.evaluate(players[seat].hole_cards + community_cards)
	return showdown_cache[seat]

func begin(stacks: Array, button: int, hands: Array, remaining: Array, sb := 10, bb := 20) -> void:
	small_blind = sb
	big_blind = bb
	initial_stack = stacks[0]
	button_index = button
	for i in stacks.size():
		var p := _make_player(i, str(i), false, "simple", {})
		p.stack = stacks[i]
		p.hole_cards = hands[i]
		if p.stack == 0:
			p.status = "out"
		players.append(p)
	_select_positions()
	hand_number = 1
	deck.cards = remaining
	stage = "preflop"
	min_raise = big_blind
	_post_blinds()
	current_player_index = _first_preflop_actor()

func fork() -> PokerRound:
	var g = get_script().new()
	g.initial_stack = initial_stack
	g.big_blind = big_blind
	g.small_blind = small_blind
	g.small_blind_player_index = small_blind_player_index
	g.big_blind_player_index = big_blind_player_index
	g.button_index = button_index
	g.hand_number = hand_number
	g.current_bet = current_bet
	g.current_player_index = current_player_index
	g.min_raise = min_raise
	g.stage = stage
	for p in players:
		g.players.append(p.duplicate())
	g.public_action_history = public_action_history.duplicate()
	g.community_cards = community_cards.duplicate()
	g.deck.cards = deck.cards.duplicate()
	g.memoize = memoize
	g.showdown_cache = showdown_cache
	g.texture_cache = texture_cache
	return g
