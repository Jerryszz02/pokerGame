extends RefCounted
## One worker owns all of its loaded implementations. Each decision is a new P0 job.

class Weak:
	extends RefCounted
	func decide(_game: PokerRound, _seat: int, _budget: AiStrategyBudget) -> Dictionary:
		return {"action_type": "fold", "amount": 0, "decision_label": "Always fold"}

class Caller:
	extends RefCounted
	func decide(game: PokerRound, seat: int, _budget: AiStrategyBudget) -> Dictionary:
		var move := "call" if game.get_to_call(seat) else "check"
		return {"action_type": move, "amount": 0, "decision_label": "Passive"}

class Pressure:
	extends RefCounted
	func decide(game: PokerRound, seat: int, budget: AiStrategyBudget) -> Dictionary:
		var legal := game.get_legal_actions(seat)
		var move := "call" if game.get_to_call(seat) else "check"
		var amount := 0
		if legal.actions.has("raise") and budget.action_rng.randf() < 0.75:
			move = "raise"
			amount = clampi(game.current_bet + game.total_pot(), legal.min_raise_to, legal.max_raise_to)
		return {"action_type": move, "amount": amount, "decision_label": "Pressure"}

var policies := {"weak": Weak, "caller": Caller, "pressure": Pressure}
var config: Dictionary
var error := ""
var _fixed_prefix := {}
var _group := ""

func configure(options: Dictionary) -> void:
	config = options
	if config.has("study"):
		OS.set_environment("POKER_STUDY_MODE", config.study.mode)
		OS.set_environment("POKER_STUDY_LIBRARY", config.study.directory)
		policies["master_v2"] = load("res://tests/master_v2/variant.gd")
	for id in config.versions:
		if not id.begins_with("legacy_") and not policies.has(id):
			var path := "res://scripts/ai/%s/strategy.gd" % id
			if not ResourceLoader.exists(path):
				error = "Missing " + path
				return
			policies[id] = load(path)

func request(id: String, sample: int, action: int) -> AiStrategy:
	var ms := int(config.get("clocks", {}).get(id, config.time_ms))
	if id.begins_with("legacy_"):
		return AiStrategy.legacy(id.trim_prefix("legacy_"), action, ms)
	var limits: Array = config.budgets.get(id, [config.samples, config.depth])
	return AiStrategy.candidate(id, config.versions[id], policies[id], sample, action,
		limits[0], limits[1], ms)

static func count_event(counts: Dictionary, seat: int, metric: String, hit: bool) -> void:
	if not counts.has(seat):
		counts[seat] = {}
	var pair: Dictionary = counts[seat].get(metric, {"hits": 0, "opportunities": 0})
	pair.hits += int(hit)
	pair.opportunities += 1
	counts[seat][metric] = pair

## Count only decisions that were possible. Publish once, after the hand.
static func observe(counts: Dictionary, rows: Array) -> void:
	var entered := {}
	var raised := false
	var opener := -1
	var flop_open := true
	var street := ""
	for row in rows:
		var seat := int(row.actor)
		if row.street != street:
			street = row.street
			raised = false
		if street == "preflop":
			entered[seat] = entered.get(seat, false) or row.paid > 0
			if row.increased_current_bet:
				opener = seat
		if street == "flop" and flop_open and (seat == opener or row.increased_current_bet):
			if seat == opener and row.legal.actions.has("all_in"):
				count_event(counts, seat, "continuation_bet", row.increased_current_bet)
			flop_open = false
		if row.to_call_before > 0:
			count_event(counts, seat, "call", row.paid > 0 and not row.increased_current_bet)
			if raised:
				count_event(counts, seat, "fold_to_raise", row.action == "fold")
				if row.legal.actions.has("all_in") and row.stack_before > row.to_call_before:
					count_event(counts, seat, "reraise", row.increased_current_bet)
		if row.increased_current_bet and (street == "preflop" or row.bet_before > 0):
			raised = true
	for seat in entered:
		count_event(counts, seat, "vpip", entered[seat])

