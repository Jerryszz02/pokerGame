extends "res://tools/master/v3/arena.gd"
const Adversary := preload("res://tools/master/v5/adversary.gd")
const M5 := preload("res://scripts/ai/master_v5/strategy.gd")
const R9 := preload("res://scripts/ai/master_v3/pinned.gd")
const E3 := preload("res://scripts/ai/master/strategy.gd")
var books := {}
var variants := {}
var arms := []
var cap := 8
var m4
var empty
var traces := {}
var balances := {}
var sources := {}

func setup(job: Dictionary) -> bool:
	if job.has("adversary"):
		var spec: Dictionary = job.adversary
		if FileAccess.get_sha256(spec.file)!=spec.sha:
			return false
		var f := FileAccess.open(spec.file,FileAccess.READ)
		Adversary.rows = f.get_var(false)
		Adversary.learning = false
	config.table = job.get("table",false)
	config.time_ms = int(job.get("ms",-1))
	config.timed = config.time_ms>=0
	config.reuse = not config.timed
	config.clocks.hard = 600 if config.time_ms==1200 else config.time_ms
	variants = job.get("variants",{})
	arms = job.get("arms",[])
	cap = int(job.get("cap",8))
	if "m4" in arms:
		m4 = load("res://scripts/ai/master_v4/strategy.gd")
		if not m4:
			return false
		empty = m4.Map.new()
	for id in job.get("books",{}):
		var spec: Dictionary = job.books[id]
		var book := M5.Book.new()
		if not book.install(spec.folder,spec.sha):
			error = book.error
			return false
		books[id] = book
	return true

func request(id: String, sample: int, action: int) -> AiStrategy:
	if id=="challenger":
		return AiStrategy.candidate(id,"fixed",Adversary,sample,action,1,1,config.time_ms)
	if variants.has(id):
		var arm: Dictionary = variants[id]
		if not M5.configure(arm.mode,books.get(arm.get("book","")),books.get(arm.get("other","")),cap):
			error = M5.error
		return AiStrategy.candidate("m5","m5.1",M5,sample,action,maxi(991,2*cap+1),4,config.time_ms)
	if id=="r9":
		return AiStrategy.candidate(id,"m3-mixed",R9,sample,action,73,4,config.time_ms)
	if id=="master":
		return AiStrategy.candidate(id,"e3",E3,sample,action,27,4,config.time_ms)
	if id=="m4":
		m4.install(empty,false,false,true)
		return AiStrategy.candidate(id,"dev",m4,sample,action,73,4,config.time_ms)
	return super.request(id,sample,action)

func choose(g: PokerRound, id: String, tag: String) -> Dictionary:
	var req := request(id,seed_for("search/"+tag),seed_for("choice/"+tag))
	var start := Time.get_ticks_usec()
	var a := AiDecision.decide_offline(g,g.current_player_index,req)
	var elapsed := Time.get_ticks_usec()-start
	if a.is_empty() or not error.is_empty() or a.diagnostics.stop_reason.begins_with("invalid") or (
			variants.has(id) and M5.error!="") or a.decision_label=="master unavailable":
		error = "invalid decision "+id+" "+error+" "+M5.error
		return {}
	a.us = elapsed
	return a

func play(job: Dictionary, hero: String, rotation: int) -> Dictionary:
	var result := super.play(job,hero,rotation)
	if error!="" or M5.error!="":
		error += M5.error
		return {}
	var hand: Dictionary = result.hands[0]
	var delta := []
	for i in job.seats:
		delta.append(hand.end[i]-hand.start[i])
	if delta.reduce(add)!=0:
		error = "accounting"
		return {}
	var actions := []
	for e in hand.actions:
		actions.append([e.actor,e.street,e.action,e.paid,e.to_call_before,e.pot_before,e.stack_before])
		if result.ids[e.actor]==hero:
			var key: String = e.street+"/"+str(e.get("source","control"))+"/"+str(int(e.get("worlds",0))>0)
			sources[hero][key] = sources[hero].get(key,0)+1
	traces[hero].append([hand.deal_hash,actions])
	balances[hero].append(delta)
	return result

func rotation_group(job: Dictionary, index: int) -> Dictionary:
	var n := int(job.n)
	var style: String = job.get("style",STYLES[index%5])
	var hand := deal("m5-dev-"+job.split,index,n,int(job.bb),job.pool,style)
	hand.pool = job.get("lineup",[job.pool])
	traces = {}
	balances = {}
	sources = {}
	for id in arms:
		traces[id] = []
		balances[id] = []
		sources[id] = {}
	var row := group(hand,arms)
	if error!="" or row.is_empty():
		return {}
	row.chips = balances
	row.sources = sources
	row.table = config.table
	row.trace = traces
	return row
