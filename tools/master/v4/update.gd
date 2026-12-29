extends RefCounted
## Shared by the exhaustive tests and Hold'em. Updates are buffered until
## the traverser's entire tree has returned. q is prefix probability only.
const Policy := preload("res://scripts/ai/master/policy.gd")

static func matching(regret: Array, initial: Array) -> Array:
	var p := []
	for r in regret:
		p.append(maxf(0.0,r))
	return Policy.normalize(p) if p.max() > 0.0 else initial.duplicate()

static func proposal(p: Array, explore: float) -> Array:
	var q := []
	for a in p:
		q.append(lerpf(a,1.0/p.size(),explore))
	return q

## Marginalize a latent draw between whole opponent histories. Mixing
## independently at each node would assign a different trajectory law.
static func mixture(policy_q: Array, posterior: float) -> Array:
	if posterior==1.0:
		return policy_q
	var result := []
	for prob in policy_q:
		result.append(posterior*prob+(1.0-posterior)/policy_q.size())
	return result

static func posterior_after(posterior: float, policy_prob: float, prob: float) -> float:
	return posterior*policy_prob/prob if posterior!=1.0 else 1.0

static func corrected(baseline: Array, chosen: int, child: float, prob: float) -> Array:
	var values := baseline.duplicate()
	values[chosen] += (child - baseline[chosen])/prob
	return values

static func expected(p: Array, values: Array) -> float:
	var v := 0.0
	for i in p.size():
		v += p[i]*values[i]
	return v

static func increment(p: Array, values: Array, own: float, other: float,
		q: float, chance := 1.0, normalizer := 1.0) -> Dictionary:
	var ev := expected(p,values)
	var cf := chance*other/q
	var mass := chance*own/(q*normalizer)
	var regret := []
	var average := []
	for i in p.size():
		regret.append(cf*(values[i]-ev))
		average.append(mass*p[i])
	return {"regret":regret,"sum":average,"mass":mass,"cf":cf,"ev":ev}

static func empty(n: int) -> Dictionary:
	var zeros := []
	zeros.resize(n)
	zeros.fill(0.0)
	return {"regret":zeros,"sum":zeros.duplicate(),"mass":0.0,"square":0.0,"visits":0}

static func add(row: Dictionary, delta: Dictionary, weight := 1.0) -> void:
	for i in row.regret.size():
		row.regret[i] += weight*delta.regret[i]
		row.sum[i] += weight*delta.sum[i]
	row.mass += weight*delta.mass
	row.square += weight*delta.mass*delta.mass
	row.visits += 1
