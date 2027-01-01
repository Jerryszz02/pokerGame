extends RefCounted
const P := preload("res://scripts/ai/master_v5/probability.gd")
# A root delta stores both masses, regrets, average numerators and weighted EV.
# Aggregate rows additionally keep support and per-action second moments.
enum {VISITS, ROOTS, POSITIVE, BATCHES, LAST, CF, CF2, CF_MAX, AVG, AVG2, AVG_MAX, LAST_POS, WIDTH}

static func weights(chance_ratio: float, own: float, other: float, proposal: float) -> Array:
	return [chance_ratio*other/proposal,chance_ratio*own/proposal]

static func delta(p, values, mass: Array) -> PackedFloat64Array:
	var n: int = p.size()
	var ev := 0.0
	for i in n:
		ev += p[i]*values[i]
	var d := PackedFloat64Array([1.0,mass[0],mass[1]])
	for i in n:
		d.append(mass[0]*(values[i]-ev))
	for i in n:
		d.append(mass[1]*p[i])
	for i in n:
		d.append(mass[0]*values[i])
	return d

static func add_root(rows: Dictionary, key: String, d: PackedFloat64Array) -> void:
	if rows.has(key):
		var old: PackedFloat64Array = rows[key]
		for j in d.size():
			d[j] += old[j]
	rows[key] = d

static func commit(row: PackedFloat64Array, d: PackedFloat64Array, batch: int) -> PackedFloat64Array:
	var n := int((d.size()-3)/3)
	if row.is_empty():
		row.resize(WIDTH+5*n)
		row[LAST_POS] = -1
	row[VISITS] += d[0]
	row[ROOTS] += 1
	row[LAST] = batch
	if d[1] > 0 and d[2] > 0:
		row[POSITIVE] += 1
		if row[LAST_POS] != batch:
			row[BATCHES] += 1
			row[LAST_POS] = batch
	for i in 2:
		var k := CF+3*i
		row[k] += d[1+i]
		row[k+1] += d[1+i]*d[1+i]
		row[k+2] = maxf(row[k+2],d[1+i])
	for i in 3*n:
		row[WIDTH+i] += d[3+i]
	for i in n:
		var value := d[3+2*n+i]
		row[WIDTH+3*n+i] += value*value
		row[WIDTH+4*n+i] = maxf(row[WIDTH+4*n+i],absf(value))
	return row

static func ess(row, k: int) -> float:
	return row[k]*row[k]/row[k+1] if row[k+1] > 0 else 0.0

static func support(row) -> Array:
	if row.is_empty():
		return [0,0,0,0,1,1]
	return [int(row[POSITIVE]),int(row[BATCHES]),ess(row,CF),ess(row,AVG),
		row[CF_MAX]/row[CF] if row[CF] else 1.0,row[AVG_MAX]/row[AVG] if row[AVG] else 1.0]

static func qualified(s: Array, strict: bool) -> bool:
	return s[0] >= (64 if strict else 16) and s[1] >= (16 if strict else 8) and (
		minf(s[2],s[3]) >= (32 if strict else 8) and maxf(s[4],s[5]) <= (0.1 if strict else 0.25))

static func policy(row: PackedFloat64Array, average := false) -> PackedFloat64Array:
	var n := int((row.size()-WIDTH)/5)
	var start := WIDTH+(n if average else 0)
	return P.match_regrets(row.slice(start,start+n))
