extends SceneTree

const Buckets := preload("res://scripts/ai/master/buckets.gd")
const Table := preload("res://scripts/ai/master/table.gd")
const Pack := preload("res://tools/master/pack.gd")
var failures := 0

func _initialize() -> void:
	var path := "user://master-table-test-%d.bin" % OS.get_process_id()
	var rng := RandomNumberGenerator.new()
	rng.seed = 6789
	rng.randi()
	var state := {"iterations": 17, "rng": rng.state, "entries": {
		"a": {"visits": 3, "sum": [1.0, 2.0, 0.0, 0.0, 0.0, 0.0, 0.0]},
		"b": {"visits": 2, "sum": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 2.0]},
		"c": {"visits": 1, "sum": Table.zeros()}}}
	_check(Table.write(path, "checkpoint", "2p", state) == OK, "save")
	var saved := Table.read(path, "checkpoint", "2p")
	_check(saved.get("data") == state, "lossless checkpoint")
	var restored := RandomNumberGenerator.new()
	restored.state = saved.data.rng
	_check(restored.randi() == rng.randi(), "RNG restored")
	_check(Table.read(path, "runtime", "2p").error == "incompatible", "wrong type")
	var packed := Pack.pack(state.entries)
	_check(packed.cold == 1 and packed.rows.size() == 2, "cold exclusion")
	_check(Table.write(path, "runtime", "2p", packed.rows) == OK, "replace")
	var rows: Dictionary = Table.read(path, "runtime", "2p").data
	var mix := Table.lookup(rows, {"a": 0.75, "b": 0.25})
	_check(mix == [0.25, 0.5, 0.0, 0.0, 0.0, 0.0, 0.25], "manual frequencies")
	_check(Table.lookup(rows, {"c": 1.0}).is_empty(), "unseen")
	_check(Table.lookup({"a": PackedByteArray([1])}, {"a": 1.0}).is_empty(), "malformed")
	_check(Table.read(path, "runtime", "6p").error == "incompatible", "wrong shard")
	var corrupt := FileAccess.open(path, FileAccess.READ_WRITE)
	corrupt.seek(10)
	corrupt.store_8(255 - int(FileAccess.get_file_as_bytes(path)[10]))
	corrupt.close()
	_check(Table.read(path, "runtime", "2p").error == "checksum", "corruption")
	_check(Table.write(path, "runtime", "2p", {"a": PackedByteArray([255, 4, 0, 0, 0, 0, 0])}) == OK,
		"malformed payload with valid checksum")
	_check(Table.read(path, "runtime", "2p").error == "probabilities", "reject malformed shard")
	var old := var_to_bytes({"version": "old", "kind": "runtime", "shard": "2p", "data": rows})
	var compressed := old.compress(FileAccess.COMPRESSION_ZSTD)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_32(old.size())
	file.store_buffer(Table._digest(compressed, old.size()))
	file.store_buffer(compressed)
	file.close()
	_check(Table.read(path, "runtime", "2p").error == "incompatible", "wrong version")
	DirAccess.remove_absolute(path)
	_check(Table.read(path, "runtime", "2p").error == "missing", "absent")
	var board := [CardUtil.make_card(2, "S"), CardUtil.make_card(6, "S"), CardUtil.make_card(9, "H")]
	var draw := [CardUtil.make_card(14, "S"), CardUtil.make_card(13, "S")]
	var blocker := [draw[0], CardUtil.make_card(13, "H")]
	var plain := [CardUtil.make_card(14, "D"), blocker[1]]
	_check(Buckets.cards(draw, board) != Buckets.cards(blocker, board), "flush draw")
	_check(Buckets.cards(plain, board) != Buckets.cards(blocker, board), "blocker")
	_check(Buckets.cards(draw, board) == Buckets.cards([draw[1], draw[0]], board), "permutation")
	var game := PokerRound.new()
	game.shuffle_rng.seed = 12
	game.start_new_match(3, "simple")
	_check(Buckets.shard(game, 0) == "4p-50bb", "stack shard")
	_check(game.apply_action("raise", 55), "off-tree raise")
	var desc := Buckets.describe(game, game.current_player_index)
	_check(desc.off_tree and desc.keys.size() == 2 and game.current_bet == 55, "adjacent sizes")
	_check(desc == Buckets.describe(AiTurnWorker.make_snapshot(game, game.current_player_index),
		game.current_player_index), "only public data and actor")
	if failures == 0:
		print("PASS master table, checkpoint, size interpolation and visibility")
	quit(int(failures > 0))

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
