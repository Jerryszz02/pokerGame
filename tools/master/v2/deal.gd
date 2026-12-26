extends RefCounted

const Legacy := preload("res://tools/master/trainer.gd")

static func start(seats: int, bb: int, deal_seed: int) -> PokerRound:
	var game := PokerRound.new()
	game.record_events = false
	game.record_frames = false
	game.capture_decision_context = false
	game.shuffle_rng.seed = deal_seed
	game.start_new_match(seats - 1, "simple", Legacy.starting_config(bb), "os-v1")
	return game
