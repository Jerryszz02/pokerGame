extends RefCounted
const Bank := preload("res://tools/master/v3/bank.gd")
const R9 := preload("res://scripts/ai/master_v3/pinned.gd")
const Map := preload("res://scripts/ai/master_v4/blueprint.gd")
const U := preload("res://tools/master/v4/update.gd")

var config: Dictionary
var rng := RandomNumberGenerator.new()
var entries := {}
var teachers := {}
var suggestions := {}
var pending := []
var iterations := 0
var terminals := 0
var hero := 0
var peak_cf := 0.0
var peak_mass := 0.0
var peak_correction := 0.0
var snapshot_prior: Map
var shard: String
var failed := false

func _init(settings: Dictionary) -> void:
	config = settings.duplicate(true)
	shard = "%dp-%dbb" % [config.n,config.bb]
	rng.seed = Bank.Arena.seed_for("m4/traverse/"+str(config.seed))

func initial(g: PokerRound, opts: Dictionary, names: Array) -> Array:
	if snapshot_prior!=null:
		return U.proposal(snapshot_prior.distribution(g,opts,true).p,0.05)
	var p := Map.prior(g,opts)
	if config.guide:
		# The frozen agent supplies a starting distribution only. Its draws
		# are independent of subsequent MCCFR samples and terminal returns.
		var key: String = names[1]
		if not teachers.has(key) and not suggestions.has(key):
			var tag := "m4/guide/%d/%s" % [config.seed,key]
			var request := AiStrategy.candidate("r9","m3-mixed",R9,Bank.Arena.seed_for(tag+"/world"),
				Bank.Arena.seed_for(tag+"/choice"),73,4)
			var pick := AiDecision.decide_offline(g,g.current_player_index,request)
			if pick.is_empty() or not pick.diagnostics.fallback_strategy.is_empty():
				failed = true
				return []
			suggestions[key] = Map.nearest(opts,pick)
			if suggestions[key]<0:
				failed = true
				return []
		# A new hint is invisible to every seat and sibling branch of
		# this traversal. Only previously frozen hints can be read.
		if not teachers.has(key):
			return U.proposal(p,0.05)
		var index: int = teachers[key]
		if index<0:
			failed = true
			return []
		for i in p.size():
			p[i] = lerpf(p[i],float(i==index),0.7)
	return U.proposal(p,0.05)

func branch(g: PokerRound, a: Dictionary, own: float, other: float, q: float, posterior: float) -> float:
	var child := Map.ActionTree.child(g,a)
	if child==null:
		failed = true
		return NAN
	return walk(child,own,other,q,posterior)

func walk(g: PokerRound, own: float, other: float, q: float, posterior: float) -> float:
	if g.stage==TableState.STAGE_HAND_OVER:
		terminals += 1
		var chips := 0
		for player in g.players:
			chips += player.stack
		if chips!=config.n*config.bb*g.big_blind:
			failed = true
		return float(g.players[hero].stack)/g.big_blind-config.bb
	var s := g.current_player_index
	var view := AiTurnWorker.make_snapshot(g,s)
	var opts := Map.options(view)
	var names := Map.keys(view,opts)
	var row: Dictionary = entries.get(names[0],{})
	var p: Array
	if row.is_empty():
		p = initial(view,opts,names)
	elif row.regret.max()<=0.0:
		p = U.proposal(Map.prior(view,opts),0.05)
	else:
		p = U.matching(row.regret,[])
	if failed or p.is_empty() or p.size()!=opts.actions.size():
		failed = true
		return NAN
	var values := []
	if s==hero and config.external:
		for i in p.size():
			values.append(branch(g,opts.actions[i],own*p[i],other,q,posterior))
	else:
		var standard := U.proposal(p,0.30 if s==hero else 0.12)
		var proposal := standard if s==hero else U.mixture(standard,posterior)
		var k := U.Policy.choose(proposal,rng.randf())
		var next := posterior if s==hero else U.posterior_after(posterior,standard[k],proposal[k])
		var child := branch(g,opts.actions[k],own*p[k] if s==hero else own,
			other if s==hero else other*p[k],q*proposal[k],next)
		# The hero's guaranteed fold value is fixed before the draw.
		var baseline := []
		baseline.resize(p.size())
		baseline.fill(float(g.players[hero].stack)/g.big_blind-config.bb)
		values = U.corrected(baseline,k,child,proposal[k])
		peak_correction = maxf(peak_correction,other/(q*proposal[k]))
	if s!=hero:
		return U.expected(p,values)
	# The sampled private deal, button and remaining deck follow the exact
	# chance law. Their equal factors in numerator and denominator cancel.
	var delta := U.increment(p,values,own,other,q)
	pending.append([names,delta])
	return delta.ev

func step() -> bool:
	hero = iterations%int(config.n)
	var tag := "m4/self/%d/%d" % [config.seed,iterations]
	var v := walk(Bank.start(config.n,config.bb,tag),1.0,1.0,1.0,0.5 if config.get("balanced",false) else 1.0)
	if failed or not is_finite(v):
		return false
	for item in pending:
		var names: Array = item[0]
		var d: Dictionary = item[1]
		if not entries.has(names[0]):
			var row := U.empty(d.regret.size())
			row.coarse = names[1]
			entries[names[0]] = row
		U.add(entries[names[0]],d)
		peak_cf = maxf(peak_cf,d.cf)
		peak_mass = maxf(peak_mass,d.mass)
	pending.clear()
	teachers.merge(suggestions)
	suggestions.clear()
	iterations += 1
	return true

func average() -> Dictionary:
	var coarse := {}
	var rows := {}
	for key in entries:
		var row: Dictionary = entries[key]
		if row.mass<=0:
			continue
		if not coarse.has(row.coarse):
			coarse[row.coarse] = U.empty(row.sum.size())
		var group: Dictionary = coarse[row.coarse]
		for j in row.sum.size():
			group.sum[j] += row.sum[j]
		group.mass += row.mass
		group.square += row.square
		if row.visits>=2:
			rows[key] = [U.Policy.normalize(row.sum.duplicate()),row.mass*row.mass/row.square]
	for key in coarse:
		var group: Dictionary = coarse[key]
		rows[key] = [U.Policy.normalize(group.sum),group.mass*group.mass/group.square]
	return {"format":Map.FORMAT,"menu":Map.MENU,"shard":shard,"version":config.version,
		"rows":rows,"iterations":iterations,"lineage":config}

func snapshot() -> Dictionary:
	return {"config":config,"iterations":iterations,"terminals":terminals,"rng":rng.state,
		"entries":entries,"teachers":teachers,"peak_cf":peak_cf,"peak_mass":peak_mass,
		"peak_correction":peak_correction,"menu":Map.MENU,"format":Map.FORMAT,
		"baseline":"fold","target":"self","opponents":[]}

func restore(state: Dictionary) -> bool:
	if state.get("config")!=config or state.get("format")!=Map.FORMAT or state.get("menu")!=Map.MENU:
		return false
	iterations = state.iterations
	terminals = state.terminals
	rng.state = state.rng
	entries = state.entries
	teachers = state.teachers
	peak_cf = state.peak_cf
	peak_mass = state.peak_mass
	peak_correction = state.peak_correction
	return true