static func valid_deck(game: PokerRound) -> bool:
	var all := game.deck.cards + game.community_cards
	for player in game.players:
		all.append_array(player.hole_cards)
	var keys := {}
	for card in all:
		keys[CardUtil.card_key(card)] = true
	return all.size() == 52 and keys.size() == 52

# Verify actual hole/board order against a separate RNG and fresh deck. Never
# attach this reference or the audit trace to an offline strategy snapshot.
static func audit_deal(game: PokerRound, hand: Dictionary, reference: RandomNumberGenerator) -> bool:
	var deck := Deck.new()
	deck.rng.seed = reference.randi()
	deck.shuffle()
	hand.deal_hash = CardUtil.labels(deck.cards).sha256_text()
	for i in 2:
		for d in game.players.size():
			var seat: int = (hand.button + 1 + d) % game.players.size()
			if hand.start[seat] > 0 and game.players[seat].hole_cards[i] != deck.draw(1)[0]:
				return false
	return deck.draw(game.community_cards.size()) == game.community_cards and deck.cards == game.deck.cards

func play_hand(game: PokerRound, job: Dictionary, ids: Array, rotation: int, stats: Dictionary, hand: Dictionary, reference: RandomNumberGenerator) -> void:
	var turns := {}
	# Within this deal and rotation all non-focal seats share cards, styles,
	# budgets and RNG streams. A public prefix uniquely determines their input.
	var reuse: bool = config.get("reuse", false) and config.mode == "reset" and not config.table and not config.timed
	var prefix := str(rotation)
	if _group != job.stream:
		_fixed_prefix.clear()
		_group = job.stream
	game.start_next_hand()
	hand.button = game.button_index
	hand.blinds = [game.small_blind_player_index, game.big_blind_player_index]
	while game.stage != TableState.STAGE_HAND_OVER:
		var seat := game.current_player_index
		if seat < 0 or hand.actions.size() >= 2048:
			error = "Invalid turn or unterminated hand"
			return
		var pos := (seat + rotation) % ids.size()
		var tag := "%s/%d/%d/%d" % [job.stream, game.hand_number, pos, turns.get(seat, 0)]
		turns[seat] = turns.get(seat, 0) + 1
		var sample := ("sample/" + tag).sha256_text().left(15).hex_to_int()
		var action := ("action/" + tag).sha256_text().left(15).hex_to_int()
		var spec := request(ids[seat], sample, action)
		if config.counts:
			spec.with_public_counts(stats)
		var legal := game.get_legal_actions(seat)
		var start := Time.get_ticks_usec()
		var cache_key := prefix + "/" + str(seat) + "/" + str(ids[seat])
		var cached := reuse and seat != 0 and _fixed_prefix.has(cache_key)
		var choice: Dictionary
		if cached:
			choice = _fixed_prefix[cache_key].duplicate(true)
		else:
			choice = AiDecision.decide_offline(game, seat, spec)
			if reuse and seat != 0:
				_fixed_prefix[cache_key] = choice.duplicate(true)
		var row := {"actor": seat, "legal": legal, "sample_seed": str(sample), "action_seed": str(action),
			"duration_us": Time.get_ticks_usec() - start}
		if cached:
			row.reused = true
		hand.actions.append(row)
		if choice.is_empty():
			error = "Empty decision"
			return
		var info: Dictionary = choice.diagnostics
		for key in ["sample_rng_state", "action_rng_state"]:
			info[key] = str(info[key])
		row.diagnostics = info
		var meta: Dictionary = choice.get("analysis", {})
		for key in ["source", "hit", "mode", "shard", "pending_search", "worlds", "cuts", "ess", "blend", "off_tree", "exact", "se_bb", "ev_bb", "solver", "review", "trigger"]:
			if meta.has(key) and typeof(meta[key]) in [TYPE_INT, TYPE_STRING, TYPE_BOOL, TYPE_FLOAT]:
				row[key] = meta[key]
		if choice.decision_label == "master unavailable":
			error = "Missing or corrupt master table"
			return
		if not info.fallback_strategy.is_empty():
			var analysis: Dictionary = choice.get("analysis", {})
			row.fallback_reason = str(analysis.get("fallback_reason", analysis.get("reason", info.stop_reason)))
		row.label = choice.decision_label
		row.amount = choice.amount
		row.action = choice.action_type
		if info.stop_reason.begins_with("invalid") or not game.apply_action(choice.action_type, choice.amount, choice.decision_label):
			error = "Rejected decision: " + info.stop_reason
			return
		row.merge(game.public_action_history.back())
		if reuse:
			prefix += "/%d:%s:%d" % [seat, row.action, row.amount]
	hand.end = game.players.map(func(p): return p.stack)
	hand.pots = game.side_pots
	hand.refunds = game.completed_hand_record().refunds
	hand.board = game.community_cards
	hand.hero_cards = game.players[0].hole_cards
	if not audit_deal(game, hand, reference) or not valid_deck(game) or hand.end.min() < 0 or hand.end.reduce(add) != hand.start.reduce(add):
		error = "Invalid deck or chip balance"
		return
	observe(stats, hand.actions)

