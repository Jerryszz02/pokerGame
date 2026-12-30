extends RefCounted

static func uniform(n: int) -> PackedFloat64Array:
	var p := PackedFloat64Array()
	p.resize(n)
	p.fill(1.0/n)
	return p

static func match_regrets(values) -> PackedFloat64Array:
	var p := PackedFloat64Array()
	var total := 0.0
	for v in values:
		p.append(maxf(0,v))
		total += p[-1]
	if total == 0:
		return uniform(p.size())
	for i in p.size():
		p[i] /= total
	return p

static func pick(p, rng: RandomNumberGenerator) -> int:
	var u := rng.randi()/4294967296.0
	var last := -1
	for i in p.size():
		if p[i] > 0:
			last = i
		u -= p[i]
		if u < 0:
			return i
	return last

static func explore(p) -> PackedFloat64Array:
	var q := PackedFloat64Array()
	for x in p:
		q.append(0.9*x+0.1/p.size())
	return q
