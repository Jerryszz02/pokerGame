extends SceneTree
const Cards := preload("res://scripts/ai/master_v5/cards.gd")
func _initialize() -> void:
	var deck := Deck.new()
	deck.rng.seed = 45183
	var checks := 0
	for i in 500:
		deck.reset()
		deck.shuffle()
		var six := deck.draw(6)
		var made: int = HandEvaluator.evaluate(six).rank_value
		var total := 0
		for c in deck.cards:
			total += int(HandEvaluator.evaluate(six+[c]).rank_value>made)
			checks += 1
		if Cards.improvements(six,made)!=total:
			printerr("Mismatch ",six," ",total)
			quit(1)
			return
	print("PASS ",checks," turn improvement labels")
	quit()
