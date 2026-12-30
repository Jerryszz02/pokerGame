extends SceneTree
## Exact counterfactual and average-policy integrals over two small games.
const Kuhn := preload("res://tests/solver/kuhn.gd")
const Exact := preload("res://scripts/ai/solver/cfr.gd")
const L := preload("res://tools/master/v5/ledger.gd")
const P := L.P
const Sampler := preload("res://tools/master/v5/sampler.gd")
var rng := RandomNumberGenerator.new()
var hero := 0
var profile := {}
var totals := {}
var max_error := 0.0
var samples := 0
var mode := ""
var frozen := {}
var reference := {}
var report := {}

func node(i: int, key: String, kids: Array) -> Dictionary:
	return {"key":key,"seat":i,"actions":range(kids.size()),"children":kids}

func public_game() -> Dictionary:
	var tree := {"weights":[],"children":[]}
	for a in 3:
		for b in 3:
			if b == a:
				continue
			for board in 3:
				# One independently drawn public rank, pair beats high.
				var win := 1 if board == a or (board != b and a > b) else -1
				var x := str(a)+"/"+str(board)
				var y := str(b)+"/"+str(board)
				var r := node(0,x+"br",[{"value":-2},{"value":3*win}])
				var bet := node(1,y+"b",[{"value":1},{"value":2*win},r])
				var cr := node(1,y+"cbr",[{"value":2},{"value":3*win}])
				var cb := node(0,x+"cb",[{"value":-1},{"value":2*win},cr])
				var check := node(1,y+"c",[{"value":win},cb])
				tree.children.append(node(0,x,[check,bet]))
				tree.weights.append(1)
	return tree

func record_delta(key: String, p, u, mass: Array, probability: float) -> void:
	var d := L.delta(p,u,mass)
	for i in d.size():
		d[i] *= probability
	L.add_root(totals,key,d)

# Independent full traversal, no proposal probabilities or sampled updates.
func full(t: Dictionary, chance: float, own: float, other: float) -> float:
	if t.has("value"):
		return t.value*(1 if hero == 0 else -1)
	var vals := []
	var p = profile[t.key]
	var v := 0.0
	for i in p.size():
		vals.append(full(t.children[i],chance,own*p[i] if t.seat == hero else own,
			other if t.seat == hero else other*p[i]))
		v += vals[i]*p[i]
	if t.seat == hero:
		var d := PackedFloat64Array([1.0,chance*other,chance*own])
		for x in vals:
			d.append(chance*other*(x-v))
		for x in p:
			d.append(chance*own*x)
		for x in vals:
			d.append(chance*other*x)
		L.add_root(reference,t.key,d)
	return v

# Integrate each random branch explicitly. Marginalize the latent route at
# every prefix, including when several routes prescribe the same action.
func integrate(t: Dictionary, chance: float, route: Array, own: float, other: float, q: float) -> float:
	if t.has("value"):
		return t.value*(1 if hero == 0 else -1)
	var p = profile[t.key]
	var proposal := P.explore(p)
	var reach: float = route[0]+route[1]+route[2]
	var u := []
	var ev := 0.0
	var norm := 0.0
	for i in p.size():
		var branch := route.duplicate()
		var f := 1.0
		if t.seat != hero or mode == "path":
			for j in 3:
				var target: int = -1 if j == 0 or t.seat == hero else (0 if j == 1 else p.size()-1)
				branch[j] *= Sampler.component(proposal[i],target,i)
			f = (branch[0]+branch[1]+branch[2])/reach
			norm += f
		var value := integrate(t.children[i],chance,branch,own*p[i] if t.seat == hero else own,
			other if t.seat == hero else other*p[i],q*f)
		# Account for both the probability of sampling and inverse weighting.
		u.append(f*(value/f))
		ev += p[i]*u[i]
	if t.seat != hero or mode == "path":
		max_error = maxf(max_error,absf(norm-1))
	if t.seat == hero:
		record_delta(t.key,p,u,L.weights(chance*q/reach,own,other,q),reach)
	return ev

func exhaustive(tree: Dictionary) -> void:
	var count: int = tree.children.size()
	profile = Exact.new(tree,"cfr").policy()
	for k in profile:
		if profile[k].size() == 3:
			profile[k] = [0.0,0.25,0.75]
		elif k.hash()%3 == 0:
			profile[k] = [1.0,0.0]
		else:
			profile[k] = [0.3,0.7]
	for seat in 2:
		hero = seat
		reference = {}
		for child in tree.children:
			full(child,1.0/count,1,1)
		for design in ["natural","stratified","gap","overlap","path"]:
			mode = design
			totals = {}
			for i in count:
				var s := 2.0*(i+1)/(count*(count+1))
				var natural := 1.0/count
				var routes := [natural,0.0,0.0]
				if design == "stratified":
					routes = [s,0.0,0.0]
				elif design == "gap":
					routes = [natural*0.25+s*0.75,0.0,0.0]
				elif design in ["overlap","path"]:
					routes = [natural*0.25,s*0.5,(2*natural-s)*0.25]
				integrate(tree.children[i],natural,routes,1,1,1)
			for key in reference:
				for j in range(1,reference[key].size()):
					samples += 1
					max_error = maxf(max_error,absf(reference[key][j]-totals[key][j]))

func walk(t: Dictionary, own: float, other: float, q: float) -> float:
	if t.has("value"):
		return t.value*(1 if hero == 0 else -1)
	var p = L.policy(frozen[t.key]) if frozen.has(t.key) else P.uniform(t.children.size())
	if t.seat != hero:
		var mix := P.explore(p)
		var j := P.pick(mix,rng)
		return p[j]/mix[j]*walk(t.children[j],own,other*p[j],q*mix[j])
	var u := []
	var v := 0.0
	for i in p.size():
		u.append(walk(t.children[i],own*p[i],other,q))
		v += p[i]*u[i]
	record_delta(t.key,p,u,L.weights(1,own,other,q),1)
	return v

func learning(tree: Dictionary, name: String) -> bool:
	var exact := Exact.new(tree,"cfr")
	var early := []
	var late := []
	for seed_id in [1729,3001,7013]:
		rng.seed = seed_id
		frozen = {}
		for step in range(1,16385):
			hero = step%2
			totals = {}
			walk(tree.children[rng.randi_range(0,tree.children.size()-1)],1,1,1)
			for k in totals:
				frozen[k] = L.commit(frozen.get(k,PackedFloat64Array()),totals[k],step)
			if step in [1024,16384]:
				profile = exact.policy()
				for k in frozen:
					profile[k] = Array(L.policy(frozen[k],true))
				var gap := exact.gap(profile)/2.0
				if step == 1024:
					early.append(gap)
				else:
					late.append(gap)
	report[name] = {"early":early.duplicate(),"late":late.duplicate()}
	early.sort()
	late.sort()
	return late[1] <= 0.7*early[1] or late[1] <= (0.002 if name == "kuhn" else 0.003)

func _initialize() -> void:
	var games := {"kuhn":Kuhn.tree(),"public_raise":public_game()}
	for name in games:
		exhaustive(games[name])
		if max_error > 1e-8 or not learning(games[name],name):
			printerr("FAIL ",name," ",max_error," ",report)
			quit(1)
			return
	report.comparisons = samples
	report.maximum_error = max_error
	print("PASS ",JSON.stringify(report,"",true,true))
	quit()
