extends SceneTree
const Trainer := preload("res://tools/master/v4/trainer.gd")
const Store := Trainer.Map.Storage
var trainer: Trainer
var stem: String
var seconds := 0.0
var committed := []
var last_good := ""

# macOS process user + system CPU, in hundredths. No network or wall-time
# surrogate. Query only between complete traversals in the offline worker.
func cpu() -> float:
	var output := []
	if OS.execute("/bin/ps",["-o","time=","-p",str(OS.get_process_id())],output)!=0:
		return -1
	var total := 0.0
	for field in str(output[0]).strip_edges().split(":"):
		total = total*60.0+field.to_float()
	return total

func resume() -> bool:
	var exists := false
	for file in [stem+".save",stem+".previous"]:
		if not FileAccess.file_exists(file):
			continue
		exists = true
		var record := Store.read(file,"checkpoint","m4-resume")
		if not record.has("data"):
			continue
		if not trainer.restore(record.data.state):
			return false
		last_good = file
		seconds = record.data.cpu
		committed = record.data.committed
		return true
	return not exists

func save() -> bool:
	var pending := stem+".pending"
	var path := stem+".save"
	var data := {"state":trainer.snapshot(),"cpu":seconds,"committed":committed}
	if Store.write(pending,"checkpoint","m4-resume",data)!=OK:
		return false
	var verified := Store.read(pending,"checkpoint","m4-resume")
	if not verified.has("data") or verified.data!=data:
		return false
	if last_good==path and DirAccess.rename_absolute(path,stem+".previous")!=OK:
		return false
	last_good = path
	return DirAccess.rename_absolute(pending,path)==OK

func publish(level: int) -> bool:
	var file := stem+"-"+str(level)+".bin"
	var data := trainer.average()
	if Store.write(file,"checkpoint","m4-average",data)!=OK:
		return false
	var library := Trainer.Map.new()
	if not library.load_table(file,trainer.shard):
		return false
	var street := {}
	for key in library.rows:
		var stage: String = key.split("|")[2]
		if not street.has(stage):
			street[stage] = {"rows":0,"ess":0.0}
		street[stage].rows += 1
		street[stage].ess += library.rows[key][1]
	committed.append({"level":level,"iterations":trainer.iterations,"terminals":trainer.terminals,
		"cpu":seconds,"rows":data.rows.size(),"peak_cf":trainer.peak_cf,"peak_mass":trainer.peak_mass,
		"peak_correction":trainer.peak_correction,"teacher_keys":trainer.teachers.size(),
		"street":street,"sha":FileAccess.get_sha256(file)})
	print("level ",level," traversals ",trainer.iterations," CPU ",seconds)
	return true

func run(job: Dictionary) -> bool:
	stem = job.stem
	var cfg: Dictionary = job.config
	for k in ["n","bb","seed","version"]:
		cfg[k] = int(cfg[k])
	trainer = Trainer.new(cfg)
	if job.has("prior") == str(cfg.parent).is_empty():
		return false
	if job.has("prior"):
		trainer.snapshot_prior = Trainer.Map.new()
		if FileAccess.get_sha256(job.prior)!=cfg.parent or not trainer.snapshot_prior.load_table(job.prior,trainer.shard):
			return false
	if not resume():
		return false
	for item in committed:
		if FileAccess.get_sha256(stem+"-"+str(item.level)+".bin")!=item.sha:
			return false
	for level in job.levels:
		if committed.size()>0 and committed.back().level>=level:
			continue
		var fixed := job.has("steps")
		var target := float(job.get("unit",0.0))*int(level)
		var count := int(job.get("steps",0))*int(level)
		var begin := cpu()
		var start := Time.get_ticks_msec()
		if begin<0:
			return false
		var poll := start
		while (trainer.iterations<count if fixed else seconds<target):
			if not trainer.step():
				return false
			var now := Time.get_ticks_msec()
			if (not fixed and now>=poll) or now-start>=180000:
				var used := cpu()
				if used<begin:
					return false
				seconds += used-begin
				begin = used
				poll = now+clampi(int((target-seconds)*500),20,2000)
			if now-start>=180000:
				if not save():
					return false
				begin = cpu()
				start = Time.get_ticks_msec()
				if begin<0:
					return false
		if fixed:
			var stop := cpu()
			if stop<begin:
				return false
			seconds += stop-begin
		if not publish(int(level)) or not save():
			return false
	var out := FileAccess.open(stem+".json",FileAccess.WRITE)
	out.store_string(JSON.stringify(committed,"",true,true))
	out.close()
	return true

func _initialize() -> void:
	var job: Dictionary = JSON.parse_string(OS.get_cmdline_user_args()[0])
	if not run(job):
		printerr("ERROR: training failed ",stem," step ",trainer.iterations)
		quit(1)
		return
	print("PASS train")
	quit()
