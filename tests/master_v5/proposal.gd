extends SceneTree
## Exercise the production posterior by forcing each positive-proposal edge
## through a deterministic RNG seed, and check independent path enumeration.
const T := preload("res://tools/master/v5/traversal.gd")
const S := T.Sampler
const L := T.Ledger
const P := T.P
const A := T.A
var sampler := S.new()
var checks := 0
var failed := false
var worst := 0.0

func close(x: float, y: float) -> void:
	checks += 1
	worst = maxf(worst,absf(x-y))
	if not is_finite(x) or not is_finite(y) or absf(x-y)>1e-8:
		if not failed:
			printerr("Mismatch ",x," ",y)
		failed = true

func through(p, moves: Array, posterior: Dictionary, index: int, j: int) -> Array:
	for attempt in 2048:
		sampler.posterior = posterior.duplicate()
		sampler.action_rng.seed = 1000+attempt
		var got := sampler.opponent(p,moves,index)
		if got[0]==j:
			return [got[1],sampler.posterior]
	failed = true
	return [1.0,{}]

# Enumerate a single fixed deal with 2-6 players. Earlier players may
# fold, call or open to 2BB. After the learner responds all live players
# finish by check/call. Hidden state is used only for settlement.
func finish(g, seat: int) -> float:
	while g.stage!="hand_over":
		if not g.apply_action("call" if g.get_to_call(g.current_player_index) else "check"):
			failed = true
			return NAN
	return (g.players[seat].stack-1000)/20.0

func compare(g, seat: int, routes: Dictionary, probability: float, target: float, prefix: Array) -> Array:
	if g.stage=="hand_over":
		return [0.0,0.0]
	var moves := A.menu(g)
	if g.current_player_index==seat:
		var p := P.uniform(moves.size())
		var values := []
		var baseline := 0.0
		for j in moves.size():
			var h = g.fork()
			if not h.apply_action(moves[j][0],moves[j][1]):
				failed = true
				return [0.0,0.0]
			values.append(finish(h,seat))
			baseline += p[j]*values[j]
		var d := L.delta(p,values,L.weights(1.0,1.0,target,probability))
		for j in moves.size():
			close(probability*d[3+j],target*(values[j]-baseline))
			close(probability*d[3+p.size()+j],p[j])
			close(probability*d[3+2*p.size()+j],target*values[j])
		return [target*baseline,probability*d[1]*baseline]
	var action := [moves[0],moves[1]]
	if g.current_bet==20:
		action.append(moves[2])
	var p := PackedFloat64Array([0.3,0.7] if action.size()==2 else [0.6,0.0,0.4])
	var result := [0.0,0.0]
	var sum := 0.0
	for j in action.size():
		var got := through(p,action,routes,prefix.size(),j)
		sum += got[0]
		var h = g.fork()
		if not h.apply_action(action[j][0],action[j][1]):
			failed = true
			return result
		var next := prefix+[[action[j][2],P.explore(p)[j],action.size()]]
		var expected := 0.0
		for source in [-2,-1,0,1]:
			var weight := 0.25
			var live: bool = source!=-2
			for k in next.size():
				var desired := "m" if k==source else "f"
				var hit: bool = next[k][0]==desired
				if desired=="m" and next[k][2]==2:
					live = false
				weight *= (0.5*next[k][1]+0.5*float(hit)) if live else next[k][1]
				live = live and hit
			expected += weight
		close(probability*got[0],expected)
		var v := compare(h,seat,got[1],probability*got[0],target*p[j],next)
		result[0] += v[0]
		result[1] += v[1]
	close(sum,1.0)
	return result

func _initialize() -> void:
	var routes := {"1:AKs":{-2:0.1,-1:0.2,0:0.3},"2:44":{0:0.1,1:0.3}}
	sampler.freeze(routes,true)
	for i in 500:
		sampler.deal(4,50,"routes/"+str(i),i)
		var id := sampler.deal_key
		var natural := float(sampler.pairs[id.get_slice(":",1)].size())/(4*1326)
		var total := 0.25*natural
		for x in routes.get(id,{}).values():
			total += 0.75*x
		close(sampler.chance_weight,natural/total)
		var sum := 0.0
		for x in sampler.posterior.values():
			sum += x
		close(sum,1.0)
	sampler.freeze({},false)
	for n in range(2,7):
		var g := sampler.deal(n,50,"reduced/"+str(n),0)
		var seat := g.big_blind_player_index
		var v := compare(g,seat,{-2:0.25,-1:0.25,0:0.25,1:0.25},1,1,[])
		close(v[0],v[1])
	if not failed:
		print("PASS ",JSON.stringify({"comparisons":checks,"maximum_error":worst},"",true,true))
	quit(int(failed))
