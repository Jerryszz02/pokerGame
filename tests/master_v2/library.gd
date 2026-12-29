extends SceneTree
const Exporter := preload("res://tools/master/v2/export.gd")
const Library := preload("res://scripts/ai/master_v2/library.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
const State := preload("res://scripts/ai/master_v2/state.gd")
const Trainer := preload("res://tools/master/v2/trainer.gd")
const Table := preload("res://scripts/ai/master/table.gd")
var metrics := {"streets": {}, "changes": 0, "max_tv": 0.0, "delta_bb": 0.0, "hands": 0}
var failed := false

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for seats in range(2, 7):
		for depth in [10, 50, 100, 200]:
			if not replay(args[0], seats, depth):
				printerr("Failed readback ", seats, " ", depth)
				quit(1)
				return
	print("PASS replay ", JSON.stringify(metrics))
	quit(int(failed or metrics.max_tv > 0.0001))

func replay(directory: String, seats: int, depth: int) -> bool:
	var shard := "%dp-%dbb" % [seats, depth]
	var stem := directory.path_join(shard)
	var state := Table.read(stem + ".checkpoint", "checkpoint", shard)
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(stem + ".json"))
	var data := Library.read(directory, shard)
	var full := {}
	if state.has("error") or state.data.config != Trainer.CONFIG or data.has("error") \
			or manifest.sha256 != FileAccess.get_sha256(stem + ".bin") \
			or Exporter.pack(state.data.entries, full).data != data:
		return false
	for trial in 48:
		var seed_value := 938457 + 10000 * seats + depth * 49 + trial
		var raw := play(seats, depth, seed_value, data, full, false)
		var packed := play(seats, depth, seed_value, data, full, true)
		metrics.delta_bb += packed - raw
		metrics.hands += 1
	return not failed

func play(n: int, depth: int, seed_value: int, data: Dictionary, full: Dictionary, packed: bool) -> float:
	var game := Trainer.Deal.start(n, depth, seed_value)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x742111
	while game.stage != "hand_over":
		var seat := game.current_player_index
		var opts := Policy.options(game)
		var draw := rng.randf()
		var pick: int = opts.slots.find(1)
		if seat == 0:
			var row := Library.resolve(game, seat, data)
			var p := Policy.prior(game, seat)
			if row.source != "prior":
				var key: String = row.desc.key if row.source == "primary" else row.desc.pool
				for i in p.size():
					p[i] = lerpf(p[i], full[key][i], row.blend)
			var before := Policy.project(opts, p)
			var after := Policy.project(opts, row.weights)
			pick = Policy.choose(after if packed else before, draw)
			if not packed:
				var m: Dictionary = metrics.streets.get(game.stage, {"primary": 0, "pool": 0, "prior": 0,
					"ess": 0, "se_sum": 0.0, "exposure_bb": 0.0})
				metrics.streets[game.stage] = m
				m[row.source] += 1
				m.ess += row.ess
				m.se_sum += 0.5 / sqrt(maxi(1, row.ess))
				var tv := Exporter.Pack.variation(before, after)
				m.exposure_bb += tv * (game.players[seat].stack + game.total_pot()) / game.big_blind
				metrics.changes += int(pick != Policy.choose(after, draw))
				metrics.max_tv = maxf(metrics.max_tv, tv)
		elif rng.randf() < 0.15:
			pick = rng.randi_range(0, opts.actions.size() - 1)
		var move: Dictionary = opts.actions[pick]
		if State.options(game).slots != opts.slots or not game.apply_action(move.action_type, move.amount):
			failed = true
			return 0.0
	return float(game.players[0].stack - game.initial_stack) / game.big_blind
