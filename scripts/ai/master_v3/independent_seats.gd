extends "res://scripts/ai/master_v3/prior.gd"
## Preserve the four marginal response assumptions while allowing a tighter
## and a looser player in the same simulated hand. The sampled type persists
## for that seat through every alternative and every subsequent response.
const Opposition := preload("res://scripts/ai/master_v3/opposition.gd")
var schedules := {}
var indices := {}
var base: Dictionary
var streams := {}

func _init(g: PokerRound, seed_value: int, shared: bool = false) -> void:
	super(g,{})
	base = reads.duplicate(true)
	var anchor := true
	for s in g.players.size():
		if s==g.current_player_index or g.players[s].status not in ["active","all_in"]:
			continue
		var picker := RandomNumberGenerator.new()
		picker.seed = ("seat-mixture/"+str(seed_value)+"/"+str(s)).sha256_text().left(15).hex_to_int()
		streams[s] = picker
		indices[s] = 0
		schedules[s] = []
		for block in 3:
			var order := []
			for j in 4:
				for k in 6:
					order.append(j)
			if not shared and not anchor:
				for j in range(order.size()-1,0,-1):
					var k := picker.randi_range(0,j)
					var tmp: int = order[k]
					order[k] = order[j]
					order[j] = tmp
			schedules[s].append_array(order)
		anchor = false

func pair(s: int, deck: Array, rng: RandomNumberGenerator) -> Array:
	var j: int = indices[s]
	indices[s] += 1
	var level: int = schedules[s][j] if j<schedules[s].size() else streams[s].randi_range(0,3)
	var shift: Array = Opposition.SHIFTS[level]
	var data: Dictionary = base[s].duplicate()
	data.pressure += shift[0]
	data.aggression += shift[1]
	reads[s] = data
	return super.pair(s,deck,rng)
