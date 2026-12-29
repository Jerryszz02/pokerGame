extends "res://scripts/ai/master_v3/paired.gd"
## Integrate uncertain responses on the same legal tree. These are stress
## assumptions about unknown opponents, not inferred opponent identities.
## The simulated focal player retains its own continuation policy.
const SHIFTS := [[0.0,0.0],[0.08,-0.06],[-0.17,-0.10],[-0.20,0.40]]
var response_only := false

class Independent:
	var prior
	var reads: Dictionary

	func pair(s: int, deck: Array, rng: RandomNumberGenerator) -> Array:
		return prior.pair(s,deck,rng)

func batch(g: PokerRound, moves: Array, count: int, rng: RandomNumberGenerator,
		budget: AiStrategyBudget, bias := 0.0) -> Array:
	if count < SHIFTS.size():
		return super.batch(g,moves,count,rng,budget,bias)
	var original = ranges
	var neutral: Dictionary = original.reads
	if response_only:
		ranges = Independent.new()
		ranges.prior = original
	var result := []
	for i in SHIFTS.size():
		var part := count / SHIFTS.size() + int(i < count % SHIFTS.size())
		var reads := neutral.duplicate(true)
		for seat in reads:
			if seat != g.current_player_index:
				reads[seat].pressure += SHIFTS[i][0]
				reads[seat].aggression += SHIFTS[i][1]
		ranges.reads = reads
		var rows := super.batch(g,moves,part,rng,budget,bias)
		ranges.reads = neutral
		if rows.is_empty():
			ranges = original
			return []
		if result.is_empty():
			result = rows
			continue
		for j in rows.size():
			result[j].net.append_array(rows[j].net)
			result[j].sum += rows[j].sum
	ranges = original
	return result
