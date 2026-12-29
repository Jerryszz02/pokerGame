extends SceneTree
## Additional independent rotations at the original four-seat training depth.
const Trial := preload("res://tools/master/v4/evaluate.gd")
const Bank := Trial.Bank

func group(arena: Trial.Arena, job: Dictionary, i: int) -> Dictionary:
	var deal := arena.deal(job.split,i,4,50,job.lineup,Bank.Arena.STYLES[i%5])
	deal.pool = ["peer","c4_peer","r9"] if job.lineup=="controls" else ["peer","medium","master"]
	var scores := {}
	var trace := {}
	var decks := []
	var archive_sources := {}
	for id in ["hard","r9","full0","full1","full2"]:
		var chips := [0,0,0,0]
		trace[id] = []
		for rot in 4:
			var result := arena.play(deal,id,rot)
			if arena.error!="":
				return {}
			var h: Dictionary = result.hands[0]
			if decks.size()==rot:
				decks.append(h.deal_hash)
			elif decks[rot]!=h.deal_hash:
				return {}
			var acts := []
			for a in h.actions:
				var fallback: String = a.diagnostics.fallback_strategy
				if result.ids[a.actor]=="master" and fallback in ["master_prior","master_pool"]:
					# E3 explicitly labels a primary miss even after completing search.
					archive_sources[fallback] = int(archive_sources.get(fallback,0))+1
				elif fallback!="":
					printerr("ERROR: unexpected fallback ",result.ids[a.actor]," ",fallback)
					return {}
				acts.append([a.actor,a.action,a.amount,a.paid])
			trace[id].append(str([acts,h.end]).sha256_text())
			for seat in 4:
				chips[seat] += h.end[seat]-h.start[seat]
		if chips.reduce(Bank.Arena.add)!=0:
			return {}
		scores[id] = chips.map(func(x):return float(x)*100.0/80.0)
	return {"stream":deal.stream,"gains":scores,"trace":trace,"decks":decks,"archive_sources":archive_sources}

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var arena := Trial.Arena.new()
	if not arena.setup(job):
		quit(1)
		return
	arena.config.reuse = false
	arena.record = false
	var f := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(job.begin,job.end):
		var row := group(arena,job,i)
		if row.is_empty():
			printerr("ERROR: peer rotation ",i," ",arena.error)
			quit(1)
			return
		f.store_line(JSON.stringify(row,"",true,true))
	f.close()
	print("PASS trained peers")
	quit()
