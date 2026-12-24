extends SceneTree

var failures := 0

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

func _init() -> void:
	var game := PokerRound.new()
	game.start_new_match(1,"simple")
	game.apply_action("call")
	game.apply_action("check")
	game.apply_action("all_in")
	game.apply_action("fold")
	var hand := game.completed_hand_record()
	var steps := HandShare.choices(hand)
	check(steps.size() == 2, "two human actions")
	if steps.size() == 2:
		for locale in ["zh_CN","en"]:
			GameLocalization.apply_choice(locale)
			var text := "\n".join(HandShare.question(hand,steps.back()))
			var result := "\n".join(HandShare.result(hand,steps.back()))
			check(text.contains("980") and text.contains(CardUtil.labels(game.community_cards)), "flop shove")
			check(not text.contains(hand.id) and not text.contains(hand.created_at) and not text.contains("AI 1"), "no identifiers")
			check(not text.contains(CardUtil.labels(game.players[1].hole_cards)) and not result.contains(CardUtil.labels(game.players[1].hole_cards)), "uncontested privacy")
			check(not text.contains("-20") and result.contains("-20") and result.contains("980"), "net and refund only on result")
			check(not "\n".join(HandShare.question(hand,steps.front())).contains(CardUtil.labels(game.community_cards)), "no future board")
		var altered := hand.duplicate(true)
		altered.frames[steps.back()].decision_context.hero = 1
		check(HandShare.question(altered,steps.back()).is_empty(), "reject AI")
		altered = hand.duplicate(true)
		altered.frames[steps.back()].decision_context.current_player_index = 1
		check(HandShare.question(altered,steps.back()).is_empty(), "reject wrong turn")
		for frame in altered.frames: frame.erase("decision_context")
		check(HandShare.choices(altered).is_empty() and not HandShare.result(altered,-1).is_empty(), "legacy summary only")
	game.start_new_match(1,"simple")
	game.apply_action("all_in")
	game.apply_action("call")
	hand = game.completed_hand_record()
	check("\n".join(HandShare.result(hand,-1)).contains(CardUtil.labels(game.players[1].hole_cards)), "actual showdown")
	_test_repeated_decision()
	_test_previous_street_all_in()
	if failures == 0: print("Share privacy tests passed.")
	quit(failures)

func _test_repeated_decision() -> void:
	var game := PokerRound.new()
	game.start_new_match(2,"simple")
	for move in [["call",0],["raise",100],["fold",0],["call",0],["raise",150],["fold",0]]:
		check(game.apply_action(move[0],move[1]), "repeated decision setup")
	var hand := game.completed_hand_record()
	var steps := HandShare.choices(hand)
	check(steps.size() == 3, "both preflop calls and the flop fold are shareable")
	if steps.size() != 3: return
	var second: Dictionary = hand.frames[steps[1]]
	check(second.decision_context.to_call == 80, "second call costs 80")
	second.decision_context = hand.frames[steps[0]].decision_context
	check(HandShare.question(hand,steps[1]).is_empty(), "reject a different decision on the same street")
	check(HandShare.choices(hand) == [steps[0],steps[2]], "other decisions remain usable")

func _test_previous_street_all_in() -> void:
	var game := PokerRound.new()
	game.start_new_match(2,"simple")
	# Seat 1 loses 100, then shoves the remaining 900 preflop next hand.
	for move in [["raise",100],["call",0],["fold",0],["check",0],["raise",100],["fold",0]]:
		check(game.apply_action(move[0],move[1]), "short stack setup")
	game.start_next_hand()
	for action in ["all_in","call","call","check","check","check","check","check","check"]:
		check(game.apply_action(action), "three-way all-in setup")
	var hand := game.completed_hand_record()
	var steps := HandShare.choices(hand)
	check(steps.size() == 4, "one question on each street")
	if steps.size() != 4: return
	for locale in ["zh_CN","en"]:
		GameLocalization.apply_choice(locale)
		for index in steps:
			var lines := HandShare.question(hand,index)
			check(lines.size() > 5 and lines[5].contains("900"), "all-in amount survives street changes")
