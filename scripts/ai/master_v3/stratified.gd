extends "res://scripts/ai/master_v3/pinned.gd"
## Independent development trial. Balance each random coordinate within a
## batch while preserving the sampled private ranges and all legal actions.
const Rollout := preload("res://scripts/ai/master_v3/world.gd")
const BOARD := 1
const REPLY := 2

class Design:
	var deck := []
	var columns := {}
	var index := 0
	var count: int
	var current: int
	var seats: int
	var seed_prefix: String
	var flags: int

	func _init(g: PokerRound, source: RandomNumberGenerator, n: int, mask: int) -> void:
		count = n
		flags = mask
		seats = g.players.size()
		current = g.community_cards.size()
		seed_prefix = "strata/%d/%d/" % [source.seed,source.state]
		if (flags & BOARD) and current < 5:
			var known: Array = g.community_cards + g.players[g.current_player_index].hole_cards
			for rank in CardUtil.RANKS:
				for suit in CardUtil.SUITS:
					var card := CardUtil.make_card(rank,suit)
					if not known.has(card):
						deck.append(card)

	func uniform(column: int) -> float:
		if not columns.has(column):
			var rng := RandomNumberGenerator.new()
			rng.seed = (seed_prefix+str(column)).sha256_text().left(15).hex_to_int()
			var order := range(count)
			for i in range(count-1,0,-1):
				var j := rng.randi_range(0,i)
				var tmp: int = order[i]
				order[i] = order[j]
				order[j] = tmp
			# Independent jitter preserves the uniform marginal when the number
			# of available cards is not divisible by the number of simulations.
			var draws := PackedFloat64Array()
			for slot in order:
				draws.append((slot + float(rng.randi())/4294967296.0)/count)
			columns[column] = draws
		return columns[column][index]

	func prepare(w: Dictionary) -> void:
		# All proposed actions in a world must use identical random draws.
		if w.has("stratum"):
			return
		w.stratum = index
		if (flags & BOARD) and current < 5:
			var available := deck.duplicate()
			for pair in w.opponents:
				available.erase(pair[0])
				available.erase(pair[1])
			for j in range(current,5):
				w.board[j] = available.pop_at(floori(uniform(j)*available.size()))
		if (flags & REPLY):
			for s in seats:
				w.draws[current*10+s] = [uniform(10+2*s),uniform(11+2*s)]
		index += 1

class TrialWorld extends Rollout:
	var design: Design
	func load_world(root: PokerRound, opponents: Array, world: Dictionary) -> void:
		design.prepare(world)
		super.load_world(root,opponents,world)

class Opening extends Search:
	var design: Design
	var flags: int
	func simulation() -> World:
		var w := TrialWorld.new()
		w.design = design
		return w

	func batch(g: PokerRound, moves: Array, count: int, rng: RandomNumberGenerator,
			budget: AiStrategyBudget, bias := 0.0) -> Array:
		design = Design.new(g,rng,count,flags)
		return super.batch(g,moves,count,rng,budget,bias)

class Later extends Solver:
	var design: Design
	var flags: int
	func simulation() -> World:
		var w := TrialWorld.new()
		w.design = design
		return w

	func batch(g: PokerRound, moves: Array, count: int, rng: RandomNumberGenerator,
			budget: AiStrategyBudget, bias := 0.0) -> Array:
		design = Design.new(g,rng,count,flags)
		return super.batch(g,moves,count,rng,budget,bias)

func mask() -> int:
	return BOARD | REPLY

func decide(g: PokerRound, s: int, budget: AiStrategyBudget) -> Dictionary:
	var base: Dictionary
	var solver: Search
	if g.stage=="preflop":
		base = Pre.decide(g,s,PersonalityProfiles.normalize_profile(g.players[s].personality),{},budget.action_rng.randf())
		if g.get_to_call(s)<6*g.big_blind and g.get_to_call(s)<g.players[s].stack:
			return base
		var pre := Opening.new()
		pre.flags = mask()
		solver = pre
	else:
		var opts := Policy.options(g)
		var p := Policy.project(opts,Policy.prior(g,s))
		base = opts.actions[Policy.choose(p,budget.action_rng.randf())].duplicate()
		base.decision_label = "M3 prior"
		var post := Later.new()
		post.flags = mask()
		solver = post
	if budget.max_depth<1:
		return base
	if not budget.checkpoint(base,1,0):
		return {}
	solver.ranges = Ranges.new(g,{})
	solver.solve(g,budget,Search.ActionTree.actions(g,[0.0,0.55,1.0]))
	return {}
