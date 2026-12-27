extends RefCounted
const Model := preload("res://scripts/ai/hard/table_model.gd")
var events := {}
var reads := {}

func _init(g: PokerRound, counts: Dictionary) -> void:
	for i in g.players.size():
		reads[i] = Model.tendencies(counts.get(i,{}))
		events[i] = []
	for event in g.public_action_history:
		events[event.actor].append(event)

func weight(s: int, hand: Array) -> float:
	var prior := StartingHandTable.class_strength(StartingHandTable.class_key(hand))
	var result := 1.0
	for event in events[s]:
		var power := Model.texture(hand,event.board_before,prior)
		result *= Model.likelihood(event,power,reads[s])
	return maxf(result,1e-12)

func pair(s: int, deck: Array, rng: RandomNumberGenerator) -> Array:
	var best := []
	var mass := 0.0
	for i in (10 if events[s].size() else 1):
		var a := rng.randi_range(0,deck.size()-1)
		var b := rng.randi_range(0,deck.size()-2)
		if b >= a:
			b += 1
		var hand := [deck[a],deck[b]]
		var w := weight(s,hand)
		mass += w
		if mass*rng.randf() < w:
			best = hand
	deck.erase(best[0])
	deck.erase(best[1])
	return best
