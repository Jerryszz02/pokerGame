extends SceneTree
const Experiment := preload("res://scripts/ai/master_v3/development.gd")
## Development only. Record public decisions after the hand, never the game,
## seat cards or a tag in the candidate's inputs.
const Base := preload("res://tools/master/v3/arena.gd")
const Archive := preload("res://scripts/ai/master/strategy.gd")
const Research := preload("res://scripts/ai/master_v3/research.gd")

class TraceArena extends Base:
	var variants := {}
	var lines := {}
	var record := true
	var retained := preload("res://scripts/ai/master_v3/retained.gd")
	var snapshot := ""

	func request(id: String, sample: int, action: int) -> AiStrategy:
		if id == "master":
			return AiStrategy.candidate(id,"e3",Archive,sample,action,27,4,config.time_ms)
		if id in ["path","external"]:
			if snapshot.is_empty() or not Research.configure({"table":snapshot,"search":false}):
				error = "Missing development snapshot"
			return AiStrategy.candidate(id,"m3-training",Research,sample,action,37,4,config.time_ms)
		if id == "c4_peer":
			return super.request("hard",sample,action)
		if id == "r2":
			return AiStrategy.candidate(id,"m3-r2",retained,sample,action,73,4,config.time_ms)
		if variants.has(id):
			var experiment: Dictionary = variants[id]
			var policy: GDScript = Experiment if experiment.policy == "development" else load("res://scripts/ai/master_v3/" + experiment.policy + ".gd")
			if policy == Experiment:
				policy.configure(experiment.get("options",{}))
			return AiStrategy.candidate(id,experiment.policy,policy,sample,action,
				int(experiment.get("samples",73)),4,config.time_ms)
		return super.request(id,sample,action)

	func play(job: Dictionary, hero: String, rotation: int) -> Dictionary:
		var result := super.play(job,hero,rotation)
		if error != "" or not record:
			return result
		if not lines.has(hero):
			lines[hero] = []
		var h: Dictionary = result.hands[0]
		var trace := []
		for a in h.actions:
			trace.append([a.actor, a.street, a.action, a.paid, a.to_call_before,
				a.pot_before, a.stack_before, a.active_count, a.increased_current_bet])
		var sign := -1 if config.table else 1
		lines[hero].append([sign*(h.end[0]-h.start[0]),trace])
		return result

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var arena := TraceArena.new()
	arena.config.table = job.get("table",false)
	arena.config.reuse = true
	arena.config.time_ms = int(job.get("ms",-1))
	arena.config.timed = arena.config.time_ms >= 0
	arena.config.clocks.hard = 600 if arena.config.time_ms == 1200 else arena.config.time_ms
	arena.variants = job.get("arms",{})
	arena.record = job.get("trace",true)
	var file := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(job.begin,job.end):
		var n := int(job.get("n",4))
		var bb := int(job.get("bb",50))
		var pool: String = job.get("pool",Base.POOL[i%3])
		var style: String = job.get("style",Base.STYLES[i%5])
		if pool in ["path","external"]:
			if n!=4 or bb!=50 or job.get("snapshots",[]).size()!=3:
				quit(1)
				return
			arena.snapshot = job.snapshots[i%3]
		var deal := arena.deal(job.split,i,n,bb,pool,style)
		arena.lines = {}
		var row := arena.group(deal,job.controls + arena.variants.keys())
		if row.is_empty() or arena.error != "":
			printerr("ERROR: ",i,arena.error)
			quit(1)
			return
		if arena.record:
			row.trace = arena.lines
		row.table = arena.config.table
		file.store_line(JSON.stringify(row,"",true,true))
	file.close()
	print("PASS paired trace")
	quit()
