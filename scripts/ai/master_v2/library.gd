extends RefCounted
const Table := preload("res://scripts/ai/master/table.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
const State := preload("res://scripts/ai/master_v2/state.gd")
const FORMAT := "os7-ess-v1"
const DEFAULT := "res://tests/fixtures/master_v2"

static func read(directory: String, shard: String) -> Dictionary:
	var file := Table.read(directory.path_join(shard + ".bin"), FORMAT, shard)
	if file.has("error"):
		return file
	var data: Dictionary = file.data
	if not data.get("rows") is Dictionary or data.rows.is_empty() or not data.get("ess") is Dictionary:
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
