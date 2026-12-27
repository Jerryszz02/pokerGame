extends SceneTree
## Read the pre-scored reference menu only after all decisions are made.
const Arena := preload("res://tools/master/v3/arena.gd")
const Bank := preload("res://tools/master/v3/bank.gd")
const Research := preload("res://scripts/ai/master_v3/research.gd")

class Experiment extends Arena:
	var arms := {}
	func request(id: String, sample: int, action: int) -> AiStrategy:
		if arms.has(id):
			if not Research.configure(arms[id]):
				error = "Missing or corrupt blueprint"
			return AiStrategy.candidate("m3","offline",Research,sample,action,
				int(arms[id].get("samples",37)),4,config.time_ms)
		return super.request(id,sample,action)

var arena := Experiment.new()

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var out := FileAccess.open(args[1],FileAccess.WRITE)
	arena.arms = job.arms
	var lines := PackedStringArray()
	var targets := PackedStringArray()
	if job.has("bank"):
		lines = FileAccess.get_file_as_string(job.bank).split("\n",false)
		targets = FileAccess.get_file_as_string(job.reference).split("\n",false)
	arena.config.reuse = true
	arena.config.table = job.get("table",false)
	arena.config.time_ms = int(job.get("ms",-1))
	arena.config.timed = arena.config.time_ms >= 0
	arena.config.clocks.hard = 600 if arena.config.time_ms == 1200 else arena.config.time_ms
	for i in range(job.begin,job.end):
		var row: Dictionary
		if not lines.is_empty():
			row = score(JSON.parse_string(lines[i]), targets[i])
		else:
			var n := int(job.get("n",4))
			var bb := int(job.get("bb",50))
			var style: String = job.get("style",Arena.STYLES[i%5])
			var pool: String = job.get("pool",Arena.POOL[i%3])
			row = arena.group(arena.deal(job.split,i,n,bb,pool,style),job.controls+job.arms.keys())
		if row.is_empty() or arena.error != "":
			printerr("ERROR: ",i," ",arena.error)
			quit(1)
			return
		out.store_line(JSON.stringify(row,"",true,true))
	out.close()
	print("PASS compare")
	quit()

func score(point: Dictionary, target: String) -> Dictionary:
	var g := Bank.restore(point)
	var picks := {}
	for id in arena.arms:
		var spec := arena.request(id,Arena.seed_for("search/"+point.tag),Arena.seed_for("choice/"+point.tag))
		var a := AiDecision.decide_offline(g,g.current_player_index,spec)
		if a.diagnostics.fallback_strategy != "" or a.diagnostics.stop_reason.begins_with("invalid"):
			return {}
		picks[id] = {"action_type":a.action_type,"amount":a.amount}
	var row: Dictionary = JSON.parse_string(target)
	if row.tag != point.tag:
		return {}
	for a in row.moves:
		a.amount = int(a.amount)
	for id in picks:
		var index: int = row.moves.find(picks[id])
		if index == -1:
			printerr("Unregistered size ",point.tag,picks[id])
			return {}
		row.actions[id] = index
		if Bank.expensive(g,picks[id]) and not point.high:
			row.new_risk.append(id)
	return row
