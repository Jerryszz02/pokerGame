extends RefCounted
const Buckets := preload("res://scripts/ai/master/buckets.gd")
const Table := preload("res://scripts/ai/master/table.gd")

## Round cumulative probabilities to conserve mass exactly. Split rows above
## the variation threshold into finer probability levels.
static func quantize(policy: Array, wide: bool = false) -> PackedByteArray:
	var scale := 65535 if wide else 255
	var row := PackedByteArray()
	row.resize(policy.size() * (2 if wide else 1))
	var cumulative := 0.0
	var prev := 0
	for i in policy.size():
		cumulative += policy[i]
		var next := roundi(cumulative * scale)
		if wide:
			row.encode_u16(i * 2, next - prev)
		else:
			row[i] = next - prev
		prev = next
	return row

static func variation(a: Array, b: Array) -> float:
	var loss := 0.0
	for i in a.size():
		loss += absf(a[i] - b[i])
	return loss * 0.5

static func pooled(entries: Dictionary) -> Dictionary:
	var groups := {}
	for key in entries:
		var pool := Buckets.pool_key(key)
		if pool.is_empty():
			continue
		if not groups.has(pool):
			groups[pool] = {"visits": 0, "sum": Table.zeros()}
		groups[pool].visits += entries[key].visits
		for i in Table.WIDTH:
			groups[pool].sum[i] += entries[key].sum[i]
	return groups

static func pack(entries: Dictionary, min_visits: int = 2) -> Dictionary:
	var groups := pooled(entries)
	var combined := entries.duplicate()
	combined.merge(groups)
	var pool_rows := 0
	var rows := {}
	var cold := 0
	var refined := 0
	var max_loss := 0.0
	var sum_loss := 0.0
	for key in combined:
		var entry: Dictionary = combined[key]
		var total := 0.0
		for weight in entry.sum:
			total += weight
		var secondary := groups.has(key)
		if entry.visits < (4 if secondary else min_visits) or total <= 0:
			cold += int(not secondary)
			continue
		pool_rows += int(secondary)
		var policy: Array = entry.sum.duplicate()
		for i in policy.size():
			policy[i] /= total
		rows[key] = quantize(policy)
		var loss := variation(policy, Table.lookup(rows, {key: 1.0}))
		if loss > 0.003:
			refined += 1
			rows[key] = quantize(policy, true)
			loss = variation(policy, Table.lookup(rows, {key: 1.0}))
		sum_loss += loss
		max_loss = maxf(max_loss, loss)
	return {"rows": rows, "pool_rows": pool_rows, "cold": cold, "refined": refined, "max_tv": max_loss,
		"mean_tv": sum_loss / maxi(1, rows.size())}
