extends SceneTree
## Disclosed development cost pilot only. No formal match streams here.
const Arena := preload("res://tools/master/v5/arena.gd")
var arena := Arena.new()

func group(job: Dictionary, index: int) -> Dictionary:
	var n := int(job.n)
	var series := arena.deal(job.split,index,n,int(job.bb),job.pool,Arena.STYLES[index%5])
	var gains := {}
	var lengths := {}
	var eliminated := {}
	var first := []
	var times := {}
	var exceptions := {}
	for id in job.arms:
		arena.traces[id] = []
		arena.balances[id] = []
		arena.sources[id] = {}
		gains[id] = 0.0
		lengths[id] = []
		eliminated[id] = 0
		times[id] = 0
		for i in n:
			var start := Time.get_ticks_usec()
			var match_result := arena.play(series,id,i)
			times[id] += Time.get_ticks_usec()-start
			if match_result.is_empty() or not arena.error.is_empty():
				return {}
			var hands: Array = match_result.hands
			if hands.is_empty():
				return {}
			if first.size()==i:
				first.append(hands[0].deal_hash)
			if hands[0].deal_hash!=first[i]:
				return {}
			for hand in hands:
				for act in hand.actions:
					var d: Dictionary = act.diagnostics
					var actor: String = match_result.ids[act.actor]
					if d.stop_reason.begins_with("invalid"):
						arena.error = actor+" "+d.stop_reason
						return {}
					if d.fallback_strategy!="" or d.stop_reason.contains("time"):
						var key := "/".join([id,actor,d.stop_reason,d.fallback_strategy,act.get("fallback_reason","")])
						exceptions[key] = exceptions.get(key,0)+1
			var count := hands.size()
			var final: Array = hands.back().end
			lengths[id].append(count)
			eliminated[id] += int(final[0]==0)
			if job.mode=="night" and (count>10 or count<10 and final[0]>0 and final.max()<final.reduce(Arena.add)):
				return {}
			if job.mode=="free" and final[0]>0 and final[0]!=final.reduce(Arena.add):
				return {}
			if job.mode=="reset":
				gains[id] += (final[0]-hands[0].start[0])*100.0/(n*series.bb)
			else:
				gains[id] += (100.0/n)*float(match_result.outcome=="win")
	return {"stream":series.stream,"scores":gains,"lengths":lengths,"eliminated":eliminated,
			"exceptions":exceptions,"us":times,"first":first}

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not job.split.begins_with("dev-cost-") or not arena.setup(job):
		quit(1)
		return
	arena.config.mode = job.mode
	arena.config.reuse = false
	var out := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(int(job.begin),int(job.end)):
		var result := group(job,i)
		if result.is_empty():
			printerr("ERROR: incomplete development match ",i," ",arena.error)
			quit(1)
			return
		out.store_line(JSON.stringify(result,"",true,true))
	out.close()
	print("PASS cost pilot")
	quit()
