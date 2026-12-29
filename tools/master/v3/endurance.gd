extends SceneTree
## Complete matches remain indivisible. Each comparison starts at identical
## positions and checks every common deck before writing the paired record.
const Lab := preload("res://tools/master/v3/compare.gd")
const Trace := preload("res://tools/master/v3/paired_trace.gd")
const Arena := Lab.Arena
var arena: Arena

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var out := FileAccess.open(args[1],FileAccess.WRITE)
	if job.candidate.has("policy"):
		var trial := Trace.TraceArena.new()
		trial.record = false
		trial.variants = {"candidate":job.candidate}
		arena = trial
	else:
		var baseline := Lab.Experiment.new()
		baseline.arms = {"candidate":job.candidate}
		arena = baseline
	arena.config.mode = job.mode
	arena.config.time_ms = int(job.ms)
	arena.config.timed = job.ms >= 0
	arena.config.clocks.hard = 600 if job.ms==1200 else int(job.ms)
	for i in range(job.begin,job.end):
		var row := play(job,i)
		if row.is_empty() or arena.error != "":
			printerr("ERROR: ",i,arena.error)
			quit(1)
			return
		out.store_line(JSON.stringify(row))
	out.close()
	print("PASS endurance")
	quit()

func play(job: Dictionary, i: int) -> Dictionary:
	var duel: bool = job.kind == "duel"
	var style: String = "default" if duel else Arena.STYLES[i%5]
	var plan := arena.deal(job.split,i,int(job.n),int(job.bb),"hard" if duel else job.pool,style)
	var row := {"stream":plan.stream,"kind":job.kind,"scores":{},"hands":{},"early":{},"us":{},"fallback":{}}
	var decks := {}
	for arm in (["candidate"] if duel else ["hard","candidate"]):
		var score := 0.0
		row.hands[arm] = []
		row.early[arm] = []
		row.us[arm] = []
		row.fallback[arm] = 0
		for rot in plan.seats:
			var result := arena.play(plan,arm,rot)
			if arena.error != "":
				return {}
			var count: int = result.hands.size()
			var end: Array = result.hands.back().end
			for h in count:
				var hand: Dictionary = result.hands[h]
				var key := str(rot)+"/"+str(h)
				if decks.get(key,hand.deal_hash) != hand.deal_hash:
					return {}
				decks[key] = hand.deal_hash
				for a in hand.actions:
					if a.actor == 0:
						row.us[arm].append(a.duration_us)
						row.fallback[arm] += int(a.diagnostics.fallback_strategy!="")
			row.hands[arm].append(count)
			row.early[arm].append(int(end[0]==0 and count<10))
			if job.mode=="reset":
				score += 100.0*(end[0]-plan.stack)/plan.bb
			else:
				if job.mode=="night" and count>10:
					return {}
				score += int(result.outcome=="win")
		row.scores[arm] = score / plan.seats
	return row
