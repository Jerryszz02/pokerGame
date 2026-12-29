extends SceneTree
## Exact CFR is implemented independently in the original two-player solver.
const Exact := preload("res://scripts/ai/solver/cfr.gd")
const Kuhn := preload("res://tests/solver/kuhn.gd")
const U := preload("res://tools/master/v4/update.gd")
var rng := RandomNumberGenerator.new()
var rows := {}
var profile := {}
var buffer := []
var normalization := {}
var external := false
var enumerate := false
var use_baseline := false
var worst := {"regret":0.0,"sum":0.0,"probability":0.0,"illegal":0.0,"value":0.0}
var leaves := 0
var balanced := false

# A public multiplier is dealt between betting streets. The exposed card
# alters the relative strength of ranks. Both hands remain private.
func after(a: int, b: int, line: String, pot: int) -> Dictionary:
	var chance := {"weights":[1,3],"children":[]}
	for card in 2:
		var win := 1 if (a>b) != bool(card) else -1
		var key := line + "/" + str(card) + "/"
		var call := {"seat":0,"actions":["fold","call"],"key":key+"reply"+str(a),
			"children":[{"value":-pot},{"value":win*(pot+1+card)}]}
		chance.children.append({"seat":1,"key":key+"lead"+str(b),"actions":["check","bet"],
			"children":[{"value":win*pot},call]})
	return chance

func public_tree() -> Dictionary:
	var tree := {"weights":[],"children":[]}
	for a in 3:
		for b in 3:
			if a==b:
				continue
			var last := {"seat":1,"key":"brr"+str(b),"actions":["fold","call"],
				"children":[{"value":3},after(a,b,"brrc",4)]}
			var again := {"seat":0,"key":"br"+str(a),"actions":["fold","call","raise"],
				"children":[{"value":-2},after(a,b,"brc",3),last]}
			var reply := {"seat":1,"key":"b"+str(b),"actions":["fold","call","raise"],
				"children":[{"value":1},after(a,b,"bc",2),again]}
			tree.weights.append(1+a+2*b)
			tree.children.append({"seat":0,"key":"x"+str(a),"actions":["check","bet"],
				"children":[after(a,b,"x",1),reply]})
	return tree

func walk(node: Dictionary, hero: int, own: float, other: float, reach: float, chance: float, posterior: float) -> float:
	if node.has("value"):
		leaves += int(enumerate)
		return node.value*(1.0 if hero==0 else -1.0)
	var actor: int = node.get("seat",-1)
	var self_node := actor==hero
	var p: Array = profile[node.key] if actor>=0 else Exact._normalize(node.weights)
	worst.probability = maxf(worst.probability,absf(p.reduce(func(x,y):return x+y)-1.0))
	if p.min()<0 or p.size()!=node.children.size():
		worst.illegal = 1.0
	var expand := self_node and external
	var standard := U.proposal(p,0.22 if self_node else 0.11)
	var proposal := U.mixture(standard,posterior) if actor==1-hero else standard
	var indices := range(p.size()) if expand or enumerate else [U.Policy.choose(proposal,rng.randf())]
	var values := []
	var baseline := []
	for j in p.size():
		baseline.append((j-0.6)*0.8 if use_baseline else 0.0)
		values.append(0.0)
		if proposal[j]<=0:
			worst.probability = 1.0
	for i in indices:
		var q: float = 1.0 if expand else proposal[i]
		var next := U.posterior_after(posterior,standard[i],q) if actor==1-hero else posterior
		var child := walk(node.children[i],hero,own*p[i] if self_node else own,
			other*p[i] if actor==1-hero else other,reach*q,chance*p[i] if actor<0 else chance,next)
		if expand:
			values[i] = child
		else:
			var sample := U.corrected(baseline,i,child,q)
			for j in p.size():
				values[j] += sample[j]*(q if enumerate else 1.0)
	# The update is affine in each child. Sum out independent subtrees
	# separately instead of multiplying unrelated draws from expanded siblings.
	if self_node:
		var inc := U.increment(p,values,own,other,reach,chance,normalization[node.key])
		buffer.append([node.key,inc,reach if enumerate else 1.0])
	return U.expected(p,values)

