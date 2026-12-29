extends SceneTree
## Replay the same second half after two distinct public histories. The
## position advances every hand. Stack resets isolate the effect of history.
const Trace := preload("res://tools/master/v3/paired_trace.gd")

class Table extends Trace.TraceArena:
	var history := {}

	func play_hand(game: PokerRound, job: Dictionary, ids: Array, rotation: int,
			_stats: Dictionary, hand: Dictionary, reference: RandomNumberGenerator) -> void:
		super.play_hand(game,job,ids,rotation,history,hand,reference)

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var arena := Table.new()
	arena.record = false
	arena.variants = job.arms
	arena.config.clocks.hard = -1
	arena.config.reuse = false
	var file := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(job.begin,job.end):
		var scores := {}
		var decks := {}
		for id in job.controls + job.arms.keys():
			scores[id] = []
			for change in [true,false]:
				var series := replay(arena,job,i,id,change,decks)
				if series.size()!=20 or arena.error!="":
					printerr("ERROR: incomplete style transition ",arena.error)
					quit(1)
					return
				scores[id].append(series)
		file.store_line(JSON.stringify({"index":i,"pool":job.pool,"before":job.before,
			"after":job.after,"scores":scores},"",true,true))
	file.close()
	print("PASS public style transitions")
	quit()

func replay(arena: Table, job: Dictionary, index: int, id: String,
		change: bool, decks: Dictionary) -> Array:
	var scores := []
	scores.resize(20)
	scores.fill(0.0)
	for rot in 4:
		arena.history = {}
		for h in 20:
			var deal := arena.deal(job.split+"-"+str(h),index,4,50,job.pool,job.after)
			# Force the same deal and per-seat random stream for either style.
			if change and h<10:
				deal.style = job.before
			var result := arena.play(deal,id,(h+rot)%4)
			if arena.error!="" or result.hands.size()!=1 or arena.history.is_empty():
				return []
			var hand: Dictionary = result.hands[0]
			if decks.get(h,hand.deal_hash)!=hand.deal_hash:
				return []
			decks[h] = hand.deal_hash
			for a in hand.actions:
				if a.diagnostics.fallback_strategy!="":
					arena.error = "Unexpected fallback"
					return []
			scores[h] += 100.0*(hand.end[0]-hand.start[0])/(4*deal.bb)
	return scores
