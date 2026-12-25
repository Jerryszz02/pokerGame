extends SceneTree
const Trainer := preload("res://tools/master/trainer.gd")
const Table := preload("res://scripts/ai/master/table.gd")
const Pack := preload("res://tools/master/pack.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 6 or not args[0].is_absolute_path():
		_fail("Expected absolute-output-directory seats bb target-iterations seed save-every")
		return
	for i in range(1, 6):
		if not args[i].is_valid_int():
			_fail("Expected integer arguments")
			return
	var seats := int(args[1])
	var bb := int(args[2])
	var target := int(args[3])
	var interval := int(args[5])
	if seats < 2 or seats > 6 or bb not in [10, 50, 100, 200] or target < 1 or interval < 1:
		_fail("Expected 2..6 seats, 10, 50, 100 or 200 BB and positive counts")
		return
	if DirAccess.make_dir_recursive_absolute(args[0]) != OK:
		_fail("Cannot create output directory")
		return
	var trainer := Trainer.new(seats, bb, int(args[4]))
	var stem := args[0].path_join(trainer.shard())
	var checkpoint := stem + ".checkpoint"
	if FileAccess.file_exists(checkpoint) and not trainer.restore(checkpoint):
		_fail("Incompatible checkpoint. Choose a new directory or restore a valid file")
		return
	var first := trainer.iterations
	if first > target:
		_fail("Checkpoint is past target")
		return
	var started := Time.get_ticks_usec()
	while trainer.iterations < target:
		if not trainer.step():
			_fail("Invalid transition or payoff at iteration %d" % trainer.iterations)
			return
		var expired := Time.get_ticks_usec() - started >= 4 * 3600 * 1000000
		if trainer.iterations % interval == 0 or expired or trainer.iterations == target:
			if Table.write(checkpoint, "checkpoint", trainer.shard(), trainer.snapshot()) != OK:
				_fail("Checkpoint write failed")
				return
			print("saved ", trainer.shard(), " iterations=", trainer.iterations, " buckets=", trainer.entries.size())
		if expired and trainer.iterations < target:
			_fail("Four-hour batch limit reached, checkpoint saved")
			return
	var packed := Pack.pack(trainer.entries)
	var rows: Dictionary = packed.rows
	packed.erase("rows")
	var path := stem + ".bin"
	if rows.is_empty() or Table.write(path, "runtime", trainer.shard(), rows) != OK:
		_fail("Empty or oversized shard or output write error")
		return
	var verified := Table.read(path, "runtime", trainer.shard())
	if verified.get("data") != rows:
		_fail("Readback failed")
		return
	packed.merge({"version": Table.FORMAT, "config": Trainer.CONFIG, "shard": trainer.shard(),
		"iterations": target, "seed": trainer.seed_value, "terminals": trainer.terminals,
		"rows": rows.size(), "sha256": FileAccess.get_sha256(path),
		"bytes": verified.bytes, "raw_bytes": verified.raw_bytes})
	var manifest := FileAccess.open(stem + ".json", FileAccess.WRITE)
	if manifest == null:
		_fail("Cannot write manifest")
		return
	manifest.store_line(JSON.stringify(packed, "\t", true, true))
	manifest.close()
	var seconds := (Time.get_ticks_usec() - started) * 0.000001
	print("PASS ", JSON.stringify(packed), " elapsed_s=", seconds, " iterations/s=", (target - first) / seconds,
		" peak_bytes=", OS.get_static_memory_peak_usage(), " checkpoint_bytes=", FileAccess.open(checkpoint, FileAccess.READ).get_length())
	quit()

func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
