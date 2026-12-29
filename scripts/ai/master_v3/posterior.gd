extends "res://scripts/ai/master_v3/prior.gd"
## Update each seat only from events preceding the decision. The proposal
## sampler removes each selected pair before drawing the next seat.
const World := preload("res://scripts/ai/master_v3/world.gd")
var seats: int
var order := {}
var use_events: bool

func _init(g: PokerRound, counts: Dictionary, update := true) -> void:
	super(g,counts)
	seats = g.players.size()
	use_events = update
	var street := ""
	var raises := 0
	for event in g.public_action_history:
		if street != event.street:
			street = event.street
			raises = 0
		if not order.has(event.actor):
			order[event.actor] = []
		order[event.actor].append(raises)
		raises += int(event.increased_current_bet)
	for s in reads:
		var pressure := 0.0
		var aggression := 0.0
		if update:
			for event in events[s]:
				pressure *= 0.75
				aggression *= 0.75
				if event.increased_current_bet:
					aggression += 0.055
				elif event.paid > 0:
					pressure -= 0.055
					aggression -= 0.04
				else:
					aggression -= 0.02
		reads[s].pressure += clampf(pressure,-0.13,0.09)
		reads[s].aggression += clampf(aggression,-0.11,0.11)

func weight(s: int, hand: Array) -> float:
	if not use_events:
		return 1.0
	var mass := 1.0
	var prior := StartingHandTable.class_strength(StartingHandTable.class_key(hand))
	var features := {}
	for j in events[s].size():
		var e: Dictionary = events[s][j]
		var street: String = e.street
		if not features.has(street):
			features[street] = Model.texture(hand,e.board_before,prior)
		var pos := (s - int(e.button) + seats) % seats
		var late := pos == 0 or pos == seats - 1
		var size := float(e.paid) / maxi(1,e.pot_before)
		var spr := float(e.stack_before)/maxi(1,e.pot_before)
		var threshold: float = 0.38 + 0.03 * (e.active_count-2) + 0.045 * mini(3,order[s][j])
		threshold += 0.02 * log(1.0+spr) - (0.055 if late else 0.0)
		threshold -= 0.28 * float(reads[s].width)
		var power: float = features[street]
		var attack := 1.0 / (1.0 + exp(12.0 * (threshold + 0.24*size/(1.0+size)-power)))
		if e.increased_current_bet:
			mass *= 0.035 + 0.93 * attack
		elif e.paid > 0:
			var stay := 1.0 / (1.0 + exp(10.0 * (threshold - 0.20 + 0.4*size/(1.0+size)-power)))
			mass *= 0.05 + 0.90 * stay * (1.0-0.58*attack)
		else:
			mass *= 1.0-0.64*attack
	return maxf(mass,1e-12)

## Public forecast before observing the current seat's action. Marginalize
## unknown cards. Diagnostic strength bands are evaluated only after play.
func forecast(g: PokerRound, s: int, pairs: Array) -> Dictionary:
	var result := [0.0,0.0,0.0]
	var bands := [0.0,0.0,0.0,0.0]
	var mass := 0.0
	for pair_ in pairs:
		var w := weight(s,pair_)
		var power := World.strength(pair_,g.community_cards)
		var probs := World.probabilities(g,s,power,0.0,reads[s])
		for j in 3:
			result[j] += w * probs[j]
		bands[mini(3,int(4*power))] += w
		mass += w
	for p in [result,bands]:
		for j in p.size():
			p[j] /= mass
	return {"response":result,"holding":bands}
