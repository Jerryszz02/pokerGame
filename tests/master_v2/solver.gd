extends SceneTree
const M2 := preload("res://scripts/ai/master_v2/strategy.gd")
const Deal := preload("res://tools/master/v2/deal.gd")
const Terminal := preload("res://scripts/ai/master_v2/terminal.gd")
const Ranges := preload("res://scripts/ai/master_v2/ranges.gd")
var errors := 0

class Bare extends M2:
	func _init() -> void:
		mode = "local_only"

class Missing extends M2:
	func _init() -> void:
		directory = "user://no-such-shard"

class Interrupted extends AiStrategyBudget:
	func should_stop() -> bool:
		if _samples >= 1:
			_reason = "time_budget"
			return true
		return super.should_stop()

func check(ok: bool, label: String) -> void:
	if not ok:
		errors += 1
		push_error(label)

func cards(text: String) -> Array:
	var out := []
	for key in text.split(" "):
		out.append(CardUtil.make_card(StartingHandTable.LABEL_TO_RANK[key[0]], key[1]))
	return out

func decide(game: PokerRound, policy: GDScript, samples := 13) -> Dictionary:
	return AiDecision.decide_offline(game, game.current_player_index,
		AiStrategy.candidate("master_v2", "test", policy, 1234, 235, samples, 4))

func _initialize() -> void:
	var game := Deal.start(2, 50, 15)
	check(game.apply_action("all_in"), "shove")
	var hero := game.current_player_index
	check(hero == 1 and Terminal.closes(game, hero), "closing action")
	var aa := cards("AS AH")
	var kk := cards("KC KD")
	var board := cards("2C 3H 7S 9D TC")
	var royal := cards("TS JS QS KS AS")
	var deals := [{"holes": {hero: aa, 1 - hero: kk}, "weight": 3.0},
		{"holes": {hero: aa, 1 - hero: cards("TC TH")}, "weight": 5.0},
		{"holes": {hero: aa, 1 - hero: cards("TS TH")}, "weight": 1.0}]
	var exact := Terminal.new().enumerate(game, hero, deals, [board])
	print("Closing estimate ", exact)
	check(exact.worlds == 2 and exact.ev_bb == 26.0 and exact.se_bb == 0, "weighted win and loss")
	var split := Terminal.new().enumerate(game, hero, [{"holes": {0: kk, 1: cards("2C 3D")}, "weight": 1}], [royal])
	check(split.ev_bb == 1.0, "board plays")
	var limits := Interrupted.new(game.get_legal_actions(hero), {"time_ms": -1, "max_samples": 13,
		"max_depth": 4, "stats": {}, "sample_seed": 11, "action_seed": 5}, null)
	var interrupted := Bare.new().decide(AiTurnWorker.make_snapshot(game, hero), hero, limits)
	check(interrupted.is_empty() and limits._samples == 1 and limits._last.analysis.pending_search, "last complete checkpoint")
	check(decide(game, Bare).analysis.solver == "closing_call", "priced call")
	check(decide(game, Missing).decision_label == "master unavailable", "broken table")
	side_pot()
	for n in [2, 3, 4, 5, 6]:
		for street in ["flop", "turn", "river"]:
			game = Deal.start(n, 100, 72 + n)
			while game.stage != street:
				if not game.apply_action("call" if game.get_to_call(game.current_player_index) else "check"):
					quit(1)
					return
			check(game.apply_action("raise", 137), "unseen size")
			hero = game.current_player_index
			var first := decide(game, Bare)
			check(first.analysis.get("solver") == "range_response" and first.analysis.get("review", 0) > 0, "review")
			for i in n:
				if i != hero:
					game.players[i].hole_cards = []
			var second := decide(game, Bare)
			check(first.analysis == second.analysis and first.action_type == second.action_type and first.amount == second.amount, "privacy")
			check(game.apply_action(first.action_type, first.amount), "legal")
	game = Deal.start(2, 50, 410)
	while game.stage != "river":
		if not game.apply_action("call" if game.get_to_call(game.current_player_index) else "check"):
			quit(1)
			return
	check(game.apply_action("all_in"), "river jam")
	var result := decide(game, Bare, 991)
	check(result.analysis.exact and result.analysis.worlds == 990, "river exhaustive")
	print("River ", result.analysis)
	if not errors:
		print("PASS closing calls, public responses and unseen sizes")
	quit(int(errors > 0))

func side_pot() -> void:
	# Three-way shove for 10/30/50 BB. The middle stack loses the main pot
	# to top set, wins the 40 BB side pot and gets back 11 BB versus a fold.
	var game := PokerRound.new()
	game.shuffle_rng.seed = 144
	game.initial_stack = 1000
	game.small_blind = 10
	game.big_blind = 20
	game.button_index = 0
	for i in 3:
		var p := game._make_player(i, "p", false, "simple", {})
		p.stack = [200, 1000, 600][i]
		game.players.append(p)
	game.start_next_hand()
	check(game.apply_action("all_in") and game.apply_action("all_in"), "nested commitments")
	check(game.current_player_index == 2 and Terminal.closes(game, 2), "short closing call")
	var holes := {0: cards("AS AH"), 1: cards("QC QD"), 2: cards("KC KD")}
	var value := Terminal.new().enumerate(game, 2, [{"holes": holes, "weight": 1.0}], [cards("AC 3H 7S 9D TC")])
	check(value.ev_bb == 11.0, "side pot and refund")