static func add(a: int, b: int) -> int:
	return a + b

func play(job: Dictionary, hero: String, rotation: int) -> Dictionary:
	# Seat zero controls match termination. Move the button to cycle through
	# every deal position while keeping the focal player at that engine seat.
	var seats := int(job.seats)
	var game := PokerRound.new()
	game.record_frames = false
	game.capture_decision_context = false
	game.record_events = false
	game.button_index = (seats - rotation) % seats
	game.shuffle_rng.seed = str(job.deal).to_int()
	game.match_config = MatchConfig.night(false) if config.mode == "night" else MatchConfig.DEFAULTS.duplicate()
	if config.mode != "night":
		game.match_config.merge({"ai_count": seats - 1, "initial_stack": int(job.stack),
			"big_blind": int(job.bb), "small_blind": int(job.sb)}, true)
	game.initial_stack = game.match_config.initial_stack
	game.small_blind = game.match_config.small_blind
	game.big_blind = game.match_config.big_blind
	game.difficulty = game.match_config.difficulty
	var reference := RandomNumberGenerator.new()
	reference.seed = game.shuffle_rng.seed
	var table: bool = config.get("table", false)
	var ids := [job.pool[0] if table else hero]
	var styles := []
	var rng := RandomNumberGenerator.new()
	# A default Hard hero draws a profile. That draw must not shift the opponents.
	rng.seed = ("hero/" + str(job.style_seed)).sha256_text().left(15).hex_to_int()
	for i in seats:
		if i == 1:
			rng.seed = str(job.style_seed).to_int()
		if i > 0:
			ids.append(hero if table else job.pool[(i - 1) % job.pool.size()])
		var style: String = job.get("focal_style", config.hero_style) if i == 0 else job.style
		if style == "random" or (style == "default" and ids[i] == "legacy_hard"):
			style = PersonalityProfiles.PROFILES.keys()[rng.randi_range(0, PersonalityProfiles.PROFILES.size() - 1)]
		var profile := {} if ids[i] == "legacy_simple" or style == "default" else PersonalityProfiles.get_profile(style)
		styles.append(profile.get("name", "default"))
		var level: String = ids[i].trim_prefix("legacy_")
		if level not in PersonalityProfiles.DIFFICULTIES:
			level = "hard"
		game.players.append(game._make_player(i, "Seat %d" % i, false, level, profile))
	var stats := {}
	var result := {"rotation": rotation, "ids": ids, "styles": styles, "hands": []}
	while not game.match_over:
		var hand := {"start": game.players.map(func(p): return p.stack), "actions": []}
		result.hands.append(hand)
		play_hand(game, job, ids, rotation, stats, hand, reference)
		if error.is_empty() and not hand.has("end"):
			error = "Hand aborted"
		if not error.is_empty() or config.mode == "reset":
			break
		if game.hands_completed >= 10000 and not game.match_over:
			error = "Match did not terminate"
			break
	result.counts = stats
	result.outcome = PokerRound.night_result(game.players)
	return result
