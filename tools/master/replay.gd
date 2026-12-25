extends SceneTree
## Compare full-precision checkpoint rows with their deployed quantization on
## the same positions and action draws, without changing the trajectory.
const Buckets := preload("res://scripts/ai/master/buckets.gd")
const Table := preload("res://scripts/ai/master/table.gd")
const Policy := preload("res://scripts/ai/master/policy.gd")
const Trainer := preload("res://tools/master/trainer.gd")
const Pack := preload("res://tools/master/pack.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("Expected checkpoint directory")
		quit(1)
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 782112
	var hits := 0
	var pooled := 0
	var tested := 0
	var different := 0
	var max_tv := 0.0
	var total_bytes := 0
	for seats in range(2, 7):
		for bb in [10, 50, 100, 200]:
			var shard := "%dp-%dbb" % [seats, bb]
			var prefix := args[0].path_join(shard)
			var state := Table.read(prefix + ".checkpoint", "checkpoint", shard)
			var runtime := Table.read(prefix + ".bin", "runtime", shard)
			if state.has("error") or runtime.has("error") or state.data.config != Trainer.CONFIG \
					or Pack.pack(state.data.entries).rows != runtime.data:
				printerr("Incompatible or missing files for ", shard)
				quit(1)
				return
			total_bytes += int(runtime.bytes)
			var full: Dictionary = state.data.entries.duplicate()
			full.merge(Pack.pooled(state.data.entries))
			for trial in 64:
				var game := PokerRound.new()
				game.record_frames = false
				game.record_events = false
				game.capture_decision_context = false
				game.shuffle_rng.seed = rng.randi()
				game.start_new_match(seats - 1, "simple", Trainer.starting_config(bb))
				while game.stage != "hand_over":
					tested += 1
					var opts := Policy.options(game)
					var desc := Buckets.describe(game, game.current_player_index)
					var key: String = desc.key
					var move: int = opts.slots.find(1)
					var draw := rng.randf()
					if not runtime.data.has(key):
						key = Buckets.pool_key(key)
					if runtime.data.has(key):
						hits += 1
						pooled += int(key.begins_with("pool/"))
						var before := Policy.project(opts, full[key].sum)
						var after := Policy.project(opts, Table.lookup(runtime.data, {key: 1.0}))
						max_tv = maxf(max_tv, Pack.variation(before, after))
						move = Policy.choose(before, draw)
						different += int(move != Policy.choose(after, draw))
					var action: Dictionary = opts.actions[move]
					if not game.apply_action(action.action_type, action.amount):
						printerr("Illegal replay action")
						quit(1)
						return
	if total_bytes > Table.LIMIT or hits == 0 or max_tv > 0.01:
		printerr("Runtime budget or compression check failed: ", total_bytes, " bytes, variation=", max_tv)
		quit(1)
		return
	print("PASS master compression replay, bytes=", total_bytes, " positions=", tested, " hits=", hits, " pooled=", pooled,
		" action_changes=", different, " max_projected_tv=", max_tv)
	quit()
