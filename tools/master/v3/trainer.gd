extends RefCounted
## Same reach estimator for sampled paths, traverser expansion and Kuhn.
## The regret table stays fixed until a whole traversal has returned.
const Blueprint := preload("res://scripts/ai/master_v3/blueprint.gd")
const Bank := preload("res://tools/master/v3/bank.gd")
const Kuhn := preload("res://tests/solver/kuhn.gd")
const Solver := preload("res://scripts/ai/solver/cfr.gd")
var sampling := RandomNumberGenerator.new()
var tree := Kuhn.tree()
var exact := Solver.new(tree,"cfr")
var entries := {}
var updates := []
var iterations := 0
var terminals := 0
var peak := 0.0
var expand: bool
var toy: bool
var initial: int
var hero: int
var failed := false
var centered := false
var peak_cf := 0.0
var peak_mass := 0.0

func _init(seed_: int, external: bool, small: bool, use_baseline := false) -> void:
	initial = seed_
	sampling.seed = seed_ ^ 0x4213672
	expand = external
	toy = small
	centered = use_baseline

func step() -> bool:
	hero = iterations % (2 if toy else 4)
	var tag := "train/%d/%d" % [initial,iterations]
	if toy:
		walk(tree.children[Bank.Arena.seed_for(tag)%6],1.0,1.0,1.0)
	else:
		walk(Bank.start(4,50,tag),1.0,1.0,1.0)
	if failed:
		return false
	for u in updates:
		var row: Dictionary = entries[u.key]
		for j in u.slots.size():
			var slot: int = u.slots[j]
			row.regret[slot] += u.cf * (u.values[j]-u.ev)
			row.sum[slot] += u.mass * u.p[j]
		row.square += u.mass*u.mass
		row.mass += u.mass
		peak_mass = maxf(peak_mass,u.mass)
		peak_cf = maxf(peak_cf,u.cf)
		peak = maxf(peak,maxf(u.mass,u.cf))
	updates.clear()
	iterations += 1
	return true

func branch(node, i: int, opts: Dictionary, own: float, others: float, q: float) -> float:
	if toy:
		return walk(node.children[i],own,others,q)
	var child := Blueprint.State.ActionTree.child(node,opts.actions[i])
	if child == null:
		failed = true
		return 0.0
	return walk(child,own,others,q)

func walk(node, own: float, others: float, q: float) -> float:
	if toy and node.has("value"):
		terminals += 1
		return node.value * (1 if hero == 0 else -1)
	if not toy and node.stage == "hand_over":
		terminals += 1
		var balance := 0
		for player in node.players:
			balance += player.stack - 1000
		if balance != 0:
			failed = true
		return float(node.players[hero].stack-1000)/20
	var s: int = node.seat if toy else node.current_player_index
	var opts := {"slots":[0,1]} if toy else Blueprint.State.options(node)
	var names: Array = [node.key] if toy else Blueprint.keys(node,s,opts)
	var key: String = names[0]
	if not entries.has(key):
		entries[key] = {"regret":Blueprint.Table.zeros(),"sum":Blueprint.Table.zeros(),
			"mass":0.0,"square":0.0,"keys":names}
	var row: Dictionary = entries[key]
	var p := []
	for slot in opts.slots:
		p.append(maxf(0.0,row.regret[slot]))
	if centered and not toy and p.max()<=0.0:
		# Start unvisited public buckets at a card-dependent prior. Regret
		# matching takes over as soon as any legal action has positive regret.
		var prior := Blueprint.Policy.prior(node,s)
		for j in p.size():
			p[j] = prior[opts.slots[j]]
	Blueprint.Policy.normalize(p)
	var values := []
	values.resize(p.size())
	values.fill(0.0)
	var ev := 0.0
	if s == hero and expand:
		for j in p.size():
			values[j] = branch(node,j,opts,own*p[j],others,q)
			ev += p[j]*values[j]
	else:
		# Rotate the tilted block across updating seats. Opponents otherwise
		# follow the current policy in the centered experiment.
		var tilt := iterations%4==3
		if centered:
			tilt = (iterations / (2 if toy else 4))%4==3
		var proposal := []
		for j in p.size():
			var extra := 1.0/p.size()
			if not toy and tilt:
				extra = 0.45*extra + (0.35 if opts.slots[j]==1 else 0.0) + (0.20 if j==p.size()-1 else 0.0)
			var rate := 0.40 if tilt else 0.18
			if centered and s!=hero:
				rate = 0.12 if tilt else 0.0
			proposal.append(lerpf(p[j],extra,rate))
		var k := Blueprint.Policy.choose(proposal,sampling.randf())
		var child := branch(node,k,opts,own*p[k] if s==hero else own,
			others if s==hero else others*p[k],q*proposal[k])
		if centered:
			# Fold payoff is known before the sampled action. Its residual on
			# a fold is zero. E[b + I(j=k)*(v-b)/q(k)] = v for each action.
			var baseline := 0.0 if toy else float(node.players[hero].stack-1000)/20.0
			values.fill(baseline)
			values[k] += (child-baseline)/proposal[k]
			ev = baseline + p[k]*(values[k]-baseline)
		else:
			values[k] = child/proposal[k]
			ev = p[k]*values[k]
		if s==hero:
			peak_cf = maxf(peak_cf,others/q/proposal[k])
		peak = maxf(peak,others/q/proposal[k])
	if s == hero:
		updates.append({"key":key,"slots":opts.slots,"values":values,"p":p,"ev":ev,
			"cf":others/q,"mass":own/q})
	return ev

func gap() -> float:
	var p := exact.policy()
	for key in entries:
		p[key] = Blueprint.Policy.normalize(entries[key].sum.slice(0,2))
	return exact.gap(p)/2.0

func export_rows() -> Dictionary:
	var groups := {}
	for row in entries.values():
		if row.mass <= 0:
			continue
		for key in row.keys:
			if not groups.has(key):
				groups[key] = {"p":Blueprint.Table.zeros(),"mass":0.0,"square":0.0}
			var group: Dictionary = groups[key]
			group.mass += row.mass
			group.square += row.square
			for j in 7:
				group.p[j] += row.sum[j]
	var result := {}
	for key in groups:
		var group: Dictionary = groups[key]
		var ess: float = group.mass * group.mass / group.square
		if ess >= 2:
			result[key] = {"p":Blueprint.Policy.normalize(group.p),"ess":ess}
	return result

func snapshot() -> Dictionary:
	return {"rng":sampling.state,"entries":entries,"iterations":iterations,"terminals":terminals,
		"peak":peak,"expand":expand,"toy":toy,"initial":initial,"centered":centered,
		"peak_cf":peak_cf,"peak_mass":peak_mass}

func restore(data: Dictionary) -> bool:
	if data.get("expand") != expand or data.get("toy") != toy or data.get("initial") != initial or data.get("centered",false)!=centered:
		return false
	sampling.state = data.rng
	iterations = data.iterations
	entries = data.entries
	terminals = data.terminals
	peak = data.peak
	peak_cf = data.get("peak_cf",0.0)
	peak_mass = data.get("peak_mass",0.0)
	return true
