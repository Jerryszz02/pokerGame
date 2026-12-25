extends RefCounted
## c8ab037, Godot 4.7.stable.mono.official.5b4e0cb0f. Real hands with
## 1000 chips, 10/20 blinds. Call/check through earlier streets, then face
## a bet on the flop and river. No injected hands or simulated outcomes.

# Seats, street, strategy, decision seed, action, amount, label, raw RNG
# advances (randi steps), complete worlds. Headers show actor, hole and board.
const EXPECTED := [
	# 2 preflop 0 9♣ 3♠
	[2, "preflop", "simple", 36, "call", 0, "平跟入池", 2, 0],
	[2, "preflop", "medium", 36, "call", 0, "平跟入池", 2, 0],
	[2, "preflop", "hard", 36, "call", 0, "平跟入池", 2, 0],
	[2, "preflop", "hell", 36, "call", 0, "搜索跟注", 1812, 16],
	# 2 flop 0 9♣ 3♠ J♣ 4♠ K♠
	[2, "flop", "simple", 39, "fold", 0, "谨慎弃牌", 2, 0],
	[2, "flop", "medium", 39, "raise", 213, "EV加注", 5765, 120],
	[2, "flop", "hard", 39, "raise", 280, "EV加注", 15365, 320],
	[2, "flop", "hell", 39, "all_in", 980, "搜索全下", 1356, 16],
	# 2 turn 1 Q♣ 5♠ J♣ 4♠ K♠ 9♦
	[2, "turn", "simple", 40, "check", 0, "控池让牌", 0, 0],
	[2, "turn", "medium", 40, "raise", 40, "EV加注", 5645, 120],
	[2, "turn", "hard", 40, "raise", 27, "EV加注", 15045, 320],
	[2, "turn", "hell", 40, "raise", 20, "搜索加注", 1287, 16],
	# 2 river 0 9♣ 3♠ J♣ 4♠ K♠ 9♦ J♠
	[2, "river", "simple", 43, "fold", 0, "谨慎弃牌", 2, 0],
	[2, "river", "medium", 43, "raise", 213, "EV加注", 485, 120],
	[2, "river", "hard", 43, "raise", 160, "EV加注", 1285, 320],
	[2, "river", "hell", 43, "all_in", 980, "搜索全下", 280, 16],
	# 4 preflop 3 4♠ Q♥
	[4, "preflop", "simple", 38, "call", 0, "范围平跟", 4, 0],
	[4, "preflop", "medium", 38, "raise", 70, "范围开池", 4, 0],
	[4, "preflop", "hard", 38, "raise", 70, "范围开池", 4, 0],
	[4, "preflop", "hell", 38, "call", 0, "搜索跟注", 2964, 16],
	# 4 flop 2 5♠ 9♣ Q♣ 3♠ J♣
	[4, "flop", "simple", 43, "fold", 0, "谨慎弃牌", 2, 0],
	[4, "flop", "medium", 43, "raise", 160, "EV加注", 6380, 120],
	[4, "flop", "hard", 43, "raise", 160, "EV加注", 17133, 320],
	[4, "flop", "hell", 43, "fold", 0, "搜索弃牌", 2538, 16],
	# 4 turn 1 3♦ J♥ Q♣ 3♠ J♣ 9♠
	[4, "turn", "simple", 46, "check", 0, "控池让牌", 0, 0],
	[4, "turn", "medium", 46, "all_in", 0, "EV全下", 6336, 120],
	[4, "turn", "hard", 46, "all_in", 0, "EV全下", 16908, 320],
	[4, "turn", "hell", 46, "all_in", 980, "搜索全下", 2174, 16],
	# 4 river 2 5♠ 9♣ Q♣ 3♠ J♣ 9♠ 7♥
	[4, "river", "simple", 51, "fold", 0, "谨慎弃牌", 2, 0],
	[4, "river", "medium", 51, "raise", 320, "EV加注", 1625, 120],
	[4, "river", "hard", 51, "all_in", 0, "EV全下", 4432, 320],
	[4, "river", "hell", 51, "raise", 320, "搜索加注", 1036, 16],
]

static func position(seats: int, street: String) -> PokerRound:
	var game := PokerRound.new()
	game.shuffle_rng.seed = 7200 + seats
	game.start_new_match(seats - 1, "simple", {}, "fixture")
	while game.stage != street:
		var action := "check" if game.get_to_call(game.current_player_index) == 0 else "call"
		if not game.apply_action(action):
			return null
	if street in ["flop", "river"] and not game.apply_action("raise", 80):
		return null
	return game
