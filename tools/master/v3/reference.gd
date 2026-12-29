extends RefCounted
## Independent diagnostic prior. Freeze these conventions across candidates.
const Frozen := preload("res://scripts/ai/master_v2/ranges.gd")
var posterior: Frozen
var reads := {}

func _init(g: PokerRound) -> void:
	posterior = Frozen.new(g,g.current_player_index,{})
	reads = posterior.trends

func pair(s: int, deck: Array, rng: RandomNumberGenerator) -> Array:
	var chosen := []
	var total := 0.0
	for j in (8 if posterior.evidence[s].size() else 1):
		var a := rng.randi_range(0,deck.size()-1)
		var b := rng.randi_range(0,deck.size()-2)
		if b >= a:
			b += 1
		var possible := [deck[a],deck[b]]
		var mass := posterior.likelihood(s,possible)
		total += mass
		if rng.randf() * total < mass:
			chosen = possible
	deck.erase(chosen[0])
	deck.erase(chosen[1])
	return chosen
