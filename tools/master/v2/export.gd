extends RefCounted
const Library := preload("res://scripts/ai/master_v2/library.gd")
const Table := preload("res://scripts/ai/master/table.gd")
const Pack := preload("res://tools/master/pack.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")

static func pack(entries: Dictionary, full := {}) -> Dictionary:
	var pools := {}
	for key in entries:
		var row: Dictionary = entries[key]
		if not pools.has(row.pool):
			pools[row.pool] = {"visits": 0, "square": 0.0, "sum": Table.zeros()}
		var pool: Dictionary = pools[row.pool]
		pool.visits += row.visits
		pool.square += row.square
		for i in 7:
			pool.sum[i] += row.sum[i]
	var data := {"rows": {}, "ess": {}}
	var metrics := {"primary": 0, "pool": 0, "cold": 0, "max_tv": 0.0, "effective": 0.0}
	for rows in [entries, pools]:
		for key in rows:
			var row: Dictionary = rows[key]
			var mass: float = row.sum.reduce(func(a, b): return a + b, 0.0)
			var ess: float = mass * mass / row.square
			var secondary: bool = key.begins_with("pool/")
			if row.visits < (4 if secondary else 2) or ess < 1.5:
				metrics.cold += 1
				continue
			var p := Policy.normalize(row.sum.duplicate())
			full[key] = p
			data.rows[key] = Pack.quantize(p, true)
			data.ess[key] = maxi(1, floori(ess + 1e-8))
			metrics["pool" if secondary else "primary"] += 1
			if not secondary:
				metrics.effective += ess
			var tv := Pack.variation(p, Table.lookup(data.rows, {key: 1.0}))
			metrics.max_tv = maxf(metrics.max_tv, tv)
	return {"data": data, "metrics": metrics}
