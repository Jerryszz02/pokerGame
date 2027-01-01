extends SceneTree
const T := preload("res://tools/master/v5/traversal.gd")
const A := T.A

func _initialize() -> void:
	var t := T.new()
	var tested := 0
	var branches := 0
	for i in 10000:
		var g = t.sampler.deal(2+i%5,50+50*(i%2),"private/"+str(i),i)
		var target: String = A.STREETS[i%4]
		while g.stage != target:
			if not g.apply_action("check" if not g.get_to_call(g.current_player_index) else "call"):
				quit(1)
				return
		var hero: int = g.current_player_index
		var moves := A.menu(g)
		var before := A.keys(g,moves)
		var twin = g.fork()
		for j in g.players.size():
			var p: Dictionary = g.players[j]
			p.name = "role/"+str(i+j)
			p.personality = {"name":"other"}
			p.difficulty = "hard"
			p.last_action_note = str(i)
			if j != hero:
				g.deck.cards.append_array(p.hole_cards)
				g.deck.cards.reverse()
				p.hole_cards = g.deck.draw(2)
		g.deck.cards.reverse()
		if before != A.keys(g,A.menu(g)) or moves != A.menu(g):
			printerr("Private state affected key ",i)
			quit(1)
			return
		tested += 1
		if i<100:
			for action in moves:
				var plain = twin.fork()
				plain.memoize = false
				var cached = twin.fork()
				for h in [plain,cached]:
					if not h.apply_action(action[0],action[1]):
						quit(1)
						return
					while h.stage!="hand_over":
						if not h.apply_action("call" if h.get_to_call(h.current_player_index) else "check"):
							quit(1)
							return
				if plain.winners != cached.winners or plain.side_pots != cached.side_pots:
					printerr("Cache mismatch")
					quit(1)
					return
				branches += 1
	print("PASS private replacements ",tested," settlement branches ",branches)
	quit()
