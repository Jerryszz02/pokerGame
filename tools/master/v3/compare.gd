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
	var row: Dictionary = JSON.parse_string(target)
	if row.tag != point.tag:
		return {}
	for move in row.moves:
		move.amount = int(move.amount)
	for id in arena.arms:
		var spec := arena.request(id,Arena.seed_for("search/"+point.tag),Arena.seed_for("choice/"+point.tag))
		var a := AiDecision.decide_offline(g,g.current_player_index,spec)
		if a.diagnostics.fallback_strategy != "" or a.diagnostics.stop_reason.begins_with("invalid"):
			return {}
		picks[id] = {"action_type":a.action_type,"amount":a.amount}
		if arena.arms[id].get("respond_from_table",false) and row.get("mixtures",{}).has("r2"):
			if not opening_mix(g,row,id,picks[id]):
				return {}
	for id in picks:
		var index: int = row.moves.find(picks[id])
		if index == -1:
			printerr("Unregistered size ",point.tag,picks[id])
			return {}
		row.actions[id] = index
		if Bank.expensive(g,picks[id]) and not point.high:
			row.new_risk.append(id)
	return row

## Integrate both independent choice draws on the four-seat opening subset.
## The base distribution and its first realized draw are locked in the bank.
func opening_mix(g: PokerRound, row: Dictionary, id: String, pick: Dictionary) -> bool:
	var spec: Dictionary = arena.arms[id]
	if g.stage!="preflop" or g.players.size()!=4 or spec.get("position",false):
		return false
	var base: Dictionary = row.moves[int(row.actions.r2)]
	if not spec.has("table"):
		row.mixtures[id] = row.mixtures.r2
		return pick == base
	var s := g.current_player_index
	var snap := AiTurnWorker.make_snapshot(g,s)
	var opts := Research.Blueprint.State.options(snap)
	var p := Research.library.responses(snap,s,opts)
	var mix := []
	for j in opts.actions.size():
		if p[j]>0:
			var ix: int = row.moves.find(opts.actions[j])
			if ix<0:
				return false
			mix.append([ix,p[j]])
	for item in row.mixtures.r2:
		mix.append([item[0],p[-1]*item[1]])
	row.mixtures[id] = mix
	var rng := RandomNumberGenerator.new()
	rng.seed = Arena.seed_for("choice/"+row.tag)
	rng.randf()
	var conditional := Research.library.distribution(snap,s,opts,base)
	return pick == opts.actions[Bank.Policy.choose(conditional,rng.randf())]
