extends RefCounted
const State := preload("res://scripts/ai/master_v2/state.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
const Table := preload("res://scripts/ai/master/table.gd")
const FORMAT := "m3-avg-1"
var rows := {}

static func keys(g: PokerRound, s: int, opts: Dictionary) -> Array:
	var d := State.describe(g,s)
	var hole: Array = g.players[s].hole_cards
	var ace := int(hole[0].rank == 14 or hole[1].rank == 14)
	var strength := StartingHandTable.class_strength(StartingHandTable.class_key(hole))
	var texture := State.Buckets.cards(hole,g.community_cards)
	var draws := "none"
	if not g.community_cards.is_empty():
		var ranks := {}
		for c in g.community_cards + hole:
			ranks[c.rank] = true
		if ranks.has(14):
			ranks[1] = true
		var outs := 0
		for low in range(1,11):
			var hits := 0
			for x in range(low,low+5):
				hits += int(ranks.has(x))
			outs = maxi(outs,hits)
		draws = str(outs)
	var heavy := 0
	for e in g.public_action_history:
		if e.actor != s and e.increased_current_bet:
			heavy += 1 + int(e.paid >= e.pot_before)
	var feature := "%d/%d/%s/%d/%s" % [ace,int(5*strength),draws,mini(heavy,3),str(opts.slots)]
	return [d.key+"/"+feature, d.pool+"/"+str(ace)+"/"+draws, g.stage+"/"+texture+"/"+str(int(g.get_to_call(s)>0))]

func distribution(g: PokerRound, s: int, opts: Dictionary, base: Dictionary) -> Array:
	var move := {"action_type":base.action_type,"amount":base.amount}
	var names := keys(g,s,opts)
	var p := []
	p.resize(opts.actions.size())
	p.fill(0.0)
	if not opts.actions.has(move):
		opts.actions.append(move)
		p.append(0.0)
	p[opts.actions.find(move)] = 1.0
	return blend(names,opts.slots,p)

## The final probability retains the response model at a simulated node.
## No extra action is inserted in its legal menu.
func responses(g: PokerRound, s: int, opts: Dictionary) -> Array:
	var p := []
	p.resize(opts.actions.size()+1)
	p.fill(0.0)
	p[-1] = 1.0
	return blend(keys(g,s,opts),opts.slots,p)

func blend(names: Array, slots: Array, p: Array) -> Array:
	for j in range(names.size()-1,-1,-1):
		if not rows.has(names[j]):
			continue
		var row: Dictionary = rows[names[j]]
		var target := []
		for slot in slots:
			target.append(row.p[slot])
		if target.max() <= 0:
			continue
		Policy.normalize(target)
		if target.size()<p.size():
			target.append(0.0)
		var shrink: float = [0.7,0.35,0.16][j] * row.ess / (row.ess+24.0)
		for k in p.size():
			p[k] = lerpf(p[k],target[k],shrink)
	return p

func load_table(path: String) -> bool:
	var file := Table.read(path,FORMAT,"4p-50bb")
	if file.has("error") or file.data.is_empty():
		return false
	for key in file.data:
		var row: Dictionary = file.data[key]
		if row.ess <= 0 or not is_finite(row.ess) or row.p.size() != 7 or row.p.min() < 0:
			return false
		if not is_equal_approx(row.p.reduce(func(a,b): return a+b),1.0):
			return false
	rows = file.data
	return true
