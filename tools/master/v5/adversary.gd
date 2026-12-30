extends RefCounted
## Development attacker, never included in the M5 training or play packages.
## One sampled trajectory per root. All strategy inputs come from the
## decision snapshot supplied to this seat by the standard offline interface.
const A := preload("res://scripts/ai/master_v5/abstraction.gd")
const L := preload("res://tools/master/v5/ledger.gd")
const P := L.P
static var rows := {}
static var trace := []
static var learning := false

func decide(g: PokerRound, _seat: int, budget: AiStrategyBudget) -> Dictionary:
	var moves := A.menu(g)
	var key: String = A.keys(g,moves)[2]
	var p := P.uniform(moves.size())
	if rows.has(key):
		p = L.policy(rows[key],not learning)
	var q := P.explore(p) if learning else p
	var j := P.pick(q,budget.action_rng)
	if learning:
		trace.append([key,p,q,j])
	return {"action_type":moves[j][0],"amount":moves[j][1],"decision_label":"challenge"}

static func update(gain: float, batch: int) -> void:
	var deltas := {}
	var own := 1.0
	var prefix := 1.0
	for i in trace.size():
		var event: Array = trace[i]
		var p: PackedFloat64Array = event[1]
		var q: PackedFloat64Array = event[2]
		var j: int = event[3]
		var suffix := gain
		for t in range(i+1,trace.size()):
			var u: Array = trace[t]
			suffix *= u[1][u[3]]/u[2][u[3]]
		var values := PackedFloat64Array()
		values.resize(p.size())
		values[j] = suffix/q[j]
		L.add_root(deltas,event[0],L.delta(p,values,L.weights(1,own,1,prefix)))
		own *= p[j]
		prefix *= q[j]
	for k in deltas:
		rows[k] = L.commit(rows.get(k,PackedFloat64Array()),deltas[k],batch)
	trace.clear()
