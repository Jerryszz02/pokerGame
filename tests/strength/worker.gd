extends SceneTree

const Table := preload("res://tests/strength/table.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		printerr("Use python3 tools/strength.py --help")
		quit(2)
		return
	var batch: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var table := Table.new()
	table.configure(batch.config)
	var began := Time.get_ticks_msec()
	for job in batch.jobs:
		if Time.get_ticks_msec() - began >= batch.get("limit_ms", 28800000):
			printerr("Time limit reached before ", job.id)
			quit(3)
			return
		var start := Time.get_ticks_usec()
		var result := {"job": job, "arms": []}
		for hero in batch.config.arms:
			var arm := []
			result.arms.append(arm)
			for rotation in int(job.seats):
				if not table.error.is_empty():
					break
				arm.append(table.play(job, hero, rotation))
		result.error = table.error
		result.duration_us = Time.get_ticks_usec() - start
		var path := args[1].path_join(job.id + ".json")
		var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
		if file == null:
			quit(1)
			return
		file.store_string(JSON.stringify(result))
		file.close()
		if DirAccess.rename_absolute(path + ".tmp", path) != OK or not table.error.is_empty():
			printerr("Failed group ", job.id, " ", table.error)
			quit(1)
			return
	print("PASS strength worker ", batch.jobs.size(), " groups")
	quit()
