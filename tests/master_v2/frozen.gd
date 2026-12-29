extends SceneTree
const Master := preload("res://scripts/ai/master_v2/strategy.gd")
const Deal := preload("res://tools/master/v2/deal.gd")

func _initialize() -> void:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Master.Library.DEFAULT.path_join("manifest.json")))
	if manifest.library.size() != 20:
		quit(1)
		return
	for name in manifest.library:
		var path := Master.Library.DEFAULT.path_join(name)
		if FileAccess.get_sha256(path) != manifest.library[name].sha256:
			quit(1)
			return
	for n in range(2, 7):
		for depth in [10, 50, 100, 200]:
			var game := Deal.start(n, depth, 55551)
			if not game.apply_action("raise", game.big_blind * 3 + 1):
				quit(1)
				return
			var seat := game.current_player_index
			var first := decide(game)
			game.deck.cards.reverse()
			for i in n:
				if i != seat:
					game.players[i].hole_cards = []
					game.players[i].personality = {"name": "Rock"}
			var second := decide(game)
			if first != second or first.analysis.shard != "%dp-%dbb" % [n, depth] \
					or first.diagnostics.fallback_strategy != "" or first.analysis.mode != "both" \
					or first.analysis.worlds != 12 or not game.apply_action(first.action_type, first.amount):
				printerr("Frozen replay mismatch ", n, " ", depth, " ", first)
				quit(1)
				return
	print("PASS frozen M2 checksums, private-card invariance and fixed trajectories")
	quit()

func decide(game: PokerRound) -> Dictionary:
	var request := AiStrategy.candidate("master_v2", "m2", Master, 3111, 103, 13, 4)
	var result := AiDecision.decide_offline(game, game.current_player_index, request)
	result.diagnostics.erase("elapsed_us")
	return result
