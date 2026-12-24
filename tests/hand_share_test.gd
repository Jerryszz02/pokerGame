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
	if failures == 0: print("Share privacy tests passed.")
	quit(failures)