func reset(exact: Exact) -> void:
	rows.clear()
	profile = exact.policy()
	normalization.clear()
	exact.value(profile)
	for key in exact._sets:
		var group: Dictionary = exact._sets[key]
		var z := 0.0
		for node in group.members:
			z += node.chance
		normalization[key] = z
		rows[key] = U.empty(group.actions.size())

func step(tree: Dictionary, seat: int) -> float:
	var v := walk(tree,seat,1.0,1.0,1.0,1.0,0.5 if balanced else 1.0)
	for item in buffer:
		U.add(rows[item[0]],item[1],item[2])
	for item in buffer:
		var row: Dictionary = rows[item[0]]
		profile[item[0]] = Exact._normalize(row.regret)
	buffer.clear()
	return v

func check(tree: Dictionary, zero: bool) -> void:
	var exact := Exact.new(tree,"cfr")
	reset(exact)
	for key in profile:
		var p: Array = profile[key]
		for i in p.size():
			p[i] = 0.0 if zero and i==0 else float(i+1+key.length()%3)
		profile[key] = Exact._normalize(p)
	var fixed := profile.duplicate(true)
	exact.iterations = 1
	exact._update(-1,fixed)
	for hero in 2:
		profile = fixed.duplicate(true)
		var value := step(tree,hero)
		worst.value = maxf(worst.value,absf(value-exact.value(fixed)*(1-2*hero)))
	for key in rows:
		for field in ["regret","sum"]:
			for i in rows[key][field].size():
				worst[field] = maxf(worst[field],absf(rows[key][field][i]-exact._sets[key][field][i]))

func curve(tree: Dictionary, seed_value: int) -> Array:
	var exact := Exact.new(tree,"cfr")
	reset(exact)
	rng.seed = seed_value
	var gaps := []
	for t in 32768:
		step(tree,t%2)
		if t+1 in [2048,8192,32768]:
			var average := {}
			for key in rows:
				average[key] = Exact._normalize(rows[key].sum)
			gaps.append(exact.gap(average)/2.0)
	return gaps

func path_error() -> float:
	var posterior := 0.5
	var policy_mass := 1.0
	var uniform_mass := 1.0
	var actual := 1.0
	var error := 0.0
	for policy in [[0.9,0.1],[0.15,0.8,0.05],[0.3,0.1,0.2,0.4]]:
		var standard := U.proposal(policy,0.12)
		var q := U.mixture(standard,posterior)
		actual *= q[1]
		policy_mass *= standard[1]
		uniform_mass /= policy.size()
		posterior = U.posterior_after(posterior,standard[1],q[1])
		error = maxf(error,absf(actual-0.5*(policy_mass+uniform_mass)))
	return error

func _initialize() -> void:
	balanced = OS.get_cmdline_user_args().has("--balanced")
	worst.path_probability = path_error()
	var result := {"errors":worst,"curves":[],"balanced":balanced}
	var ok := true
	for name in ["kuhn","public"]:
		var tree := Kuhn.tree() if name=="kuhn" else public_tree()
		for expand in [false,true]:
			external = expand
			enumerate = true
			for centered in [false,true]:
				use_baseline = centered
				for zero in [false,true]:
					check(tree,zero)
			result.exhaustive_leaves = leaves
			enumerate = false
			var triples := []
			for initial in [115111,532109,972401]:
				triples.append(curve(tree,initial))
			var mid := []
			for level in 3:
				var samples := triples.map(func(x):return x[level])
				samples.sort()
				mid.append(samples[1])
			var passed: bool = mid[2] <= 0.70*mid[0] or mid[2] < (0.002 if name=="kuhn" else 0.006)
			result.curves.append({"tree":name,"external":expand,"gaps":triples,"median":mid,"pass":passed})
			ok = ok and passed
			print(name," ",expand," ",mid)
	for value in worst.values():
		ok = ok and value<=1e-8
	print(JSON.stringify(result,"",true,true))
	if ok:
		print("PASS exact and sampled games")
	quit(int(not ok))
