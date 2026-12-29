extends "res://tests/strength/table.gd"
## Development only. No challenge stream, scripts or held-out policies.
const M2 := preload("res://scripts/ai/master_v2/strategy.gd")
const C4 := preload("res://scripts/ai/hard/strategy.gd")
const B3 := preload("res://scripts/ai/medium/strategy.gd")
const STYLES := ["Rock", "Balanced", "CallingStation", "LooseAggressive", "TightAggressive"]
const POOL := ["legacy_medium", "legacy_hard", "medium"]
var clock := -1

func _init() -> void:
	policies = {"hard": C4, "master_v2": M2, "medium": B3}
	config = {"mode":"reset", "table":false, "hero_style":"default", "counts":true,
		"timed":false, "time_ms":-1, "samples":32, "depth":4, "clocks":{"hard":600},"versions":{"hard":"c4","master_v2":"m2","medium":"b3"},
		"budgets":{"medium":[200,1], "hard":[32,4], "master_v2":[13,4]}}

static func seed_for(tag: String) -> int:
	return ("M3/dev/" + tag).sha256_text().left(15).hex_to_int()

func deal(split: String, index: int, n: int, bb: int, pool: String, style: String) -> Dictionary:
	var tag := "%s/%d/%d/%s/%s/%d" % [split,n,bb,pool,style,index]
	return {"stream":tag, "deal":str(seed_for("deal/" + tag)), "seats":n, "stack":20*bb,
		"sb":10, "bb":20, "pool":[pool], "style":style, "focal_style":style if config.table else "default",
		"style_seed":str(seed_for("style/" + tag))}

func group(job: Dictionary, ids: Array) -> Dictionary:
	var scores := {}
	var times := {}
	var fallbacks := {}
	var deals := []
	for id in ids:
		var gain := 0.0
		times[id] = []
		fallbacks[id] = 0
		for rot in job.seats:
			var result := play(job, id, rot)
			if error != "":
				return {}
			var h: Dictionary = result.hands[0]
			if deals.size() == rot:
				deals.append(h.deal_hash)
			elif deals[rot] != h.deal_hash:
				error = "deal mismatch"
				return {}
			for a in h.actions:
				if result.ids[a.actor] == id:
					times[id].append(a.duration_us)
					fallbacks[id] += int(a.diagnostics.fallback_strategy != "")
			gain += (h.end[0] - h.start[0]) * ( -1 if config.table else 1)
		scores[id] = gain * 100.0 / (job.bb * job.seats)
	return {"scores":scores, "us":times, "fallback":fallbacks, "stream":job.stream}
