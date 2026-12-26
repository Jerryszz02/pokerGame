extends RefCounted
const Table := preload("res://scripts/ai/master/table.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
const State := preload("res://scripts/ai/master_v2/state.gd")
const FORMAT := "os7-ess-v1"
const DEFAULT := "res://tests/fixtures/master_v2"

# The ordered array avoids encoding each long bucket name twice in large shards.
static func write(path: String, shard: String, data: Dictionary) -> Error:
	var status := Table.write(path, FORMAT, shard, data)
	if status != ERR_OUT_OF_MEMORY:
		return status
	var effective := PackedInt32Array()
	for key in data.rows:
		effective.append(data.ess[key])
	return Table.write(path, FORMAT, shard, {"rows": data.rows, "ordered_ess": effective})

static func read(directory: String, shard: String) -> Dictionary:
	var file := Table.read(directory.path_join(shard + ".bin"), FORMAT, shard)
	if file.has("error"):
		return file
	var data: Dictionary = file.data
	if not data.get("rows") is Dictionary or data.rows.is_empty():
		return {"error": "schema"}
	if data.has("ordered_ess"):
		if not data.ordered_ess is PackedInt32Array or data.ordered_ess.size() != data.rows.size() or data.has("ess"):
			return {"error": "schema"}
		data.ess = {}
		for key in data.rows:
			data.ess[key] = data.ordered_ess[data.ess.size()]
		data.erase("ordered_ess")
	if not data.get("ess") is Dictionary or data.ess.size() != data.rows.size():
		return {"error": "schema"}
	for key in data.rows:
		if not Table.valid_row(data.rows[key]) or not data.ess.get(key) is int or data.ess[key] < 1:
			return {"error": "row"}
	return data

static func resolve(game: PokerRound, seat: int, data: Dictionary, fixed := false) -> Dictionary:
	var desc := State.describe(game, seat)
	var weights := Policy.prior(game, seat)
	var source := "prior"
	var ess := 0
	var blend := 0.0
	for key in [desc.key, desc.pool]:
		if data.is_empty() or not data.rows.has(key):
			continue
		ess = data.ess[key]
		source = "primary" if key == desc.key else "pool"
		var cap := 0.30 if source == "primary" else 0.10
		blend = cap if fixed else cap * ess / (ess + 24.0)
		var row := Table.lookup(data.rows, {key: 1.0})
		for i in weights.size():
			weights[i] = lerpf(weights[i], row[i], blend)
		break
	return {"weights": weights, "source": source, "ess": ess, "blend": blend, "desc": desc}
