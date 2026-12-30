extends RefCounted
const T := preload("res://tools/master/v5/traversal.gd")
const A := T.A
const L := T.Ledger
var sampler := T.Sampler.new()
var error := ""

func partition(n: int, bb: int) -> Dictionary:
	var deals := {}
	var core := {}
	for pos in n:
		for hand in sampler.pairs:
			var id := "%d:%s" % [pos,hand]
			deals[id] = [0,0]
			var order := pos if n == 2 else posmod(pos-3,n)
			for opener in range(0 if order == n-1 else -1,order):
				var g := sampler.deal(n,bb,"inventory/%d/%d/%s/%d"%[n,bb,id,opener],0,id)
				for j in order:
					if not g.apply_action("raise" if j == opener else "fold",40 if j == opener else 0):
						error = "unreachable prefix"
						return {}
				if g.current_player_index != sampler.hero or g.stage != "preflop":
					error = "wrong actor"
					return {}
				var moves := A.menu(g)
				var k: String = A.keys(g,moves)[0]
				if core.has(k) or not ["raise",g.current_bet+g.min_raise,"m"] in moves:
					error = "duplicate or no minimum"
					return {}
				core[k] = [id,opener]
	return {"deals":deals,"core":core}

static func classify(s: Array) -> String:
	if s[0] == 0:
		return "zero"
	if s[0] < 40:
		return "urgent"
	if s[0] < 64:
		return "short"
	return "qualified" if L.qualified(s,true) else "quality"

static func distribution(grid: Dictionary, rows: Dictionary) -> Dictionary:
	var deficits := {}
	var total := 0.0
	var urgent := false
	for key in grid.core:
		var s := L.support(rows.get(key,[]))
		if s[0] < 40:
			urgent = true
			break
	for key in grid.core:
		var s := L.support(rows.get(key,[]))
		if L.qualified(s,true) or (urgent and s[0] >= 40):
			continue
		var need := maxf(1.0-s[0]/(40.0 if urgent else 64.0),1.0-s[1]/16.0)
		need = maxf(need,1.0-minf(s[2],s[3])/32.0)
		if maxf(s[4],s[5]) > 0.1:
			need = maxf(need,0.25)
		var item: Array = grid.core[key]
		if not deficits.has(item[0]):
			deficits[item[0]] = {}
		deficits[item[0]][item[1]] = need
		total += need
	for id in grid.deals:
		var need: float = 1.0-grid.deals[id][0]/100.0
		if need > 0:
			if not deficits.has(id):
				deficits[id] = {}
			deficits[id][-2] = need
			total += need
	for id in deficits:
		for route in deficits[id]:
			deficits[id][route] /= total
	return deficits
