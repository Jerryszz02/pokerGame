extends SceneTree
const Trainer := preload("res://tools/master/v2/trainer.gd")
const Exporter := preload("res://tools/master/v2/export.gd")
const Library := preload("res://scripts/ai/master_v2/library.gd")
const Table := preload("res://scripts/ai/master/table.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 6:
		quit(1)
		return
	var trainer := Trainer.new(int(args[2]), int(args[3]), int(args[4]))
	var target := int(args[5])
	var stem := args[0].path_join(trainer.shard)
	var out := args[1].path_join(trainer.shard)
	if FileAccess.file_exists(stem + ".0") or FileAccess.file_exists(stem + ".1"):
		if not trainer.restore(stem) or trainer.state.iterations > target:
			printerr("No compatible generation")
			quit(1)
			return
	var start := Time.get_ticks_usec()
	var before: int = trainer.state.updates
	while trainer.state.iterations < target:
		if not trainer.step():
			printerr("Invalid trajectory at ", trainer.state.iterations)
			quit(1)
			return
		var limit := Time.get_ticks_usec() - start >= 4 * 3600 * 1000000
		if trainer.state.iterations % 24576 == 0 or trainer.state.iterations == target or limit:
			if not trainer.save(stem):
				printerr("Checkpoint failure")
				quit(1)
				return
			print("saved ", stem, " ", trainer.state.iterations)
			if limit and trainer.state.iterations < target:
				quit(3)
				return
	var packed := Exporter.pack(trainer.state.entries)
	if Table.write(out + ".bin", Library.FORMAT, trainer.shard, packed.data) != OK \
			or Library.read(args[1], trainer.shard) != packed.data or packed.metrics.max_tv > 0.0001:
		printerr("Bad export")
		quit(1)
		return
	var manifest: Dictionary = trainer.state.duplicate()
	manifest.erase("entries")
	manifest.erase("deals")
	manifest.erase("sampling")
	manifest.merge(packed.metrics)
	manifest.merge({"format": Library.FORMAT, "shard": trainer.shard, "sha256": FileAccess.get_sha256(out + ".bin"),
		"bytes": FileAccess.open(out + ".bin", FileAccess.READ).get_length(), "increment": trainer.state.updates - before,
		"seconds": (Time.get_ticks_usec() - start) * 0.000001, "peak": OS.get_static_memory_peak_usage()})
	var file := FileAccess.open(out + ".json.tmp", FileAccess.WRITE)
	file.store_string(JSON.stringify(manifest, "", true, true))
	file.close()
	if DirAccess.rename_absolute(out + ".json.tmp", out + ".json") != OK:
		quit(1)
		return
	print("PASS export ", out)
	quit()
