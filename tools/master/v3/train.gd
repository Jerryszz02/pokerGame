extends SceneTree
const Trainer := preload("res://tools/master/v3/trainer.gd")
const Table := Trainer.Blueprint.Table

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var trainer := Trainer.new(job.seed,job.external,job.toy,job.get("centered",false))
	var elapsed := 0
	var stem: String = job.stem
	var data := Table.read(stem+".save","checkpoint","train").get("data",{}) as Dictionary
	if not data.is_empty():
		if not trainer.restore(data.state):
			quit(1)
			return
		elapsed = data.us
	var log_file := FileAccess.open(args[1],FileAccess.WRITE)
	var levels: Array = job.get("levels",[1,4,16])
	for level in levels:
		var target := int(job.unit_us)*int(level)
		var path := stem+"-"+str(int(level))
		if FileAccess.file_exists(path+".json") and elapsed >= target:
			log_file.store_line(FileAccess.get_file_as_string(path+".json"))
			continue
		var last := elapsed
		while (trainer.iterations < 512 if target == 0 else elapsed < target):
			var start := Time.get_ticks_usec()
			if not trainer.step():
				quit(1)
				return
			elapsed += Time.get_ticks_usec()-start
			if elapsed-last > 15000000:
				if not save(trainer,elapsed,stem):
					quit(1)
					return
				last = elapsed
		var row := {"iterations":trainer.iterations,"terminals":trainer.terminals,"us":elapsed,
			"peak":trainer.peak,"seed":job.seed,"external":job.external,"level":level,
			"peak_cf":trainer.peak_cf,"peak_mass":trainer.peak_mass,"centered":trainer.centered}
		if job.toy:
			row.gap = trainer.gap()
		else:
			var rows := trainer.export_rows()
			row.rows = rows.size()
			if Table.write(path+".bin",Trainer.Blueprint.FORMAT,"4p-50bb",rows) != OK:
				quit(1)
				return
			if not Trainer.Blueprint.new().load_table(path+".bin"):
				quit(1)
				return
			row.sha256 = FileAccess.get_sha256(path+".bin")
		var text := JSON.stringify(row,"",true,true)
		log_file.store_line(text)
		var record := FileAccess.open(path+".json",FileAccess.WRITE)
		record.store_string(text)
		record.close()
		if not save(trainer,elapsed,stem):
			quit(1)
			return
	log_file.close()
	print("PASS training")
	quit()

func save(trainer: Trainer, elapsed: int, stem: String) -> bool:
	return Table.write(stem+".save","checkpoint","train",{"state":trainer.snapshot(),"us":elapsed}) == OK
