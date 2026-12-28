extends "res://scripts/ai/master_v3/opposition.gd"
## A free flop check retains future options. Compare every surviving bet
## with that check under the same cards and the same response draws.
var guard := "consensus"
var block := 24

static func find(rows: Array, move: Dictionary) -> Dictionary:
	for r in rows:
		if r.move == move:
			return r
	return {}

## Estimate the variation between response assumptions. Remove the expected
## variance of the sample means within each assumption before taking the root.
func dispersion(bet: Array, check: Array) -> float:
	var k := SHIFTS.size()
	if block<=0 or block%k or bet.size()%block or bet.size()/k<2:
		return 0.0
	var n := bet.size()/k
	var sums := PackedFloat64Array()
	var squares := PackedFloat64Array()
	sums.resize(k)
	squares.resize(k)
	var mean := 0.0
	for i in bet.size():
		var j := (i%block)*k/block
		var diff: float = bet[i]-check[i]
		sums[j] += diff
		squares[j] += diff*diff
		mean += diff/bet.size()
	var between := 0.0
	var within := 0.0
	for j in k:
		between += pow(sums[j]/n-mean,2)/(k-1)
		within += (squares[j]-sums[j]*sums[j]/n)/(k*n*(n-1))
	return sqrt(maxf(0.0,between-within))

func combine(first: Array, review: Array) -> Array:
	var rows := super.combine(first,review)
	var check := find(rows,{"action_type":"check","amount":0})
	if check.is_empty():
		return rows
	for r in rows:
		if r.move.action_type not in ["raise","all_in"]:
			continue
		if guard=="consensus":
			for group in [first,review]:
				var edge: float = find(group,r.move).score-find(group,check.move).score
				if edge<=0:
					r.score = minf(r.score,check.score+edge-1e-9)
		else:
			r.score -= dispersion(r.net,check.net)
	rows.sort_custom(func(a,b): return a.score>b.score)
	return rows
