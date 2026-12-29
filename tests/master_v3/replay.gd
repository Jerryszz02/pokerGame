extends SceneTree
const Trainer := preload("res://tools/master/v3/trainer.gd")
const Research := preload("res://scripts/ai/master_v3/research.gd")
const Bank := Trainer.Bank

func _initialize() -> void:
	for external in [false,true]:
		for toy in [false,true]:
			if not replay(external,toy,false) or not replay(external,toy,true):
				printerr("Failed checkpoint replay ",external,toy)
				quit(1)
				return
	if not public_range():
		printerr("Range or public information mismatch")
		quit(1)
		return
	print("PASS sampled traversal replay, card removal and public model invariance")
	quit()

func replay(external: bool, toy: bool, centered: bool) -> bool:
	var a := Trainer.new(76501,external,toy,centered)
	var b := Trainer.new(76501,external,toy,centered)
	for i in 48:
		if not a.step():
			return false
	if not b.restore(bytes_to_var(var_to_bytes(a.snapshot()))):
		return false
	for i in 32:
		if not a.step() or not b.step():
			return false
	return a.snapshot() == b.snapshot() and a.peak > 0 and a.terminals > 0

func public_range() -> bool:
	var g := Bank.start(6,100,"invariance")
	if not g.apply_action("raise",167) or not g.apply_action("call"):
		return false
	var s := g.current_player_index
	var snap := AiTurnWorker.make_snapshot(g,s)
	var ranges := Research.Posterior.new(snap,{})
	var rng := RandomNumberGenerator.new()
	rng.seed = 202612
	for i in 100:
		var w := Research.Search.World.sample(snap,rng,ranges)
		var all: Array = w.board + snap.players[s].hole_cards
		for pair in w.opponents:
			all.append_array(pair)
		var used := {}
		for c in all:
			used[CardUtil.card_key(c)] = true
		if used.size() != all.size():
			return false
	for settings in [{"history":"hand"},{"history":"table","deep":true},{"history":"none","verify":false}]:
		if not Research.configure(settings):
			return false
		var req := AiStrategy.candidate("m3","replay",Research,77,92,19,4)
		var a := AiDecision.decide_offline(g,s,req)
		g.deck.cards.reverse()
		for j in g.players.size():
			if j != s:
				var previous: Array = g.players[j].hole_cards
				g.players[j].hole_cards = g.deck.draw(2)
				g.deck.cards.append_array(previous)
		if not Bank.Arena.valid_deck(g):
			return false
		var b := AiDecision.decide_offline(g,s,req)
		a.diagnostics.erase("elapsed_us")
		b.diagnostics.erase("elapsed_us")
		if a != b or a.diagnostics.fallback_strategy != "":
			return false
	return true
